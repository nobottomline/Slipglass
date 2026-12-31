import LumaCore
import SwiftUI
import WebKit
import ImageIO

enum PastedImages: Sendable {
  case files([URL])
  case bytes([Data])

  func load() async throws -> [Data] {
    switch self {
    case .files(let files): return try await LectureLibrary.importImages(files)
    case .bytes(let items): return try await LectureLibrary.pastedImages(items)
    }
  }
}

extension NSPasteboard {
  // Read only after the user invokes Paste. Finder's TIFF may be a file icon.
  @MainActor func imagePayload() throws -> PastedImages? {
    let items = pasteboardItems ?? []
    if items.contains(where: { $0.types.contains(.fileURL) }) {
      let files = items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:)) }
      guard !files.isEmpty, files.count == items.count,
        files.allSatisfy({
          $0.isFileURL
            && ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff"].contains(
              $0.pathExtension.lowercased())
        })
      else { return nil }
      guard files.count <= 8 else { throw AssistantError("Paste up to eight images.") }
      return .files(files)
    }
    let types: [PasteboardType] = [.png, .init("public.jpeg"), .tiff, .init("public.heic")]
    var bytes = [Data]()
    var remaining = 64 * 1024 * 1024
    for item in items {
      guard let type = item.availableType(from: types) else { continue }
      guard bytes.count < 8, let data = item.data(forType: type), data.count <= remaining else {
        throw AssistantError("Paste up to eight images, 64 MB total before conversion.")
      }
      remaining -= data.count
      bytes.append(data)
    }
    return bytes.isEmpty ? nil : .bytes(bytes)
  }

  @MainActor func copyQuestion(_ text: String, images: [Data]) -> Bool {
    var items = images.map { bytes in
      let item = NSPasteboardItem()
      item.setData(bytes, forType: .png)
      return item
    }
    if !text.isEmpty {
      if items.isEmpty { items.append(NSPasteboardItem()) }
      items[0].setString(text, forType: .string)
    }
    guard !items.isEmpty else { return false }
    clearContents()
    return writeObjects(items)
  }
}

@MainActor final class MessageActions: NSObject, WKScriptMessageHandlerWithReply {
  var handle: ((Int, Int, String) -> Bool)?
  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler: @escaping @MainActor (Any?, String?) -> Void
  ) {
    guard message.frameInfo.isMainFrame, let url = message.frameInfo.request.url,
      url.isFileURL,
      url.standardizedFileURL
        == Bundle.main.url(forResource: "answer", withExtension: "html")?.standardizedFileURL,
      let data = message.body as? [String: Any],
      let revision = data["revision"] as? Int, let index = data["index"] as? Int,
      let action = data["action"] as? String
    else {
      replyHandler(false, nil)
      return
    }
    replyHandler(handle?(revision, index, action) ?? false, nil)
  }
}

// Only small, re-encoded previews enter WebKit. Original PNGs remain native.
enum ScreenshotPreview {
  static func jpeg(_ data: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 300,
          kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary)
    else { return nil }
    return NSBitmapImageRep(cgImage: thumbnail).representation(
      using: .jpeg, properties: [.compressionFactor: 0.82])
  }
}

@MainActor final class Renderer: NSObject, WKNavigationDelegate {
  let web: WKWebView
  private var ready = false
  private var text = ""
  private var finished = false
  private var previous = [[String: Any]]()
  private var previews = [String]()
  private var thumbnailCache = [Data: String]()
  private var user = ""
  private(set) var revision = 0
  let actions = MessageActions()
  var canResearch = false
  private var selection = 0
  private var versions = 1
  private var anchor = -1
  private var sentRevision = -1

  func begin(
    _ exchanges: [Exchange], user: String, images: [Data] = [], last: Exchange? = nil,
    anchor: Int = -1
  ) {
    selection = last?.selected ?? 0
    versions = last?.count ?? 1
    self.anchor = anchor
    revision += 1
    let pages = last?.question.images ?? images
    let retained = Set(exchanges.flatMap { $0.question.images } + pages)
    thumbnailCache = thumbnailCache.filter { retained.contains($0.key) }
    for image in retained where thumbnailCache[image] == nil {
      thumbnailCache[image] = ScreenshotPreview.jpeg(image)?.base64EncodedString()
    }
    previews = pages.compactMap { thumbnailCache[$0] }
    previous = exchanges.map {
      [
        "user": $0.userText, "answer": $0.answer, "selection": String($0.selected),
        "versions": String($0.count),
        "previews": $0.question.images.compactMap { thumbnailCache[$0] }
      ]
    }
    self.user = user
    render(last?.answer ?? "", final: last != nil)
  }

