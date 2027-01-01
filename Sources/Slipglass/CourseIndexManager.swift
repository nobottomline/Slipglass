import CoreServices
import Foundation
import SlipglassCore

struct CourseFolderPayload: Encodable, Equatable {
  let id: String
  let name: String
  let status: String // "ready" | "indexing" | "unavailable" | "empty"
  let detail: String
}

/// Manages background pre-indexing, FSEvents watching, and instant in-memory reuse
/// of multi-folder course indexes so Research opens ready without re-indexing every time.
@MainActor final class CourseIndexManager {
  struct PreindexedResult {
    let folderIDs: [String]
    let library: LectureLibrary
    let summary: LibrarySummary
    let missingFolderIDs: Set<String>
  }

  enum FreshnessResult {
    case unchanged
    case updated(PreindexedResult)
    case failed(error: String, missingFolderIDs: Set<String>)
  }

  struct FolderProgress {
    var status: String // "ready" | "indexing" | "unavailable" | "empty"
    var detail: String
    var documents: Int = 0
    var pages: Int = 0
    var skipped: Int = 0
  }

  let cache = CourseLibraryCache()
  private var configuredFolders = [Settings.CourseFolder]()
  private var folderStates = [String: FolderProgress]()
  private var preindexed: PreindexedResult?
  private var backgroundTask: Task<Void, Never>?
  private var previewTask: Task<Void, Never>?
  private var fsDebounceTask: Task<Void, Never>?
  private var watcher: FolderWatcher?
  private var backgroundToken = UUID()
  private var previewToken = UUID()
  private var dirtySincePreindex = false

  var onChange: (() -> Void)?

  static func formatCount(documents: Int, pages: Int, skipped: Int = 0) -> String {
    var text =
      "\(documents) \(documents == 1 ? "file" : "files") · \(pages) \(pages == 1 ? "page" : "pages")"
    if skipped > 0 { text += " · Some files skipped" }
    return text
  }

  func shutdown() {
    backgroundTask?.cancel()
    backgroundTask = nil
    previewTask?.cancel()
    previewTask = nil
    fsDebounceTask?.cancel()
    fsDebounceTask = nil
    watcher?.stop()
    watcher = nil
    preindexed = nil
    folderStates.removeAll()
  }

  /// Syncs the saved default folders from Settings, starts watching them for filesystem changes,
  /// and warms the in-memory index in the background immediately.
  func syncConfiguredFolders(_ folders: [Settings.CourseFolder], force: Bool = false) {
    let sameIDs = configuredFolders.map(\.id) == folders.map(\.id)
    configuredFolders = folders
    updateWatcher(for: folders)

    if folders.isEmpty {
      backgroundToken = UUID()
      backgroundTask?.cancel()
      backgroundTask = nil
      preindexed = nil
      dirtySincePreindex = false
      folderStates.removeAll()
      Task { await cache.evictAll() }
      onChange?()
      return
    }

    if !sameIDs || force {
      preindexed = nil
      dirtySincePreindex = false
    }

    let retainedIDs = Set(folders.map(\.id))
    folderStates = folderStates.filter { retainedIDs.contains($0.key) }

    startBackgroundIndex(for: folders, force: force, updatePreindexed: true)
  }

  /// Warms draft folders selected in Settings so the user immediately sees live indexing
  /// status and counts before clicking Save.
  func warmDraftFolders(_ folders: [Settings.CourseFolder], force: Bool = false) {
    previewToken = UUID()
    previewTask?.cancel()
    previewTask = nil
    guard !folders.isEmpty else {
      onChange?()
      return
    }
    let sameAsConfigured = folders.map(\.id) == configuredFolders.map(\.id)
    if sameAsConfigured {
      if force || preindexed == nil || dirtySincePreindex {
        startBackgroundIndex(for: folders, force: force, updatePreindexed: true)
      }
      return
    }
    let token = previewToken
    let labels = Settings.CourseFolder.displayLabels(for: folders)
    let resolved = resolve(folders: folders, labels: labels)

    for folder in folders {
      if resolved.unavailable[folder.id] != nil {
        folderStates[folder.id] = FolderProgress(status: "unavailable", detail: "Folder unavailable")
      } else if force || folderStates[folder.id] == nil || folderStates[folder.id]?.status == "unavailable" {
        folderStates[folder.id] = FolderProgress(status: "indexing", detail: "Indexing…")
      }
    }
    onChange?()

    guard !resolved.sources.isEmpty else { return }
    previewTask = Task { [weak self] in
      guard let self else { return }
      do {
        let (_, summary) = try await self.cache.load(folders: resolved.sources, forceRefresh: force)
        guard !Task.isCancelled, self.previewToken == token else { return }
        self.applySummary(summary, unavailable: resolved.unavailable)
        self.onChange?()
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled, self.previewToken == token else { return }
        self.applyFailure(for: resolved.sources, error: error)
        self.onChange?()
      }
    }
  }

