import Darwin
import Foundation
import PDFKit
import SQLite3
import Vision

public struct LecturePage: Codable, Sendable, Equatable {
  public let document: String
  public let title: String
  public let page: Int
  public let folder: String?
  public var key: String { "\(document):\(page)" }

  public init(document: String, title: String, page: Int, folder: String? = nil) {
    self.document = document
    self.title = title
    self.page = page
    self.folder = folder
  }
}

public struct LecturePreview: Sendable {
  public let source: LecturePage
  public let text: String
  public let image: Data?
}

public struct CourseFolderSource: Sendable, Equatable, Hashable {
  public let id: String
  public let label: String
  public let url: URL

  public init(id: String, label: String, url: URL) {
    self.id = id
    self.label = label
    self.url = url
  }
}

public struct FolderIndexStat: Sendable, Equatable {
  public let id: String
  public let label: String
  public var documents: Int
  public var pages: Int
  public var skipped: Int
  public var scans: Int
  public var deduplicated: Int
  public var error: String?

  public init(
    id: String, label: String, documents: Int = 0, pages: Int = 0, skipped: Int = 0,
    scans: Int = 0, deduplicated: Int = 0, error: String? = nil
  ) {
    self.id = id
    self.label = label
    self.documents = documents
    self.pages = pages
    self.skipped = skipped
    self.scans = scans
    self.deduplicated = deduplicated
    self.error = error
  }
}

public struct LibrarySummary: Sendable, Equatable {
  public var documents = 0
  public var pages = 0
  public var skipped = 0
  public var scans = 0
  public var folders: [FolderIndexStat] = []

  public init(
    documents: Int = 0, pages: Int = 0, skipped: Int = 0, scans: Int = 0,
    folders: [FolderIndexStat] = []
  ) {
    self.documents = documents
    self.pages = pages
    self.skipped = skipped
    self.scans = scans
    self.folders = folders
  }
}

// MARK: - Fast Metadata Fingerprinting & Per-Folder Parsed Cache

struct FileIdentity: Sendable, Hashable {
  let dev: Int32
  let ino: UInt64
}

struct FileMetadataStamp: Sendable, Hashable {
  let relativePath: String
  let size: Int64
  let mtimeSec: Int64
  let mtimeNsec: Int32
  let dev: Int32
  let ino: UInt64
}

struct FolderFingerprint: Sendable, Hashable {
  let canonicalPath: String
  let entries: [FileMetadataStamp]
  let skippedMetadata: Int
}

struct ParsedDocument: Sendable {
  let title: String
  let relativePath: String
  let identity: FileIdentity?
  let pdfData: Data?
  let pages: [String]
  let byteCount: Int
  let scans: Int
}

struct ParsedFolder: Sendable {
  let canonicalPath: String
  let fingerprint: FolderFingerprint
  let documents: [ParsedDocument]
  let totalBytes: Int
  let skipped: Int
  let scans: Int
  let deduplicated: Int
  let budgetExhausted: Bool
}