  func reset() { begin([], user: "") }
  func restore(_ exchanges: [Exchange], anchor: Int = -1) {
    guard let last = exchanges.last else {
      reset()
      return
    }
    begin(Array(exchanges.dropLast()), user: last.userText, last: last, anchor: anchor)
  }
  private var pending: Task<Void, Never>?
  var onReady: (() -> Void)?
  override init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.userContentController.addScriptMessageHandler(
      actions, contentWorld: .page, name: "messageAction")
    web = WKWebView(frame: .zero, configuration: config)
    super.init()
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")
    if let file = Bundle.main.url(forResource: "answer", withExtension: "html") {
      web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
    }
  }
  static func sourceURL(_ url: URL) -> Bool {
    url.scheme?.lowercased() == "https" && url.host?.isEmpty == false
      && url.user == nil && url.password == nil
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = action.request.url else { decisionHandler(.cancel); return }
    if action.navigationType == .other && url.isFileURL
      && url.standardizedFileURL == Bundle.main.url(forResource: "answer", withExtension: "html")?.standardizedFileURL
    {
      decisionHandler(.allow)
      return
    }
    decisionHandler(.cancel)
    if action.navigationType == .linkActivated && action.sourceFrame.isMainFrame && Self.sourceURL(url) {
      NSWorkspace.shared.open(url)
    }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready = false
    sentRevision = -1
    webView.reload()
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    ready = true
    flush()
    onReady?()
  }
  func render(_ value: String, final: Bool = false) {
    text = value
    finished = final
    guard ready else { return }
    if final || value.isEmpty {
      pending?.cancel()
      pending = nil
      flush()
      return
    }
    guard pending == nil else { return }
    pending = Task {
      do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
      pending = nil
      flush()
    }
  }
  private func flush() {
    let fresh = revision != sentRevision
    let prior = fresh ? previous : []
    sentRevision = revision
    web.callAsyncJavaScript(
      "await window.mathReady; window.canResearch = research; window.showThread(revision, previous, user, text, final, selection, versions, anchor, previews)",
      arguments: [
        "research": canResearch, "revision": revision, "previous": prior, "selection": selection, "versions": versions,
        "previews": fresh ? previews : [], "anchor": anchor, "user": user, "text": text,
        "final": finished
      ], in: nil, in: .page, completionHandler: nil)
  }
}
struct WebAnswer: NSViewRepresentable {
  let renderer: Renderer
  func makeNSView(context: Context) -> WKWebView { renderer.web }
  func updateNSView(_ web: WKWebView, context: Context) {}
}

// Accessory windows have no main Edit menu. Fall back to physical shortcut
// positions for layouts whose Command characters are not Latin.
extension NSEvent {
  var editingKey: String? {
    let flags = modifierFlags.intersection([.command, .control, .option, .shift])
    guard flags == .command || flags == [.command, .shift] else { return nil }
    let keys: [UInt16: String] = [0: "a", 6: "z", 7: "x", 8: "c", 9: "v"]
    let character = charactersIgnoringModifiers?.lowercased() ?? ""
    let key = character.utf8.count == 1 ? character : keys[keyCode]
    if flags.contains(.shift) { return key == "z" ? "redo" : nil }
    return key
  }
}

extension NSTextView {
  func handleEdit(_ key: String) -> Bool {
    switch key {
    case "a": selectAll(nil)
    case "c": copy(nil)
    case "v": pasteAsPlainText(nil)
    case "x": cut(nil)
    case "z": undoManager?.undo()
    case "redo": undoManager?.redo()
    default: return false
    }
    return true
  }
}

