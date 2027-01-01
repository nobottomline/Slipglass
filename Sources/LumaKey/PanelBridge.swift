import AppKit
import LumaCore
import WebKit

/// Encodes `nil` explicitly as JSON `null` so TypeScript nullable fields are always present.
@propertyWrapper
struct JSONNullable<T: Encodable>: Encodable {
  var wrappedValue: T?
  init(wrappedValue: T? = nil) { self.wrappedValue = wrappedValue }
  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    if let value = wrappedValue {
      try container.encode(value)
    } else {
      try container.encodeNil()
    }
  }
}

// MARK: - Panel Wire Types (mirrors web/src/bridge/types.ts)

struct QuickMessagePayload: Encodable {
  let id: String
  let userText: String
  let previews: [String]
  let answer: String
  let selected: Int
  let count: Int
}

// Identical pages can occur more than once, even in the same draft.
struct DraftPage {
  let id = UUID().uuidString
  let data: Data
}

struct DraftThumbnailPayload: Encodable {
  let id: String
  let preview: String
}

struct AudioBannerPayload: Encodable {
  let active: Bool
  let mode: String // "call" | "dictation"
  let recording: Bool
  let ready: Bool
  let timer: String
  let sourceLabel: String
  let providerLabel: String
  let hasMenuIndicator: Bool
}

struct QuickStatePayload: Encodable {
  let revision: Int
  let messages: [QuickMessagePayload]
  let pendingUserText: String
  let pendingPreviews: [String]
  let streamingAnswer: String
  let isStreaming: Bool
  @JSONNullable var regeneratingIndex: Int? = nil
  let anchorIndex: Int
  let draft: String
  let draftRevision: Int
  let draftImages: [DraftThumbnailPayload]
  let stoppedPrompt: String
  let busy: Bool
  let importing: Bool
  let acceptsSteer: Bool
  let canSubmit: Bool
  let canResearch: Bool
  let status: String
  @JSONNullable var error: String? = nil
  let callAppName: String
  let captureDisplay: Bool
  let captureShortcut: String
  let collectShortcut: String
  let collecting: Bool
  let sendingPages: Bool
  let callShortcut: String
  let providerLabel: String
  let modelLabel: String
  let effortLabel: String
  let webSearchEnabled: Bool
  @JSONNullable var audio: AudioBannerPayload? = nil
}

struct ResearchMessagePayload: Encodable {
  let id: String
  let question: String
  let previews: [String]
  let attachmentNames: [String]
  let answer: String
  let steps: [String]
  let sources: [LecturePage]
  let incomplete: Bool
  let selected: Int
  let count: Int
}

struct ResearchMicPayload: Encodable {
  let active: Bool
  let label: String
  let ready: Bool
}

struct ResearchStatePayload: Encodable {
  let conversationId: String
  let version: Int
  let anchor: Int
  let anchorIndex: Int
  let phase: String
  let subject: String
  let folderName: String
  let folderCount: String
  let folders: [CourseFolderPayload]
  let canEditFolders: Bool
  @JSONNullable var error: String? = nil
  let webSearchEnabled: Bool
  let effortLabel: String
  let providerLabel: String
  let messages: [ResearchMessagePayload]
  let draft: String
  let draftRevision: Int
  let restoreMode: String
  let restoredText: String
  let attachments: [String]
  let attachmentPreviews: [DraftThumbnailPayload]
  let stoppedPrompt: String
  @JSONNullable var mic: ResearchMicPayload? = nil
}

struct PanelLayoutPayload: Encodable {
  let researchOpen: Bool
  let researchOnLeft: Bool
  let quickInFront: Bool
  let activePane: String
  let researchTransition: String // "idle" | "opening" | "closing"
  @JSONNullable var quickShare: Double? = nil
}

struct PanelStatePayload: Encodable {
  let layout: PanelLayoutPayload
  let quick: QuickStatePayload
  @JSONNullable var research: ResearchStatePayload? = nil
}

struct StreamDeltaPayload: Encodable {
  let target: String // "quick" | "research"
  let revision: Int
  let text: String
}

struct PanelCommandEnvelope: Decodable {
  let type: String
  let pane: String?
  let index: Int?
  let revision: Int?
  let draftRevision: Int?
  let steering: Bool?
  let action: String?
  let text: String?
  let messageId: String?
  let key: String?
  let id: String?
  let regions: [DragRectPayload]?
  let excluded: [DragRectPayload]?
  let overlayOpen: Bool?
}