  /// Reconciles cache back to configured folders if Settings closed without saving.
  func discardDraftWarmup() {
    previewToken = UUID()
    previewTask?.cancel()
    previewTask = nil
    let canonicalPaths = Set(
      configuredFolders.compactMap { folder -> String? in
        guard let url = try? folder.resolve(), let c = realpath(url.path, nil) else { return nil }
        defer { free(c) }
        return String(cString: c)
      })
    Task { await cache.retainOnly(canonicalPaths: canonicalPaths) }
    let configuredIDs = Set(configuredFolders.map(\.id))
    folderStates = folderStates.filter { configuredIDs.contains($0.key) }
  }

  /// Returns an instant, ready-to-use `LectureLibrary` if the default folders are already
  /// pre-indexed and clean. Zero waiting, zero "Indexing…" flash!
  func instantPreindexed(for folders: [Settings.CourseFolder]) -> PreindexedResult? {
    guard !dirtySincePreindex, !folders.isEmpty,
      let ready = preindexed,
      ready.folderIDs == folders.map(\.id)
    else { return nil }
    // Verify bookmarks still point to existing directories synchronously (cheap stat).
    for folder in folders where !ready.missingFolderIDs.contains(folder.id) {
      guard (try? folder.resolve()) != nil else { return nil }
    }
    return ready
  }

  /// Verifies in the background whether files on disk changed since the instant cache hit.
  /// Reports `.failed` explicitly if all files were deleted or folders became unavailable,
  /// so Research never serves stale deleted documents.
  func verifyFreshness(
    for folders: [Settings.CourseFolder], current: LectureLibrary
  ) async -> FreshnessResult {
    let labels = Settings.CourseFolder.displayLabels(for: folders)
    let resolved = resolve(folders: folders, labels: labels)
    let isConfigured = folders.map(\.id) == configuredFolders.map(\.id)
    guard !resolved.sources.isEmpty else {
      if isConfigured {
        preindexed = nil
        dirtySincePreindex = false
        for folder in folders {
          folderStates[folder.id] = FolderProgress(
            status: "unavailable", detail: "Folder unavailable")
        }
        onChange?()
      }
      return .failed(
        error: "Reconnect the folder or choose another one in Settings.",
        missingFolderIDs: Set(folders.map(\.id))
      )
    }
    if let hit = try? await cache.cachedLibrary(for: resolved.sources), hit.library === current {
      return .unchanged
    }
    do {
      let (library, summary) = try await cache.load(
        folders: resolved.sources, storeInCache: isConfigured)
      let result = PreindexedResult(
        folderIDs: folders.map(\.id),
        library: library,
        summary: summary,
        missingFolderIDs: Set(resolved.unavailable.keys)
      )
      if isConfigured {
        preindexed = result
        dirtySincePreindex = false
        applySummary(summary, unavailable: resolved.unavailable)
        onChange?()
      }
      return .updated(result)
    } catch is CancellationError {
      return .unchanged
    } catch {
      if isConfigured {
        preindexed = nil
        dirtySincePreindex = false
        applyFailure(for: resolved.sources, error: error)
        for (id, _) in resolved.unavailable {
          folderStates[id] = FolderProgress(status: "unavailable", detail: "Folder unavailable")
        }
        onChange?()
      }
      return .failed(
        error: error.localizedDescription,
        missingFolderIDs: Set(resolved.unavailable.keys)
      )
    }
  }

  /// Loads folders (default or ad-hoc) using the shared in-memory per-folder cache.
  func load(
    sources: [CourseFolderSource], forceRefresh: Bool = false, storeInCache: Bool = true
  ) async throws -> (library: LectureLibrary, summary: LibrarySummary) {
    try await cache.load(
      folders: sources, forceRefresh: forceRefresh, storeInCache: storeInCache)
  }