@MainActor final class AnswerPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  var pasteImages: ((WKWebView?) -> Bool)?
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard let key = event.editingKey, let editor = firstResponder as? NSView else {
      return super.performKeyEquivalent(with: event)
    }
    if let field = editor as? NSTextView, field.isFieldEditor {
      if key == "v", pasteImages?(nil) == true { return true }
      return field.handleEdit(key)
    }
    var view: NSView? = editor
    while let candidate = view {
      if let web = candidate as? WKWebView {
        if key == "v", pasteImages?(web) == true { return true }
        if let undo = editor.undoManager, key == "z" || key == "redo" {
          if key == "redo" { undo.redo() } else { undo.undo() }
          return true
        }
        let actions = ["a": "selectAll:", "x": "cut:", "c": "copy:", "v": "paste:"]
        if let action = actions[key], editor.tryToPerform(NSSelectorFromString(action), with: nil) {
          return true
        }
        break
      }
      view = candidate.superview
    }
    return super.performKeyEquivalent(with: event)
  }
  private var compactSize: NSSize?
  private(set) var researchOnLeft = false

  func expand() {
    guard compactSize == nil, let area = screen?.visibleFrame else { return }
    compactSize = frame.size
    researchOnLeft = frame.minX - area.minX > area.maxX - frame.maxX
    resize(to: NSSize(width: max(840, frame.width * 2), height: max(530, frame.height)), in: area)
  }

  func collapse() {
    guard let size = compactSize else { return }
    compactSize = nil
    if let area = screen?.visibleFrame { resize(to: size, in: area) }
  }

  private func resize(to size: NSSize, in area: NSRect) {
    let w = min(size.width, area.width)
    let h = min(size.height, area.height)
    let x = researchOnLeft ? frame.maxX - w : frame.minX
    let rect = NSRect(x: max(area.minX, min(x, area.maxX - w)),
                      y: max(area.minY, min(frame.maxY - h, area.maxY - h)), width: w, height: h)
    setFrame(rect, display: true)
  }

  override func cancelOperation(_ sender: Any?) { escape?() }
  var escape: (() -> Void)?
  var didHide: (() -> Void)?
  private var galleryWatch: Task<Void, Never>?

  func updateGalleryLevel(_ visible: Bool) {
    let desired =
      visible ? NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1) : .floating
    if level != desired { level = desired }
  }

  // Opening or closing a photo does not change the frontmost application.
  // Check window metadata only while Telegram and this panel are both visible.
  @objc private func foregroundChanged() {
    galleryWatch?.cancel()
    galleryWatch = nil
    guard isVisible, ScreenInput.telegramIsActive else {
      updateGalleryLevel(false)
      return
    }
    updateGalleryLevel(ScreenInput.galleryVisible)
    galleryWatch = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
        guard let self, self.isVisible else { return }
        self.updateGalleryLevel(ScreenInput.galleryVisible)
      }
    }
  }

  override func orderOut(_ sender: Any?) {
    galleryWatch?.cancel()
    galleryWatch = nil
    super.orderOut(sender)
    didHide?()
  }
  func present() {
    (contentView as? CaptureShield)?.refresh()
    if isMiniaturized { deminiaturize(nil) }
    if let screen = NSScreen.screens.first(where: {
      NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
    }) {
      let area = screen.visibleFrame
      if !area.contains(frame) {
        let size = NSSize(
          width: min(frame.width, area.width), height: min(frame.height, area.height))
        let target = NSRect(
          x: max(area.minX, area.maxX - size.width - 22),
          y: max(area.minY, area.maxY - size.height - 24), width: size.width, height: size.height)
        setFrame(target, display: false)
      }
    }
    updateGalleryLevel(ScreenInput.galleryVisible)
    orderFrontRegardless()
    foregroundChanged()
  }
  init(view: AnswerView) {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 415),
      styleMask: [.borderless, .nonactivatingPanel, .resizable],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    acceptsMouseMovedEvents = true
    level = .floating
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(foregroundChanged),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
    hidesOnDeactivate = false
    minSize = NSSize(width: 330, height: 270)
    let host = NSHostingView(rootView: view)
    host.safeAreaRegions = []
    setProtectedContent(host)
    if let frame = NSScreen.main?.visibleFrame {
      setFrameTopLeftPoint(NSPoint(x: frame.maxX - self.frame.width - 22, y: frame.maxY - 24))
    }
  }
}