// MARK: - PanelBridge

@MainActor final class PanelBridge: NSObject, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
  let web: LumaWebView
  private var ready = false
  private var latestState: PanelStatePayload?
  private var quickStreamPending: Task<Void, Never>?
  private var researchStreamPending: Task<Void, Never>?
  private var pendingQuickDelta: StreamDeltaPayload?
  private var pendingResearchDelta: StreamDeltaPayload?
  private var thumbnailCache = [Data: String]()

  var onCommand: ((PanelCommandEnvelope) async -> Any?)?
  var onContentProcessTerminated: (() -> Void)?
  var onReady: (() -> Void)?
  var allowExternalLinks: (() -> Bool)?

  static var fileURL: URL? {
    Bundle.main.url(forResource: "panel", withExtension: "html")
  }

  static func sourceURL(_ url: URL) -> Bool {
    url.scheme?.lowercased() == "https" && url.host?.isEmpty == false
      && url.user == nil && url.password == nil
  }

  override init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    web = LumaWebView(frame: .zero, configuration: config)
    super.init()
    config.userContentController.addScriptMessageHandler(
      self, contentWorld: .page, name: "lumaPanel")
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")
    if let file = Self.fileURL {
      web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
    }
  }

  func shutdown() {
    quickStreamPending?.cancel()
    researchStreamPending?.cancel()
    web.stopLoading()
    web.configuration.userContentController.removeScriptMessageHandler(
      forName: "lumaPanel", contentWorld: .page)
  }

  // MARK: - Thumbnail cache (only small <=300px JPEGs ever cross into WebKit)

  func thumbnails(for images: [DraftPage], retaining activeImages: Set<Data>) -> [DraftThumbnailPayload] {
    pruneThumbnails(retaining: activeImages)
    return images.map { page in
      DraftThumbnailPayload(id: page.id, preview: cachedThumbnail(for: page.data) ?? "")
    }
  }

  func previewStrings(for images: [Data], retaining activeImages: Set<Data>) -> [String] {
    pruneThumbnails(retaining: activeImages)
    return images.map { cachedThumbnail(for: $0) ?? "" }
  }

  private func pruneThumbnails(retaining activeImages: Set<Data>) {
    if thumbnailCache.count > activeImages.count + 16 {
      thumbnailCache = thumbnailCache.filter { activeImages.contains($0.key) }
    }
  }

  private func cachedThumbnail(for data: Data) -> String? {
    if let existing = thumbnailCache[data] { return existing }
    guard let jpeg = ScreenshotPreview.jpeg(data) else { return nil }
    let entry = jpeg.base64EncodedString()
    thumbnailCache[data] = entry
    return entry
  }

  // MARK: - State & Streaming Delivery

  func publish(_ state: PanelStatePayload) {
    latestState = state
    quickStreamPending?.cancel()
    quickStreamPending = nil
    pendingQuickDelta = nil
    researchStreamPending?.cancel()
    researchStreamPending = nil
    pendingResearchDelta = nil
    guard ready else { return }
    pushState(state)
  }

  /// Publishes state and awaits one WebKit paint frame (with a tight timeout)
  /// so an animated window reveal never opens onto a stale/unrendered frame.
  func publishAndCommit(_ state: PanelStatePayload) async {
    latestState = state
    quickStreamPending?.cancel()
    quickStreamPending = nil
    pendingQuickDelta = nil
    researchStreamPending?.cancel()
    researchStreamPending = nil
    pendingResearchDelta = nil
    guard ready, let object = encodeToJSONObject(state) else { return }
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      var resumed = false
      let resumeOnce: @MainActor () -> Void = {
        guard !resumed else { return }
        resumed = true
        continuation.resume()
      }
      let timeout = Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(55))
        resumeOnce()
      }
      self.web.callAsyncJavaScript(
        """
        await window.mathReady;
        window.lumaPanel?.setState(state);
        if (!document.hidden) {
          await new Promise(resolve => requestAnimationFrame(() => resolve()));
        }
        """,
        arguments: ["state": object], in: nil, in: .page
      ) { _ in
        MainActor.assumeIsolated {
          timeout.cancel()
          resumeOnce()
        }
      }
    }
  }

  /// Waits one display frame (bounded to 35ms) after a geometry pin so WebKit's
  /// synchronous resize handler paints the expanded split before the window opens.
  func waitNextFrame() async {
    guard ready else { return }
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      var resumed = false
      let resumeOnce: @MainActor () -> Void = {
        guard !resumed else { return }
        resumed = true
        continuation.resume()
      }
      let timeout = Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(35))
        resumeOnce()
      }
      self.web.callAsyncJavaScript(
        """
        if (!document.hidden) {
          await new Promise(resolve => requestAnimationFrame(() => resolve()));
        }
        """,
        arguments: [:], in: nil, in: .page
      ) { _ in
        MainActor.assumeIsolated {
          timeout.cancel()
          resumeOnce()
        }
      }
    }
  }

  func pushStreamDelta(target: String, revision: Int, text: String) {
    let payload = StreamDeltaPayload(target: target, revision: revision, text: text)
    if target == "quick" {
      pendingQuickDelta = payload
      guard ready, quickStreamPending == nil else { return }
      quickStreamPending = Task { [weak self] in
        do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
        guard let self else { return }
        self.quickStreamPending = nil
        if let delta = self.pendingQuickDelta {
          self.pendingQuickDelta = nil
          self.flushDelta(delta)
        }
      }
    } else {
      pendingResearchDelta = payload
      guard ready, researchStreamPending == nil else { return }
      researchStreamPending = Task { [weak self] in
        do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
        guard let self else { return }
        self.researchStreamPending = nil
        if let delta = self.pendingResearchDelta {
          self.pendingResearchDelta = nil
          self.flushDelta(delta)
        }
      }
    }
  }

  private func pushState(_ state: PanelStatePayload) {
    guard let object = encodeToJSONObject(state) else { return }
    web.callAsyncJavaScript(
      "await window.mathReady; window.lumaPanel?.setState(state)",
      arguments: ["state": object], in: nil, in: .page, completionHandler: nil)
  }

  private func flushDelta(_ delta: StreamDeltaPayload) {
    guard let object = encodeToJSONObject(delta) else { return }
    web.callAsyncJavaScript(
      "window.lumaPanel?.setStreamText(delta)",
      arguments: ["delta": object], in: nil, in: .page, completionHandler: nil)
  }

  private func encodeToJSONObject<T: Encodable>(_ value: T) -> Any? {
    guard let bytes = try? JSONEncoder().encode(value),
      let object = try? JSONSerialization.jsonObject(with: bytes)
    else { return nil }
    return object
  }

  // MARK: - WKNavigationDelegate

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = action.request.url else {
      decisionHandler(.cancel)
      return
    }
    if (action.navigationType == .other || action.navigationType == .reload) && url.isFileURL
      && url.standardizedFileURL == Self.fileURL?.standardizedFileURL
    {
      decisionHandler(.allow)
      return
    }
    decisionHandler(.cancel)
    if action.navigationType == .linkActivated && action.sourceFrame.isMainFrame
      && Self.sourceURL(url) && (allowExternalLinks?() ?? true)
    {
      NSWorkspace.shared.open(url)
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    ready = true
    if let onReady {
      onReady()
    } else if let state = latestState {
      pushState(state)
    }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready = false
    web.clearDragRegions()
    quickStreamPending?.cancel()
    quickStreamPending = nil
    pendingQuickDelta = nil
    researchStreamPending?.cancel()
    researchStreamPending = nil
    pendingResearchDelta = nil
    onContentProcessTerminated?()
    if let file = Self.fileURL {
      webView.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
    }
  }

  // MARK: - WKScriptMessageHandlerWithReply

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler: @escaping @MainActor (Any?, String?) -> Void
  ) {
    guard message.frameInfo.isMainFrame,
      let url = message.frameInfo.request.url, url.isFileURL,
      url.standardizedFileURL == Self.fileURL?.standardizedFileURL,
      JSONSerialization.isValidJSONObject(message.body),
      let data = try? JSONSerialization.data(withJSONObject: message.body),
      let command = try? JSONDecoder().decode(PanelCommandEnvelope.self, from: data)
    else {
      replyHandler(false, nil)
      return
    }
    if command.type == "setDragRegions" {
      web.updateDragRegions(
        regions: (command.regions ?? []).map(\.cgRect),
        excluded: (command.excluded ?? []).map(\.cgRect),
        overlayOpen: command.overlayOpen ?? false
      )
      replyHandler(true, nil)
      return
    }
    if command.type == "windowDrag" {
      web.performWindowDrag()
      replyHandler(true, nil)
      return
    }
    Task { @MainActor [weak self] in
      let result = await self?.onCommand?(command) ?? false
      replyHandler(result, nil)
    }
  }
}