  /// Builds Settings UI payloads for the given draft folder list.
  func settingsPresentation(for folders: [Settings.CourseFolder]) -> (
    items: [CourseFolderPayload], status: String, summary: String
  ) {
    guard !folders.isEmpty else { return ([], "idle", "") }
    let labels = Settings.CourseFolder.displayLabels(for: folders)
    var items = [CourseFolderPayload]()
    var totalDocs = 0
    var totalPages = 0
    var indexingCount = 0
    var unavailableCount = 0
    var readyCount = 0

    for folder in folders {
      let label = labels[folder.id] ?? folder.name
      if let state = folderStates[folder.id] {
        items.append(
          CourseFolderPayload(id: folder.id, name: label, status: state.status, detail: state.detail))
        switch state.status {
        case "indexing": indexingCount += 1
        case "ready":
          readyCount += 1
          totalDocs += state.documents
          totalPages += state.pages
        default:
          unavailableCount += 1
        }
      } else {
        // Folder not yet polled — check resolve quickly.
        if (try? folder.resolve()) == nil {
          unavailableCount += 1
          items.append(
            CourseFolderPayload(
              id: folder.id, name: label, status: "unavailable", detail: "Folder unavailable"))
        } else {
          indexingCount += 1
          items.append(
            CourseFolderPayload(id: folder.id, name: label, status: "indexing", detail: "Indexing…"))
        }
      }
    }

    let folderWord = folders.count == 1 ? "folder" : "folders"
    if indexingCount > 0 {
      return (items, "indexing", "Indexing \(folders.count) \(folderWord) on this Mac…")
    }
    if readyCount == 0 {
      return (items, "error", unavailableCount == 1 ? "Folder unavailable" : "No readable files found")
    }
    let countText = Self.formatCount(documents: totalDocs, pages: totalPages)
    if unavailableCount > 0 {
      return (items, "partial", "\(countText) · \(unavailableCount) unavailable")
    }
    let prefix = folders.count > 1 ? "\(folders.count) folders · " : ""
    return (items, "ready", "\(prefix)\(countText) · Ready")
  }

  // MARK: - Private

  private struct ResolvedFolders {
    let sources: [CourseFolderSource]
    let unavailable: [String: String]
  }

  private func resolve(
    folders: [Settings.CourseFolder], labels: [String: String]
  ) -> ResolvedFolders {
    var sources = [CourseFolderSource]()
    var unavailable = [String: String]()
    for folder in folders {
      let label = labels[folder.id] ?? folder.name
      do {
        let url = try folder.resolve()
        sources.append(CourseFolderSource(id: folder.id, label: label, url: url))
      } catch {
        unavailable[folder.id] = error.localizedDescription
      }
    }
    return ResolvedFolders(sources: sources, unavailable: unavailable)
  }

  private func startBackgroundIndex(
    for folders: [Settings.CourseFolder], force: Bool, updatePreindexed: Bool
  ) {
    backgroundToken = UUID()
    backgroundTask?.cancel()
    backgroundTask = nil

    let token = backgroundToken
    let labels = Settings.CourseFolder.displayLabels(for: folders)
    let resolved = resolve(folders: folders, labels: labels)

    for folder in folders {
      if resolved.unavailable[folder.id] != nil {
        folderStates[folder.id] = FolderProgress(status: "unavailable", detail: "Folder unavailable")
      } else if force || folderStates[folder.id] == nil || folderStates[folder.id]?.status != "ready"
      {
        folderStates[folder.id] = FolderProgress(status: "indexing", detail: "Indexing…")
      }
    }
    onChange?()

    guard !resolved.sources.isEmpty else {
      if updatePreindexed { preindexed = nil }
      return
    }

    backgroundTask = Task { [weak self] in
      guard let self else { return }
      do {
        let (library, summary) = try await self.cache.load(
          folders: resolved.sources, forceRefresh: force)
        guard !Task.isCancelled, self.backgroundToken == token else { return }
        self.applySummary(summary, unavailable: resolved.unavailable)
        if updatePreindexed {
          self.preindexed = PreindexedResult(
            folderIDs: folders.map(\.id),
            library: library,
            summary: summary,
            missingFolderIDs: Set(resolved.unavailable.keys)
          )
          self.dirtySincePreindex = false
        }
        // Evict stale paths no longer configured.
        let canonical = Set(
          resolved.sources.compactMap { source -> String? in
            guard let c = realpath(source.url.path, nil) else { return nil }
            defer { free(c) }
            return String(cString: c)
          })
        await self.cache.retainOnly(canonicalPaths: canonical)
        self.onChange?()
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled, self.backgroundToken == token else { return }
        self.applyFailure(for: resolved.sources, error: error)
        if updatePreindexed { self.preindexed = nil }
        self.onChange?()
      }
    }
  }

