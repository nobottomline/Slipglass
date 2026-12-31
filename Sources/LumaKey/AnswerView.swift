import LumaCore
import SwiftUI
import WebKit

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

@MainActor final class Renderer: NSObject, WKNavigationDelegate {
  let web: WKWebView
  private var ready = false
  private var text = ""
  private var finished = false
  private var previous = [[String: String]]()
  private var user = ""
  private(set) var revision = 0
  let actions = MessageActions()
  var canResearch = false
  private var selection = 0
  private var versions = 1
  private var anchor = -1
  private var sentRevision = -1

  func begin(_ exchanges: [Exchange], user: String, last: Exchange? = nil, anchor: Int = -1) {
    selection = last?.selected ?? 0
    versions = last?.count ?? 1
    self.anchor = anchor
    revision += 1
    previous = exchanges.map {
      [
        "user": $0.userText, "answer": $0.answer, "selection": String($0.selected),
        "versions": String($0.count),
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
    let prior = revision == sentRevision ? [] : previous
    sentRevision = revision
    web.callAsyncJavaScript(
      "await window.mathReady; window.canResearch = research; window.showThread(revision, previous, user, text, final, selection, versions, anchor)",
      arguments: [
        "research": canResearch, "revision": revision, "previous": prior, "selection": selection, "versions": versions,
        "anchor": anchor, "user": user, "text": text, "final": finished,
      ], in: nil, in: .page, completionHandler: nil)
  }
}
struct WebAnswer: NSViewRepresentable {
  let renderer: Renderer
  func makeNSView(context: Context) -> WKWebView { renderer.web }
  func updateNSView(_ web: WKWebView, context: Context) {}
}

@MainActor final class AnswerPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  // This accessory app has no main Edit menu to dispatch text shortcuts.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let editor = firstResponder as? NSTextView, editor.isFieldEditor
    {
      switch event.charactersIgnoringModifiers {
      case "a": editor.selectAll(nil)
      case "c": editor.copy(nil)
      case "v": editor.pasteAsPlainText(nil)
      case "x": editor.cut(nil)
      case "z": editor.undoManager?.undo()
      default: return super.performKeyEquivalent(with: event)
      }
      return true
    }
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let editor = firstResponder as? NSView {
      var view: NSView? = editor
      while let candidate = view {
        if candidate is WKWebView {
          if event.charactersIgnoringModifiers == "z", let undo = editor.undoManager {
            undo.undo()
            return true
          }
          let actions = ["a": "selectAll:", "x": "cut:", "c": "copy:", "v": "paste:"]
          if let key = event.charactersIgnoringModifiers, let action = actions[key],
            editor.tryToPerform(NSSelectorFromString(action), with: nil) { return true }
          break
        }
        view = candidate.superview
      }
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
  override func orderOut(_ sender: Any?) {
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
    orderFrontRegardless()
  }
  init(view: AnswerView) {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 415),
      styleMask: [.borderless, .nonactivatingPanel, .resizable],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    level = .floating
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
          }.disabled(app.recording || app.preparingAudio || app.dictating).help(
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
              Text("Ask a question").font(.headline)
              Text("Type below or capture a window.").foregroundStyle(.secondary)
            }
          }.padding(24)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      if !app.stoppedPrompt.isEmpty {
        HStack {
          Spacer()
          Button {
            app.editStopped()
          } label: {
            Image(systemName: "pencil")
          }.buttonStyle(.plain).help("Edit message")
          Text(app.stoppedPrompt).lineLimit(3).padding(9).background(
            .quaternary, in: RoundedRectangle(cornerRadius: 12))
        }.padding(.horizontal, 18)
      }
      if !app.busy && !app.draftImages.isEmpty {
        HStack {
          Label("\(app.draftImages.count) attached", systemImage: "photo.on.rectangle")
          Button {
            app.removeDraftImages()
          } label: {
            Image(systemName: "xmark")
          }
          .buttonStyle(.plain).help("Remove images")
          Spacer()
        }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 18)
      }
      if let error = app.problem, app.hasChat {
        Text(error).font(.callout).foregroundStyle(.red).lineLimit(2)
          .padding(.horizontal, 16).padding(.vertical, 4)
      }
      if app.recording || app.dictating || app.preparingAudio {
        if app.dictating && app.recording {
          Text("Transcribe sends audio to \(app.settings.provider) and adds the text to your draft.")
            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 3)
        }
        recordingControls
      } else {
        HStack(spacing: 10) {
          TextField(app.hasChat ? "Ask a follow-up…" : "Ask a question…", text: $app.draft)
            .textFieldStyle(.plain).font(.system(size: 14))
            .onSubmit { app.submit() }
            .accessibilityLabel("Message")
          Button { app.dictate() } label: {
            Image(systemName: "mic").font(.system(size: 17, weight: .medium))
              .frame(width: 26, height: 28).contentShape(Rectangle())
          }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(app.busy)
            .accessibilityLabel("Dictate a message")
          Button {
            if app.busy { app.stopReply() } else { app.submit() }
          } label: {
            Image(systemName: app.busy ? "stop.fill" : "arrow.up").font(
              .system(size: 14, weight: .semibold)
            )
            .foregroundStyle(app.busy || app.canSubmit ? Color.white : Color.secondary)
              .frame(width: 28, height: 28)
              .background(
              app.busy || app.canSubmit
                  ? Color(red: 0.03, green: 0.49, blue: 0.45) : Color.secondary.opacity(0.13),
                in: Circle())
          }.buttonStyle(.plain).disabled(!app.busy && !app.canSubmit)
            .help(app.busy ? "Stop" : "Send").accessibilityLabel(app.busy ? "Stop" : "Send")
        }.padding(.leading, 14).padding(.trailing, 7).frame(height: 42)
          .background(.background, in: RoundedRectangle(cornerRadius: 15))
          .overlay(RoundedRectangle(cornerRadius: 15).stroke(.quaternary))
          .padding(.horizontal, 14).padding(.bottom, 12).padding(.top, 4)
      }
    }.frame(minWidth: 330, minHeight: 270)
      .background(Color(nsColor: .windowBackgroundColor))
  }
}