struct AnswerView: View {
  @ObservedObject var app: Assistant
  var body: some View {
    Group {
      if app.confirmingVoice {
        voiceConsent
      } else {
        GeometryReader { geo in
          let split = geo.size.width >= 674
          let side = split || !app.quickInFront ? app.research : nil
          let single = side != nil && !split
          HStack(spacing: 0) {
            if let research = side, app.panel.researchOnLeft {
              ResearchView(study: research).id(ObjectIdentifier(research))
              if split { Divider() }
            }
            if !single {
              conversation.frame(width: side == nil ? geo.size.width : floor(geo.size.width / 2))
            }
            if let research = side, !app.panel.researchOnLeft {
              if split { Divider() }
              ResearchView(study: research).id(ObjectIdentifier(research))
            }
          }.frame(width: geo.size.width, height: geo.size.height)
        }
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(nsColor: .windowBackgroundColor))
  }

  private var voiceConsent: some View {
    VStack(spacing: 14) {
      Image(systemName: "waveform").font(.largeTitle).foregroundStyle(.teal)
      Text("Record audio from \(app.settings.call)?").font(.headline)
      HStack(spacing: 12) {
        Button("Cancel") { app.cancel() }
        Button("Start Recording") { app.approveVoice() }
          .buttonStyle(.borderedProminent).tint(.teal)
      }.controlSize(.large)
    }.padding(20).frame(maxWidth: 360)
  }

  private var recordingControls: some View {
    HStack(spacing: 8) {
      if app.recording {
        Image(systemName: app.dictating ? "mic.fill" : "waveform")
          .foregroundStyle(.red).frame(width: 18)
        Text(app.status.replacingOccurrences(of: "Recording · ", with: ""))
          .font(.body.monospacedDigit()).foregroundStyle(.red)
      } else {
        ProgressView().controlSize(.small)
        Text(app.status).font(.callout).lineLimit(1)
      }
      Spacer(minLength: 0)
      Button("Cancel") { app.cancel() }
        .buttonStyle(.plain).padding(.horizontal, 4).frame(height: 30)
        .accessibilityLabel("Cancel recording")
      if app.recording {
        Button { app.stopRecording() } label: {
          Label(app.dictating ? "Transcribe" : "Send",
            systemImage: app.dictating ? "checkmark" : "arrow.up")
            .font(.callout.weight(.semibold)).fixedSize()
            .padding(.horizontal, 10).frame(height: 30)
            .background(Color(red: 0.03, green: 0.46, blue: 0.43), in: Capsule())
        }.buttonStyle(.plain).foregroundStyle(.white)
      }
    }.padding(.leading, 12).padding(.trailing, 6).frame(height: 42)
      .background(.background, in: RoundedRectangle(cornerRadius: 15))
      .overlay(RoundedRectangle(cornerRadius: 15).stroke(.quaternary))
      .padding(.horizontal, 14).padding(.bottom, 12).padding(.top, 4)
  }

  private var conversation: some View {
    VStack(spacing: 0) {
      HStack(spacing: 9) {
        Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.teal)
        Text("LumaKey").font(.system(size: 14, weight: .semibold))
        Spacer()
        if app.busy && app.status == "Searching the web…" && app.hasChat {
          Label("Searching…", systemImage: "globe").font(.caption).foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Group {
          Button {
            if app.research == nil || (app.quickInFront && app.panel.frame.width < 674) {
              app.revealResearch()
            } else {
              app.endResearch()
            }
          } label: {
            Image(systemName: app.research == nil ? "book" : "book.fill")
              .frame(width: 18).foregroundStyle(app.research == nil ? Color.primary : .teal)
          }.disabled(app.audioActive || app.importing).help(
            app.research == nil ? "Research" : "Close research")
        }
        Button {
          app.clearChat()
        } label: {
          Image(systemName: "square.and.pencil").frame(width: 18)
        }.disabled(
          app.busy
            || (!app.hasChat && app.draft.isEmpty && app.draftImages.isEmpty && app.problem == nil
              && app.research == nil)
        )
          .accessibilityLabel("New chat")
        Button {
          app.preferences()
        } label: {
          Image(systemName: "slider.horizontal.3")
        }.accessibilityLabel("Settings")
        Button {
          app.toggle()
        } label: {
          Image(systemName: "xmark")
        }.accessibilityLabel("Hide")
      }.buttonStyle(.plain).padding(.horizontal, 18).frame(height: 46)
      Divider()
      ZStack {
        WebAnswer(renderer: app.renderer).opacity(app.hasChat ? 1 : 0)
        if !app.hasChat {
          VStack(spacing: 13) {
            if app.recording {
              Image(systemName: "waveform").font(.system(size: 33)).foregroundStyle(.red)
              Text(app.dictating ? "Dictation" : app.settings.call).font(.headline)
              if app.item == nil {
                Text("Hiding the panel discards the recording.").font(.callout).foregroundStyle(.secondary)
              }
            } else if app.busy {
              ProgressView().controlSize(.small)
              Text(app.status).foregroundStyle(.secondary)
            } else if let error = app.problem {
              Image(systemName: "exclamationmark.circle").font(.title2)
              Text(error).multilineTextAlignment(.center).textSelection(.enabled)
              Button("Settings") { app.preferences() }
            } else {
              Image(systemName: "viewfinder").font(.largeTitle).foregroundStyle(.teal)
              Text("Ask about an image").font(.headline)
              Text("Paste with ⌘V or capture a window.").foregroundStyle(.secondary)
            }
          }.padding(24)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      if !app.stoppedPrompt.isEmpty {
        VStack(alignment: .trailing, spacing: 3) {
          Text(app.stoppedPrompt).lineLimit(3).padding(9).background(
            .quaternary, in: RoundedRectangle(cornerRadius: 12))
          HStack(spacing: 2) {
            Button {
              app.copyStopped()
            } label: {
              Image(systemName: "doc.on.doc").frame(width: 26, height: 26)
            }.help("Copy message")
            Button {
              app.editStopped()
            } label: {
              Image(systemName: "pencil").frame(width: 26, height: 26)
            }.help("Edit message")
          }.buttonStyle(.plain).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 18)
      }
      if !app.busy && !app.draftImages.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 9) {
            ForEach(app.draftImages.indices, id: \.self) { index in
              DraftThumbnail(data: app.draftImages[index]) { app.removeDraftImage(at: index) }
            }
          }.padding(.trailing, 6).padding(.top, 6)
        }.frame(height: 61).padding(.horizontal, 15)
      }
      if let error = app.problem, app.hasChat {
        Text(error).font(.callout).foregroundStyle(.red).lineLimit(2)
          .padding(.horizontal, 16).padding(.vertical, 4)
      }
      if app.audioActive {
        if app.dictating && app.recording {
          Text("Transcribe sends audio to \(app.settings.provider) and adds the text to your draft.")
            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 3)
        }
        recordingControls
      } else {
        HStack(spacing: 10) {
          TextField(
            app.acceptsSteer
              ? "Refine this answer…" : app.hasChat ? "Ask a follow-up…" : "Ask a question…",
            text: $app.draft
          )
            .textFieldStyle(.plain).font(.system(size: 14))
            .onSubmit { app.submit() }
            .accessibilityLabel("Message")
          if app.busy {
            Button {
              app.stopReply()
            } label: {
              Image(systemName: "stop.fill").font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Stop").accessibilityLabel("Stop")
          } else {
            Button {
              app.dictate()
            } label: {
              Image(systemName: "mic").font(.system(size: 17, weight: .medium))
                .frame(width: 26, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(.secondary)
              .accessibilityLabel("Dictate a message")
          }
          Button {
            app.submit()
          } label: {
            Image(systemName: "arrow.up").font(.system(size: 14, weight: .semibold))
              .foregroundStyle(app.canSubmit ? Color.white : Color.secondary)
              .frame(width: 28, height: 28)
              .background(
                app.canSubmit
                  ? Color(red: 0.03, green: 0.49, blue: 0.45) : Color.secondary.opacity(0.13),
                in: Circle())
          }.buttonStyle(.plain).disabled(!app.canSubmit)
            .help(app.acceptsSteer ? "Steer" : "Send").accessibilityLabel(
              app.acceptsSteer ? "Steer" : "Send")
        }.padding(.leading, 14).padding(.trailing, 7).frame(height: 42)
          .background(.background, in: RoundedRectangle(cornerRadius: 15))
          .overlay(RoundedRectangle(cornerRadius: 15).stroke(.quaternary))
          .padding(.horizontal, 14).padding(.bottom, 12).padding(.top, 4)
      }
    }.frame(minWidth: 330, minHeight: 270)
      .background(Color(nsColor: .windowBackgroundColor))
  }
}

private struct DraftThumbnail: View {
  let data: Data
  let remove: () -> Void
  @State private var preview: NSImage?
  var body: some View {
    ZStack {
      if let preview {
        Image(nsImage: preview).resizable().scaledToFit()
      } else {
        Image(systemName: "photo").foregroundStyle(.secondary)
      }
    }
    .frame(width: 74, height: 50)
    .background(.quaternary).clipShape(RoundedRectangle(cornerRadius: 8))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
    .overlay(alignment: .topTrailing) {
      Button(action: remove) {
        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
          .foregroundStyle(.white).frame(width: 17, height: 17)
          .background(.black.opacity(0.78), in: Circle())
      }.buttonStyle(.plain).offset(x: 5, y: -5).help("Remove screenshot")
    }
    .task(id: data) {
      preview = ScreenshotPreview.jpeg(data).flatMap(NSImage.init(data:))
    }
  }
}