/// In-memory cache of parsed per-folder course snapshots and pre-built libraries.
/// Nothing is ever written to disk. Re-validates folders via fast stat-only metadata
/// fingerprints before reusing cached documents or libraries, and enforces a strict
/// global memory quota across all cached folders.
public actor CourseLibraryCache {
  private let maxCacheBytes: Int

  private struct CombinedKey: Hashable {
    struct Part: Hashable {
      let id: String
      let label: String
      let fingerprint: FolderFingerprint
    }
    let parts: [Part]
  }

  private struct FolderParseKey: Hashable {
    let canonicalPath: String
    let fingerprint: FolderFingerprint
  }

  private struct CachedFolderEntry {
    let folder: ParsedFolder
    var lastAccess: UInt64
  }

  private var folderCache = [String: CachedFolderEntry]()
  private var inFlightFolders = [FolderParseKey: Task<ParsedFolder, Error>]()
  private var combinedKey: CombinedKey?
  private var combinedLibrary: LectureLibrary?
  private var combinedSummary: LibrarySummary?
  private var cacheEpoch: UInt64 = 0
  private var accessCounter: UInt64 = 0
  private var allowedCanonicalPaths: Set<String>?

  public init() {
    self.maxCacheBytes = LectureLibrary.maxTotalBytes
  }

  init(maxCacheBytes: Int) {
    self.maxCacheBytes = max(1, min(maxCacheBytes, LectureLibrary.maxTotalBytes))
  }

  public func evictAll() {
    cacheEpoch &+= 1
    allowedCanonicalPaths = []
    folderCache.removeAll()
    // Detach shared in-flight entries without cancelling tasks another session may still await.
    inFlightFolders.removeAll()
    combinedKey = nil
    combinedLibrary = nil
    combinedSummary = nil
  }

  public func retainOnly(canonicalPaths: Set<String>) {
    cacheEpoch &+= 1
    allowedCanonicalPaths = canonicalPaths
    folderCache = folderCache.filter { canonicalPaths.contains($0.key) }
    inFlightFolders = inFlightFolders.filter { canonicalPaths.contains($0.key.canonicalPath) }
    if let key = combinedKey,
      !key.parts.allSatisfy({ canonicalPaths.contains($0.fingerprint.canonicalPath) })
    {
      combinedKey = nil
      combinedLibrary = nil
      combinedSummary = nil
    }
  }

  public func allow(canonicalPaths: Set<String>) {
    if var allowed = allowedCanonicalPaths {
      allowed.formUnion(canonicalPaths)
      allowedCanonicalPaths = allowed
    } else {
      allowedCanonicalPaths = canonicalPaths
    }
  }

  public func invalidate(canonicalPath: String) {
    cacheEpoch &+= 1
    folderCache.removeValue(forKey: canonicalPath)
    for key in inFlightFolders.keys where key.canonicalPath == canonicalPath {
      inFlightFolders.removeValue(forKey: key)
    }
    if let key = combinedKey,
      key.parts.contains(where: { $0.fingerprint.canonicalPath == canonicalPath })
    {
      combinedKey = nil
      combinedLibrary = nil
      combinedSummary = nil
    }
  }

  public func cachedByteCount() -> Int {
    folderCache.values.reduce(0) { $0 + $1.folder.totalBytes }
  }

  private func storeInFolderCache(_ parsed: ParsedFolder, expectedEpoch: UInt64) {
    guard cacheEpoch == expectedEpoch else { return }
    if let allowed = allowedCanonicalPaths, !allowed.contains(parsed.canonicalPath) { return }
    guard parsed.totalBytes <= maxCacheBytes else { return }
    accessCounter &+= 1
    folderCache[parsed.canonicalPath] = CachedFolderEntry(
      folder: parsed, lastAccess: accessCounter)
    var total = cachedByteCount()
    while total > maxCacheBytes,
      let oldest = folderCache
        .filter({ $0.key != parsed.canonicalPath })
        .min(by: { $0.value.lastAccess < $1.value.lastAccess })
    {
      total -= oldest.value.folder.totalBytes
      folderCache.removeValue(forKey: oldest.key)
    }
  }

  /// Fast check: returns an already-built `LectureLibrary` if every folder resolves
  /// and its stat-only metadata fingerprint matches the cached build.
  public func cachedLibrary(for sources: [CourseFolderSource]) throws -> (
    library: LectureLibrary, summary: LibrarySummary
  )? {
    guard !sources.isEmpty, let existingKey = combinedKey, let lib = combinedLibrary,
      let summary = combinedSummary, existingKey.parts.count == sources.count
    else { return nil }
    var parts = [CombinedKey.Part]()
    parts.reserveCapacity(sources.count)
    for source in sources {
      guard let fp = try? LectureLibrary.fingerprint(folder: source.url) else { return nil }
      parts.append(.init(id: source.id, label: source.label, fingerprint: fp))
    }
    guard CombinedKey(parts: parts) == existingKey else { return nil }
    return (lib, summary)
  }

  func parsedFolder(
    for url: URL, storeInCache: Bool, maxBytes: Int? = nil,
    skipIdentities: Set<FileIdentity> = []
  ) async throws -> ParsedFolder {
    let effectiveMaxBytes = maxBytes ?? maxCacheBytes
    let fullBudget = effectiveMaxBytes >= maxCacheBytes
    let canonicalRequest = fullBudget && skipIdentities.isEmpty
    let fp = try LectureLibrary.fingerprint(folder: url)
    if var cached = folderCache[fp.canonicalPath], cached.folder.fingerprint == fp,
      canonicalRequest || !cached.folder.budgetExhausted
    {
      accessCounter &+= 1
      cached.lastAccess = accessCounter
      folderCache[fp.canonicalPath] = cached
      return cached.folder
    }
    let startEpoch = cacheEpoch
    let key = FolderParseKey(canonicalPath: fp.canonicalPath, fingerprint: fp)
    if canonicalRequest, let existing = inFlightFolders[key] {
      let parsed = try await existing.value
      try Task.checkCancellation()
      if storeInCache && parsed.deduplicated == 0 {
        storeInFolderCache(parsed, expectedEpoch: startEpoch)
      }
      return parsed
    }
    let limit = max(0, min(effectiveMaxBytes, maxCacheBytes))
    let skip = skipIdentities
    let task = Task.detached(priority: .utility) {
      try LectureLibrary.parseFolder(fingerprint: fp, maxBytes: limit, skipIdentities: skip)
    }
    if canonicalRequest { inFlightFolders[key] = task }
    do {
      let parsed = try await task.value
      if canonicalRequest, inFlightFolders[key] != nil { inFlightFolders.removeValue(forKey: key) }
      try Task.checkCancellation()
      if storeInCache && parsed.deduplicated == 0 && (fullBudget || !parsed.budgetExhausted) {
        storeInFolderCache(parsed, expectedEpoch: startEpoch)
      }
      return parsed
    } catch {
      if canonicalRequest, inFlightFolders[key] != nil { inFlightFolders.removeValue(forKey: key) }
      throw error
    }
  }

  /// Loads one or more folders into a ready `LectureLibrary` incrementally (bounded peak memory),
  /// reusing cached parsed folders and returning an existing combined library immediately when unchanged.
  public func load(
    folders sources: [CourseFolderSource], forceRefresh: Bool = false, storeInCache: Bool = true
  ) async throws -> (library: LectureLibrary, summary: LibrarySummary) {
    try await load(
      folders: sources, forceRefresh: forceRefresh, storeInCache: storeInCache,
      maxBytes: maxCacheBytes)
  }

  func load(
    folders sources: [CourseFolderSource], forceRefresh: Bool = false, storeInCache: Bool = true,
    maxBytes: Int
  ) async throws -> (library: LectureLibrary, summary: LibrarySummary) {
    guard !sources.isEmpty else {
      throw AssistantError("Select at least one readable course folder.")
    }
    let isDefaultBudget = maxBytes >= maxCacheBytes
    if storeInCache {
      let paths = Set(sources.compactMap { LectureLibrary.canonicalDirectory($0.url)?.path })
      allow(canonicalPaths: paths)
    }
    if forceRefresh {
      for source in sources {
        if let canonical = LectureLibrary.canonicalDirectory(source.url) {
          invalidate(canonicalPath: canonical.path)
        }
      }
    } else if isDefaultBudget, let hit = try cachedLibrary(for: sources) {
      return hit
    }

    let startEpoch = cacheEpoch
    let library = LectureLibrary()
    var builder = try await library.beginAssembly(multiFolder: sources.count > 1, maxBytes: maxBytes)
    var combinedParts = [CombinedKey.Part]()
    var allAvailable = true

    for source in sources {
      try Task.checkCancellation()
      let budget = builder.remainingBytes
      let alreadySeen = builder.seenIdentities
      let result: Result<ParsedFolder, Error>
      do {
        let parsed = try await parsedFolder(
          for: source.url, storeInCache: storeInCache, maxBytes: budget,
          skipIdentities: alreadySeen)
        result = .success(parsed)
        combinedParts.append(
          .init(id: source.id, label: source.label, fingerprint: parsed.fingerprint))
      } catch is CancellationError {
        await library.abortAssembly()
        throw CancellationError()
      } catch {
        allAvailable = false
        result = .failure(error)
      }
      do {
        try await library.appendFolder(source, result: result, builder: &builder)
      } catch {
        await library.abortAssembly()
        throw error
      }
    }

    let summary = try await library.finishAssembly(builder)

    if storeInCache && isDefaultBudget && allAvailable && combinedParts.count == sources.count
      && cacheEpoch == startEpoch
    {
      combinedKey = CombinedKey(parts: combinedParts)
      combinedLibrary = library
      combinedSummary = summary
    }
    return (library, summary)
  }
}

