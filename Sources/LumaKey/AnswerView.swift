import KeyboardShortcuts
import SwiftUI
import WebKit

@MainActor final class Renderer: NSObject, WKNavigationDelegate {
  let web: WKWebView
  private var ready = false
  private var text = ""
  private var finished = false
  private var pending: Task<Void, Never>?
  var onReady: (() -> Void)?
  override init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    web = WKWebView(frame: .zero, configuration: config)
    super.init()
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")
    if let file = Bundle.main.url(forResource: "answer", withExtension: "html") {
      web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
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
    web.callAsyncJavaScript(
      "await window.mathReady;window.showAnswer(text,final);if (!text) window.scrollTo(0,0)",
      arguments: ["text": text, "final": finished], in: nil, in: .page, completionHandler: nil)
  }
}
struct WebAnswer: NSViewRepresentable {
  let renderer: Renderer
  func makeNSView(context: Context) -> WKWebView { renderer.web }
  func updateNSView(_ web: WKWebView, context: Context) {}
}

@MainActor final class AnswerPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { escape?() }
  var escape: (() -> Void)?
  func present() {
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
      styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel, .resizable],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      standardWindowButton(button)?.isHidden = true
    }
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
    isMovableByWindowBackground = true
    hidesOnDeactivate = false
    sharingType = .none
    minSize = NSSize(width: 330, height: 270)
    let host = NSHostingView(rootView: view)
    host.safeAreaRegions = []
    contentView = host
    if let frame = NSScreen.main?.visibleFrame {
      setFrameTopLeftPoint(NSPoint(x: frame.maxX - self.frame.width - 22, y: frame.maxY - 24))
    }
  }
}

struct AnswerView: View {
  @ObservedObject var app: Assistant
  @State private var copied = false
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 9) {
        Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.teal)
        Text("LumaKey").font(.system(size: 14, weight: .semibold))
        Spacer()
        if app.busy {
          Button {
            app.cancel()
          } label: {
            Image(systemName: "stop.circle")
          }.help("Отменить")
        }
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(app.text, forType: .string)
          copied = true
          Task {
            try? await Task.sleep(for: .seconds(1))
            copied = false
          }
        } label: {
          Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: 18)
        }
        .disabled(app.text.isEmpty).help("Скопировать")
        Button {
          app.preferences()
        } label: {
          Image(systemName: "slider.horizontal.3")
        }.help("Настройки")
        Button {
          app.toggle()
        } label: {
          Image(systemName: "xmark")
        }.help("Скрыть")
      }.buttonStyle(.plain).padding(.horizontal, 18).frame(height: 46)
      Divider()
      ZStack {
        WebAnswer(renderer: app.renderer).opacity(app.text.isEmpty ? 0 : 1)
        if app.text.isEmpty {
          VStack(spacing: 13) {
            if app.recording {
              Image(systemName: "waveform").font(.system(size: 33)).foregroundStyle(.red)
              Text(app.settings.call).font(.headline)
              Button("Остановить и отправить") { app.voice() }.buttonStyle(.borderedProminent).tint(
                .teal)
            } else if app.busy {
              ProgressView().controlSize(.small)
              Text(app.status).foregroundStyle(.secondary)
            } else if let error = app.problem {
              Image(systemName: "exclamationmark.circle").font(.title2)
              Text(error).multilineTextAlignment(.center).textSelection(.enabled)
              Button("Настройки") { app.preferences() }
            } else {
              Image(systemName: "viewfinder").font(.largeTitle).foregroundStyle(.teal)
              Text("Вопрос с экрана или из звонка").font(.headline)
              Text("Используй сочетание клавиш или меню LumaKey.").foregroundStyle(.secondary)
            }
          }.padding(24)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      Divider()
      HStack(spacing: 7) {
        Circle().fill(app.problem != nil || app.recording ? Color.red : .teal).frame(
          width: 7, height: 7)
        Text(app.problem != nil && !app.text.isEmpty ? "Ответ прерван" : app.status).lineLimit(1)
        Spacer()
        Text(app.settings.provider).lineLimit(1)
      }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 18).frame(
        height: 36)
    }.frame(minWidth: 330, minHeight: 270)
  }
}