  private func applySummary(_ summary: LibrarySummary, unavailable: [String: String]) {
    for (id, _) in unavailable {
      folderStates[id] = FolderProgress(status: "unavailable", detail: "Folder unavailable")
    }
    for stat in summary.folders {
      if let err = stat.error, stat.documents == 0 && stat.deduplicated == 0 {
        let isMissing = err.lowercased().contains("unavailable")
        folderStates[stat.id] = FolderProgress(
          status: isMissing ? "unavailable" : "empty",
          detail: isMissing ? "Folder unavailable" : "No readable files"
        )
      } else if stat.documents == 0 && stat.deduplicated > 0 {
        folderStates[stat.id] = FolderProgress(
          status: "ready",
          detail: stat.skipped > 0
            ? "Included in another folder · Some files skipped"
            : "Included in another folder",
          documents: 0,
          pages: 0,
          skipped: stat.skipped
        )
      } else {
        folderStates[stat.id] = FolderProgress(
          status: "ready",
          detail: Self.formatCount(
            documents: stat.documents, pages: stat.pages, skipped: stat.skipped),
          documents: stat.documents,
          pages: stat.pages,
          skipped: stat.skipped
        )
      }
    }
  }

  private func applyFailure(for sources: [CourseFolderSource], error: Error) {
    let msg = error.localizedDescription
    let isMissing = msg.lowercased().contains("unavailable")
    for source in sources {
      folderStates[source.id] = FolderProgress(
        status: isMissing ? "unavailable" : "empty",
        detail: isMissing ? "Folder unavailable" : "No readable files"
      )
    }
  }

  private func updateWatcher(for folders: [Settings.CourseFolder]) {
    watcher?.stop()
    watcher = nil
    let paths = folders.compactMap { folder -> String? in
      guard let url = try? folder.resolve(), let c = realpath(url.path, nil) else { return nil }
      defer { free(c) }
      return String(cString: c)
    }
    guard !paths.isEmpty else { return }
    watcher = FolderWatcher(paths: paths) { [weak self] in
      self?.handleFilesystemChange()
    }
  }

  private func handleFilesystemChange() {
    guard !configuredFolders.isEmpty else { return }
    dirtySincePreindex = true
    fsDebounceTask?.cancel()
    fsDebounceTask = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
      guard let self, !Task.isCancelled, !self.configuredFolders.isEmpty else { return }
      self.startBackgroundIndex(for: self.configuredFolders, force: false, updatePreindexed: true)
    }
  }
}

// MARK: - Lightweight FSEvents Watcher

@MainActor private final class FolderWatcher {
  private var stream: FSEventStreamRef?
  private let callbackBox: CallbackBox

  private final class CallbackBox {
    let handler: @MainActor () -> Void
    init(_ handler: @escaping @MainActor () -> Void) { self.handler = handler }
  }

  init?(paths: [String], onChange: @escaping @MainActor () -> Void) {
    guard !paths.isEmpty else { return nil }
    let box = CallbackBox(onChange)
    self.callbackBox = box

    var context = FSEventStreamContext(
      version: 0,
      info: Unmanaged.passUnretained(box).toOpaque(),
      retain: nil,
      release: nil,
      copyDescription: nil
    )

    let cb: FSEventStreamCallback = { _, info, _, _, _, _ in
      guard let info else { return }
      let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
      MainActor.assumeIsolated {
        box.handler()
      }
    }

    let flags = FSEventStreamCreateFlags(
      kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagIgnoreSelf)
    guard
      let stream = FSEventStreamCreate(
        nil, cb, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
        1.2, flags)
    else { return nil }

    self.stream = stream
    FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
    FSEventStreamStart(stream)
  }

  func stop() {
    guard let stream else { return }
    self.stream = nil
    FSEventStreamStop(stream)
    FSEventStreamInvalidate(stream)
    FSEventStreamRelease(stream)
  }

  deinit {
    // Always stopped explicitly from MainActor before release.
  }
}