// MARK: - LectureLibrary

// One immutable snapshot of the chosen course(s). Tools address documents by ID.
// No filenames from model input ever reach the filesystem.
public actor LectureLibrary {
  private struct Document {
    let title: String
    let relativePath: String
    let folder: String?
    let pdfData: Data?
    var pdf: PDFDocument?
    let pages: [String]
  }

  private struct ManifestEntry: Encodable {
    let id: String
    let folder: String?
    let path: String
    let title: String
    let pages: Int
  }

  private static let maxDocuments = 240
  private static let maxPages = 6000
  fileprivate static let maxTotalBytes = 256 * 1024 * 1024
  private static let maxScannedEntriesPerFolder = 12000
  private static let maxOCRPagesPerFolder = 32
  private static let supportedExtensions: Set<String> = ["txt", "md", "markdown", "pdf"]

  private var documents = [String: Document]()
  private var orderedIDs = [String]()
  private var folderLabels = [String]()
  private var index: PageIndex?
  private var summary = LibrarySummary()
  private var reading = false
  private let unavailable = AssistantError("That page is unavailable.")

  public init() {}

  public func load(_ folder: URL) throws -> LibrarySummary {
    let source = CourseFolderSource(
      id: folder.lastPathComponent, label: folder.lastPathComponent, url: folder)
    return try load(folders: [source])
  }

  public func load(folders urls: [URL]) throws -> LibrarySummary {
    let labels = Self.disambiguatedLabels(for: urls)
    let sources = zip(urls.indices, urls).map { idx, url in
      CourseFolderSource(id: "folder-\(idx)", label: labels[idx], url: url)
    }
    return try load(folders: sources)
  }

  fileprivate struct AssemblyBuilder: Sendable {
    let showFolderInSource: Bool
    var seenIdentities = Set<FileIdentity>()
    var remainingBytes = LectureLibrary.maxTotalBytes
    var stats = [FolderIndexStat]()
    var labels = [String]()
    var totalDocs = 0
    var totalPages = 0
    var totalSkipped = 0
    var totalScans = 0
    var firstError: Error?
  }

  private var stagingIndex: PageIndex?

  public func load(folders sources: [CourseFolderSource]) throws -> LibrarySummary {
    try load(folders: sources, maxBytes: Self.maxTotalBytes)
  }

  func load(folders sources: [CourseFolderSource], maxBytes: Int) throws -> LibrarySummary {
    guard !sources.isEmpty else {
      throw AssistantError("Select at least one readable course folder.")
    }
    var builder = try beginAssembly(multiFolder: sources.count > 1, maxBytes: maxBytes)
    do {
      for source in sources {
        try Task.checkCancellation()
        let result: Result<ParsedFolder, Error>
        do {
          let fp = try Self.fingerprint(folder: source.url)
          let parsed = try Self.parseFolder(
            fingerprint: fp, maxBytes: builder.remainingBytes,
            skipIdentities: builder.seenIdentities)
          result = .success(parsed)
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          result = .failure(error)
        }
        try appendFolder(source, result: result, builder: &builder)
      }
      return try finishAssembly(builder)
    } catch {
      abortAssembly()
      throw error
    }
  }

  fileprivate func beginAssembly(multiFolder: Bool, maxBytes: Int = LectureLibrary.maxTotalBytes)
    throws -> AssemblyBuilder
  {
    guard !reading, index == nil else { throw AssistantError("Choose the folder again.") }
    reading = true
    do {
      stagingIndex = try PageIndex()
      return AssemblyBuilder(
        showFolderInSource: multiFolder,
        remainingBytes: max(0, min(maxBytes, Self.maxTotalBytes)))
    } catch {
      reading = false
      throw error
    }
  }

  fileprivate func abortAssembly() {
    stagingIndex = nil
    documents.removeAll()
    orderedIDs.removeAll()
    folderLabels.removeAll()
    reading = false
  }

  fileprivate func appendFolder(
    _ source: CourseFolderSource, result: Result<ParsedFolder, Error>,
    builder: inout AssemblyBuilder
  ) throws {
    guard let pageIndex = stagingIndex else { throw AssistantError("Choose the folder again.") }
    try Task.checkCancellation()
    builder.labels.append(source.label)
    switch result {
    case .failure(let error):
      if builder.firstError == nil { builder.firstError = error }
      builder.stats.append(
        FolderIndexStat(
          id: source.id, label: source.label, error: error.localizedDescription))
    case .success(let parsed):
      var stat = FolderIndexStat(
        id: source.id, label: source.label, skipped: parsed.skipped, scans: parsed.scans,
        deduplicated: parsed.deduplicated)
      for doc in parsed.documents {
        try Task.checkCancellation()
        if let identity = doc.identity, builder.seenIdentities.contains(identity) {
          stat.deduplicated += 1
          continue
        }
        if builder.totalDocs >= Self.maxDocuments
          || builder.totalPages + doc.pages.count > Self.maxPages
          || doc.byteCount > builder.remainingBytes
        {
          stat.skipped += 1
          continue
        }
        if let identity = doc.identity { builder.seenIdentities.insert(identity) }
        let id = "D\(builder.totalDocs + 1)"
        let folderTag = builder.showFolderInSource ? source.label : nil
        let searchPrefix =
          [source.label, doc.relativePath].filter { !$0.isEmpty }.joined(separator: " ")
        for pageIdx in doc.pages.indices {
          try Task.checkCancellation()
          try pageIndex.insert(
            document: id, page: pageIdx + 1, text: searchPrefix + " " + doc.pages[pageIdx])
        }
        builder.remainingBytes -= doc.byteCount
        documents[id] = Document(
          title: doc.title,
          relativePath: doc.relativePath,
          folder: folderTag ?? source.label,
          pdfData: doc.pdfData,
          pdf: nil,
          pages: doc.pages
        )
        orderedIDs.append(id)
        builder.totalDocs += 1
        builder.totalPages += doc.pages.count
        stat.documents += 1
        stat.pages += doc.pages.count
      }
      builder.totalSkipped += stat.skipped
      builder.totalScans += stat.scans
      if stat.documents == 0 && stat.deduplicated == 0 && stat.error == nil {
        stat.error = "No readable PDF, Markdown or text files found."
      }
      builder.stats.append(stat)
    }
  }

  fileprivate func finishAssembly(_ builder: AssemblyBuilder) throws -> LibrarySummary {
    defer { reading = false }
    guard let pageIndex = stagingIndex else { throw AssistantError("Choose the folder again.") }
    stagingIndex = nil
    guard builder.totalDocs > 0 else {
      documents.removeAll()
      orderedIDs.removeAll()
      throw builder.firstError ?? AssistantError("No readable PDF, Markdown or text files found.")
    }
    self.index = pageIndex
    self.folderLabels = builder.labels
    self.summary = LibrarySummary(
      documents: builder.totalDocs,
      pages: builder.totalPages,
      skipped: builder.totalSkipped,
      scans: builder.totalScans,
      folders: builder.stats
    )
    return self.summary
  }

  public func load(files: [URL]) throws -> LibrarySummary {
    guard index == nil, !reading, !files.isEmpty, files.count <= 160,
      files.allSatisfy({ $0.isFileURL })
    else { throw AssistantError("Select up to 160 local files.") }
    reading = true
    defer { reading = false }
    return try buildFiles(files.map(Self.selectedFile))
  }

  // Resolve the explicitly chosen parent once. Never follow the leaf or links
  // discovered while walking a folder.
  private static func selectedFile(_ url: URL) -> URL {
    guard url.isFileURL, let parent = realpath(url.deletingLastPathComponent().path, nil)
    else { return url }
    defer { free(parent) }
    return URL(fileURLWithPath: String(cString: parent), isDirectory: true)
      .appendingPathComponent(url.lastPathComponent, isDirectory: false)
  }

  static func canonicalDirectory(_ folder: URL) -> URL? {
    guard folder.isFileURL, let canonical = realpath(folder.path, nil) else { return nil }
    defer { free(canonical) }
    let root = URL(fileURLWithPath: String(cString: canonical), isDirectory: true)
    guard root.isFileURL, root.path != "/" else { return nil }
    return root
  }

  public static func disambiguatedLabels(for urls: [URL]) -> [String] {
    let names = urls.map(\.lastPathComponent)
    var counts = [String: Int]()
    for name in names { counts[name, default: 0] += 1 }
    return urls.map { url in
      let name = url.lastPathComponent
      if counts[name, default: 0] > 1 {
        let parent = url.deletingLastPathComponent().lastPathComponent
        if !parent.isEmpty && parent != "/" { return "\(parent) / \(name)" }
      }
      return name
    }
  }

  /// Fast metadata-only directory walk. Never opens or reads file contents.
  nonisolated static func fingerprint(folder: URL) throws -> FolderFingerprint {
    guard let root = canonicalDirectory(folder) else {
      throw AssistantError("The course folder is unavailable.")
    }
    let prefix = root.path + "/"
    guard
      let enumerator = FileManager.default.enumerator(
        at: root,
        includingPropertiesForKeys: [
          .isSymbolicLinkKey, .isRegularFileKey, .isAliasFileKey, .isPackageKey,
        ], options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true })
    else { throw AssistantError("Select a readable course folder.") }

    var entries = [FileMetadataStamp]()
    var scanned = 0
    var skippedMeta = 0

    for case let url as URL in enumerator {
      try Task.checkCancellation()
      scanned += 1
      if scanned > maxScannedEntriesPerFolder {
        skippedMeta += 1
        break
      }
      let ext = url.pathExtension.lowercased()
      guard supportedExtensions.contains(ext) else { continue }
      guard url.path.hasPrefix(prefix),
        let keys = try? url.resourceValues(forKeys: [
          .isRegularFileKey, .isAliasFileKey, .isSymbolicLinkKey, .isPackageKey,
        ]), keys.isRegularFile == true, keys.isSymbolicLink != true, keys.isAliasFile != true,
        keys.isPackage != true
      else {
        skippedMeta += 1
        continue
      }
      var st = stat()
      guard lstat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_nlink == 1,
        st.st_size > 0
      else {
        skippedMeta += 1
        continue
      }
      let rel = String(url.path.dropFirst(prefix.count))
      entries.append(
        FileMetadataStamp(
          relativePath: rel,
          size: Int64(st.st_size),
          mtimeSec: Int64(st.st_mtimespec.tv_sec),
          mtimeNsec: Int32(st.st_mtimespec.tv_nsec),
          dev: st.st_dev,
          ino: st.st_ino
        ))
    }

    entries.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    return FolderFingerprint(
      canonicalPath: root.path, entries: entries, skippedMetadata: skippedMeta)
  }

  nonisolated static func parseFolder(
    fingerprint fp: FolderFingerprint, maxBytes: Int = maxTotalBytes,
    skipIdentities: Set<FileIdentity> = []
  ) throws -> ParsedFolder {
    let root = URL(fileURLWithPath: fp.canonicalPath, isDirectory: true)
    let prefix = root.path + "/"
    var parsedDocs = [ParsedDocument]()
    let budget = max(0, min(maxBytes, maxTotalBytes))
    var remainingBytes = budget
    var totalPages = 0
    var totalScans = 0
    var skipped = fp.skippedMetadata
    var deduplicated = 0
    var budgetExhausted = false

    for entry in fp.entries {
      try Task.checkCancellation()
      let entryIdentity = FileIdentity(dev: entry.dev, ino: entry.ino)
      if skipIdentities.contains(entryIdentity) {
        deduplicated += 1
        continue
      }
      if parsedDocs.count >= maxDocuments || totalPages >= maxPages {
        skipped += 1
        continue
      }
      if remainingBytes <= 0 || entry.size > Int64(remainingBytes) {
        budgetExhausted = true
        skipped += 1
        continue
      }
      let url = root.appendingPathComponent(entry.relativePath, isDirectory: false)
      guard url.path.hasPrefix(prefix),
        let (bytes, identity) = Self.readWithIdentity(url, budget: remainingBytes)
      else {
        if remainingBytes < maxTotalBytes { budgetExhausted = true }
        skipped += 1
        continue
      }
      if skipIdentities.contains(identity) {
        deduplicated += 1
        continue
      }
      let ext = url.pathExtension.lowercased()
      if let doc = try Self.extractDocument(
        bytes: bytes, ext: ext, title: String(url.lastPathComponent.prefix(160)),
        relativePath: String(entry.relativePath.prefix(240)), identity: identity,
        remainingPages: maxPages - totalPages, remainingOCR: maxOCRPagesPerFolder - totalScans)
      {
        remainingBytes -= doc.byteCount
        totalPages += doc.pages.count
        totalScans += doc.scans
        parsedDocs.append(doc)
      } else {
        skipped += 1
      }
    }

    return ParsedFolder(
      canonicalPath: fp.canonicalPath,
      fingerprint: fp,
      documents: parsedDocs,
      totalBytes: budget - remainingBytes,
      skipped: skipped,
      scans: totalScans,
      deduplicated: deduplicated,
      budgetExhausted: budgetExhausted
    )
  }

  private nonisolated static func extractDocument(
    bytes: Data, ext: String, title: String, relativePath: String, identity: FileIdentity?,
    remainingPages: Int, remainingOCR: Int
  ) throws -> ParsedDocument? {
    let pdf: PDFDocument?
    var texts = [String]()
    if ext == "pdf" {
      guard let file = PDFDocument(data: bytes), !file.isLocked, file.pageCount > 0,
        file.pageCount <= remainingPages
      else { return nil }
      pdf = file
      for number in 0..<file.pageCount {
        try Task.checkCancellation()
        let text = autoreleasepool {
          String((file.page(at: number)?.string ?? "").prefix(16000))
        }
        texts.append(text)
      }
    } else {
      guard bytes.count <= 4_000_000, let text = String(data: bytes, encoding: .utf8),
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { return nil }
      pdf = nil
      var rest = text[...]
      while !rest.isEmpty {
        let page = rest.prefix(4500)
        texts.append(String(page))
        rest = rest.dropFirst(page.count)
      }
      guard texts.count <= remainingPages else { return nil }
    }

    var scans = 0
    for number in texts.indices {
      try Task.checkCancellation()
      if let pdf, texts[number].trimmingCharacters(in: .whitespacesAndNewlines).count < 12 {
        scans += 1
        // Limit up-front OCR. The visual tools can still inspect any page.
        if scans <= remainingOCR, let page = pdf.page(at: number) {
          let recognized = autoreleasepool { Self.recognize(page) }
          if !recognized.isEmpty { texts[number] = recognized }
        }
      }
    }

    return ParsedDocument(
      title: title,
      relativePath: relativePath,
      identity: identity,
      pdfData: pdf != nil ? bytes : nil,
      pages: texts,
      byteCount: bytes.count,
      scans: scans
    )
  }

  private func buildFiles(_ files: [URL]) throws -> LibrarySummary {
    let pageIndex = try PageIndex()
    var remaining = Self.maxTotalBytes
    for url in files {
      try Task.checkCancellation()
      if summary.documents >= 160 || summary.pages >= 4000 {
        summary.skipped += 1
        break
      }
      let ext = url.pathExtension.lowercased()
      guard Self.supportedExtensions.contains(ext) else { continue }
      guard
        let keys = try? url.resourceValues(forKeys: [
          .isRegularFileKey, .isAliasFileKey, .isSymbolicLinkKey, .isPackageKey,
        ]), keys.isRegularFile == true, keys.isSymbolicLink != true, keys.isAliasFile != true,
        keys.isPackage != true,
        let (bytes, _) = Self.readWithIdentity(url, budget: remaining),
        let doc = try Self.extractDocument(
          bytes: bytes, ext: ext, title: String(url.lastPathComponent.prefix(160)),
          relativePath: String(url.lastPathComponent.prefix(160)), identity: nil,
          remainingPages: 4000 - summary.pages, remainingOCR: Self.maxOCRPagesPerFolder - summary.scans)
      else {
        summary.skipped += 1
        continue
      }
      let id = "D\(summary.documents + 1)"
      for number in doc.pages.indices {
        try Task.checkCancellation()
        try pageIndex.insert(document: id, page: number + 1, text: doc.title + " " + doc.pages[number])
      }
      remaining -= doc.byteCount
      documents[id] = Document(
        title: doc.title,
        relativePath: doc.relativePath,
        folder: nil,
        pdfData: doc.pdfData,
        pdf: nil,
        pages: doc.pages
      )
      orderedIDs.append(id)
      summary.documents += 1
      summary.pages += doc.pages.count
      summary.scans += doc.scans
    }
    guard summary.documents > 0 else {
      throw AssistantError("No readable PDF, Markdown or text files found.")
    }
    self.index = pageIndex
    return summary
  }

  public static func importImages(_ files: [URL]) async throws -> [Data] {
    guard files.count <= 8 else { throw AssistantError("Choose up to eight images.") }
    return try files.map { url in
      try Task.checkCancellation()
      guard url.isFileURL, let data = read(selectedFile(url), budget: 32 * 1024 * 1024) else {
        throw AssistantError("Could not read the selected image.")
      }
      return try normalizedImage(data)
    }
  }

  public static func pastedImages(_ items: [Data]) async throws -> [Data] {
    guard !items.isEmpty, items.count <= 8 else {
      throw AssistantError("Paste up to eight images.")
    }
    var result = [Data]()
    for data in items {
      try Task.checkCancellation()
      result.append(try normalizedImage(data))
      try Question.validateImages(result)
    }
    return result
  }

  private static func normalizedImage(_ data: Data) throws -> Data {
    guard data.count <= 32 * 1024 * 1024,
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 2048,
        ] as CFDictionary)
    else { throw AssistantError("Could not read the selected image.") }
    let bytes = NSMutableData()
    guard let output = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)
    else { throw AssistantError("Could not convert the image.") }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else {
      throw AssistantError("Image conversion failed.")
    }
    return bytes as Data
  }

  private nonisolated static func read(_ url: URL, budget: Int) -> Data? {
    readWithIdentity(url, budget: budget)?.0
  }

  private nonisolated static func readWithIdentity(_ url: URL, budget: Int) -> (Data, FileIdentity)? {
    // Reject symlinks in any component, FIFOs and hard links, even after enumeration.
    let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
    guard fd >= 0 else { return nil }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1,
      info.st_size > 0, info.st_size <= min(budget, 64 * 1024 * 1024),
      let data = try? handle.read(upToCount: Int(info.st_size)), data.count == info.st_size
    else { return nil }
    return (data, FileIdentity(dev: info.st_dev, ino: info.st_ino))
  }

  private nonisolated static func bitmap(_ page: PDFPage, edge: CGFloat) -> CGImage? {
    guard let ref = page.pageRef else { return nil }
    var rect = page.bounds(for: .cropBox)
    guard rect.width.isFinite, rect.height.isFinite, min(rect.width, rect.height) > 0 else {
      return nil
    }
    if abs(ref.rotationAngle) % 180 == 90 {
      rect.size = CGSize(width: rect.height, height: rect.width)
    }
    let scale = edge / max(rect.width, rect.height)
    guard scale.isFinite, scale > 0 else { return nil }
    let pageRect = CGRect(origin: .zero, size: rect.size)
    rect = CGRect(
      origin: .zero,
      size: CGSize(
        width: (rect.width * scale).rounded(),
        height: (rect.height * scale).rounded()))
    guard rect.width >= 1, rect.height >= 1, rect.width <= edge, rect.height <= edge,
      let context = CGContext(
        data: nil, width: Int(rect.width), height: Int(rect.height),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(rect)
    // CGPDFPage centers small pages without upscaling. Apply the scale to
    // the context so text fills the raster at OCR and reading resolutions.
    context.scaleBy(x: scale, y: scale)
    context.concatenate(
      ref.getDrawingTransform(.cropBox, rect: pageRect, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(ref)
    return context.makeImage()
  }

  private nonisolated static func recognize(_ page: PDFPage) -> String {
    guard let image = bitmap(page, edge: 1400) else { return "" }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Automatic language detection can stall on sparse scanned formulas.
    let supported = (try? request.supportedRecognitionLanguages()) ?? []
    let languages = ["en-US", "uk-UA", "ru-RU"].filter(supported.contains)
    if !languages.isEmpty { request.recognitionLanguages = languages }
    request.usesLanguageCorrection = false
    do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { return "" }
    return String(
      (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        .joined(separator: " ").prefix(16000))
  }

  // The same page boundaries and document IDs as read_page. File names are
  // generated locally and the destination is new, before Bash can access it.
  // Also writes manifest.json mapping D1..DN to their folder label, relative path, title, and page count.
  func writeTextSnapshot(to directory: URL) throws -> Int {
    var omitted = 0
    var remaining = 64 * 1024 * 1024
    var manifest = [ManifestEntry]()
    for id in orderedIDs {
      guard let document = documents[id] else { continue }
      try Task.checkCancellation()
      let data = Data(document.pages.joined(separator: "\u{c}").utf8)
      guard data.count <= remaining else {
        omitted += 1
        continue
      }
      remaining -= data.count
      try data.write(to: directory.appendingPathComponent(id + ".txt"), options: .withoutOverwriting)
      manifest.append(
        ManifestEntry(
          id: id,
          folder: document.folder,
          path: document.relativePath,
          title: document.title,
          pages: document.pages.count
        ))
    }
    if !manifest.isEmpty {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      let json = try encoder.encode(manifest)
      try json.write(
        to: directory.appendingPathComponent("manifest.json"), options: .withoutOverwriting)
    }
    return omitted
  }

  public func catalog() -> String {
    let multiFolder = folderLabels.count > 1
    var lines = [String]()
    if multiFolder {
      lines.append("Folders: " + folderLabels.joined(separator: ", "))
    }
    lines.append("\(summary.skipped) skipped or limited. Some pages may require visual inspection.")
    for id in orderedIDs {
      guard let doc = documents[id] else { continue }
      let pathLabel = doc.relativePath.isEmpty ? doc.title : doc.relativePath
      if multiFolder, let folder = doc.folder {
        lines.append("\(id) · [\(folder)] \(pathLabel) · \(doc.pages.count) pages")
      } else {
        lines.append("\(id) · \(pathLabel) · \(doc.pages.count) pages")
      }
    }
    return lines.joined(separator: "\n")
  }

  public func search(_ query: String) throws -> [(LecturePage, String)] {
    guard let index else { throw unavailable }
    let multiFolder = folderLabels.count > 1
    return try index.search(query).compactMap { id, page, snippet in
      guard let doc = documents[id] else { return nil }
      return (
        LecturePage(
          document: id, title: doc.title, page: page, folder: multiFolder ? doc.folder : nil),
        snippet
      )
    }
  }

  public func read(_ id: String, page: Int, small: Bool = false) throws -> LecturePreview {
    try Task.checkCancellation()
    guard var doc = documents[id], page > 0, page <= doc.pages.count else { throw unavailable }
    let multiFolder = folderLabels.count > 1
    let source = LecturePage(
      document: id, title: doc.title, page: page, folder: multiFolder ? doc.folder : nil)
    var data: Data?
    if doc.pdf == nil, let raw = doc.pdfData {
      doc.pdf = PDFDocument(data: raw)
      documents[id] = doc
    }
    if let pdf = doc.pdf {
      guard let sheet = pdf.page(at: page - 1),
        let image = Self.bitmap(sheet, edge: small ? 480 : 1750)
      else { throw unavailable }
      let bytes = NSMutableData()
      guard let output = CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil)
      else { throw unavailable }
      CGImageDestinationAddImage(
        output, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
      guard CGImageDestinationFinalize(output) else { throw unavailable }
      data = bytes as Data
    }
    return LecturePreview(source: source, text: doc.pages[page - 1], image: data)
  }
}

// SQLite is confined to LectureLibrary's executor. Nothing is written to disk.
private final class PageIndex {
  private var db: OpaquePointer?
  private let failure = AssistantError("Could not search the course index.")
  init() throws {
    guard sqlite3_open(":memory:", &db) == SQLITE_OK,
      sqlite3_exec(
        db, "CREATE VIRTUAL TABLE pages USING fts5(doc UNINDEXED, n UNINDEXED, body)",
        nil, nil, nil) == SQLITE_OK
    else { throw failure }
  }
  deinit { sqlite3_close(db) }

  private func bind(_ text: String, _ statement: OpaquePointer?, _ position: Int32) {
    sqlite3_bind_text(
      statement, position, text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
  }

  func insert(document: String, page: Int, text: String) throws {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, "INSERT INTO pages VALUES(?,?,?)", -1, &stmt, nil) == SQLITE_OK
    else { throw failure }
    defer { sqlite3_finalize(stmt) }
    bind(document, stmt, 1)
    sqlite3_bind_int(stmt, 2, Int32(page))
    bind(text, stmt, 3)
    guard sqlite3_step(stmt) == SQLITE_DONE else { throw failure }
  }

  func search(_ query: String) throws -> [(String, Int, String)] {
    let terms = query.prefix(320).split { !$0.isLetter && !$0.isNumber }.prefix(14)
    guard !terms.isEmpty else { return [] }
    let expression = terms.map { "\"" + $0 + "\"*" }.joined(separator: " OR ")
    var stmt: OpaquePointer?
    let sql =
      "SELECT doc,n,snippet(pages,2,'','','…',32) FROM pages WHERE pages MATCH ? ORDER BY rank LIMIT 10"
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw failure }
    defer { sqlite3_finalize(stmt) }
    bind(expression, stmt, 1)
    var rows = [(String, Int, String)]()
    while sqlite3_step(stmt) == SQLITE_ROW {
      guard let doc = sqlite3_column_text(stmt, 0), let snippet = sqlite3_column_text(stmt, 2)
      else { continue }
      rows.append(
        (
          String(cString: doc), Int(sqlite3_column_int(stmt, 1)),
          String(String(cString: snippet).prefix(450))
        ))
    }
    return rows
  }
}
