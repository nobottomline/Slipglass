import AppKit
import LumaCore
import SwiftUI
import WebKit

/// This lane owns its own Codex thread. An answer in it never enters the quick
/// transcript, including when the user later enables web search.
@MainActor final class Research: NSObject, WKNavigationDelegate {
  struct Message: Codable {
    let question: String
    var answer = ""
    var steps = [String]()
    var sources = [LecturePage]()
    var incomplete = false
  }

  struct State: Encodable {
    var phase = "ready"
    var subject = ""
    var folder = ""
    var count = ""
    var error = ""
    var web = false
    var effort = ""
    var messages = [Message]()
    var version = 0
    var restored = ""
    var recovery = 0
  }

  let web: WKWebView
  let anchor: Int
  let settings: Settings
  private var ready = false
  private var snapshot: (Question, String?)
  private var session: CodexSession?
  private var library: LectureLibrary?
  private var job: Task<Void, Never>?
  private var renderTask: Task<Void, Never>?
  private var stamp = UUID()
  private var sessionID = UUID()
  private var chooser: NSOpenPanel?
  private(set) var state = State()
  private var closed = false
  var close: (() -> Void)?
  private var effort: ReasoningEffort {
    switch settings.effort {
    case .max, .xhigh: return settings.effort
    default: return .high
    }
  }
  var running: Bool { state.phase == "indexing" || state.phase == "running" }

  init(settings: Settings, anchor: Int, snapshot: (Question, String?), subject: String) {
    self.anchor = anchor
    self.settings = settings
    self.snapshot = snapshot
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let handler = StudyBridge()
    config.userContentController.addScriptMessageHandler(
      handler, contentWorld: .page, name: "study")
    web = WKWebView(frame: .zero, configuration: config)
    super.init()
    handler.owner = self
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")
    state.subject = String(subject.prefix(240))
    state.effort = effort.label
    state.web = settings.searchEnabled
    if let file = Self.file {
      web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
    }
  }

  static var file: URL? { Bundle.main.url(forResource: "research", withExtension: "html") }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = action.request.url else {
      decisionHandler(.cancel)
      return
    }
    if action.navigationType == .other && url.isFileURL
      && url.standardizedFileURL == Self.file?.standardizedFileURL
    {
      decisionHandler(.allow)
    } else {
      decisionHandler(.cancel)
      if (state.folder.isEmpty || state.web) && action.navigationType == .linkActivated
        && action.sourceFrame.isMainFrame && Renderer.sourceURL(url)
      {
        NSWorkspace.shared.open(url)
      }
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    ready = true
    publish()
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready = false
    if !closed { webView.reload() }
  }

  private func publish(streaming: Bool = false) {
    guard ready, !closed else { return }
    if streaming {
      guard renderTask == nil else { return }
      renderTask = Task { [weak self] in
        do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
        self?.publish()
      }
      return
    }
    renderTask?.cancel()
    renderTask = nil
    state.version += 1
    guard let bytes = try? JSONEncoder().encode(state),
      let value = try? JSONSerialization.jsonObject(with: bytes)
    else { return }
    web.callAsyncJavaScript(
      "window.updateStudy(state)", arguments: ["state": value],
      in: nil, in: .page, completionHandler: nil)
  }

  func dismissChooser() {
    chooser?.cancel(nil)
    chooser = nil
  }

  func shutdown() {
    closed = true
    close = nil
    dismissChooser()
    stop()
    renderTask?.cancel()
    web.stopLoading()
    web.configuration.userContentController.removeScriptMessageHandler(
      forName: "study", contentWorld: .page)
  }

  // Quit can follow Close immediately. Keep track of both current and already
  // closing threads until the command group is gone and its files are removed.
  private(set) static var closing = [UUID: Task<Void, Never>]()

  func stop() {
    stamp = UUID()
    sessionID = UUID()
    job?.cancel()
    job = nil
    if let session {
      session.cancel()
      let id = UUID()
      Self.closing[id] = Task {
        await session.waitForShutdown()
        Self.closing[id] = nil
      }
      self.session = nil
    }
    if state.phase == "indexing" {
      state.phase = "blocked"
      state.count = "Indexing stopped"
    }
    if state.phase == "running" {
      state.restored = state.messages.removeLast().question
      state.recovery += 1
      state.phase = state.messages.isEmpty ? "ready" : "done"
      state.error = "Stopped."
    }
    publish()
  }

  private func chooseFolder() {
    guard chooser == nil, !running, state.messages.isEmpty else { return }
    let panel = NSOpenPanel()
    panel.level = .floating
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Use Folder"
    panel.message =
      "Choose one course folder. LumaKey indexes PDF, Markdown and text files on this Mac."
    chooser = panel
    NSApp.activate(ignoringOtherApps: true)
    panel.begin { [weak self, weak panel] response in
      guard let self, let panel, self.chooser === panel else { return }
      self.chooser = nil
      if response == .OK, let url = panel.url, !self.closed { self.load(url) }
    }
  }

  private func removeFolder() {
    library = nil
    state.folder = ""
    state.count = ""
    state.phase = "ready"
    state.error = ""
    state.web = settings.searchEnabled
  }

  func load(_ url: URL) {
    guard !running, !closed, state.messages.isEmpty else { return }
    removeFolder()
    state.phase = "indexing"
    state.folder = url.lastPathComponent
    state.web = false
    let collection = LectureLibrary()
    let ticket = stamp
    publish()
    job = Task { [weak self] in
      do {
        let info = try await collection.load(url)
        guard let self, self.stamp == ticket else { return }
        self.library = collection
        self.state.web = self.settings.searchEnabled
        self.state.count =
          "\(info.documents) \(info.documents == 1 ? "file" : "files") · \(info.pages) \(info.pages == 1 ? "page" : "pages")"
        if info.skipped > 0 { self.state.count += " · Some files skipped" }
        self.state.phase = "ready"
        self.job = nil
        self.publish()
      } catch {
        guard let self, self.stamp == ticket else { return }
        self.state.phase = "blocked"
        self.state.count = "Could not index folder"
        self.state.error = error.localizedDescription
        self.job = nil
        self.publish()
      }
    }
  }

  private func record(_ event: StudyActivity, ticket: UUID) {
    guard stamp == ticket, state.phase == "running" else { return }
    let i = state.messages.count - 1
    switch event {
    case .action(let label): state.messages[i].steps.append(label)
    case .opened(let source):
      if !state.messages[i].sources.contains(source) { state.messages[i].sources.append(source) }
      state.messages[i].steps.append("Read \(source.title) · p. \(source.page)")
    }
    publish()
  }

  private func start(_ input: String) {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard state.phase == "ready" || state.phase == "done",
      state.folder.isEmpty || library != nil,
      !closed, !running, chooser == nil,
      !value.isEmpty || (!state.subject.isEmpty && state.messages.isEmpty)
    else { return }
    let first = state.messages.isEmpty
    let ticket = UUID()
    stamp = ticket
    state.restored = ""
    state.phase = "running"
    state.error = ""
    state.messages.append(Message(question: value))
    let i = state.messages.count - 1
    var question = Question.text(value)
    var caption: String?
    if first || session == nil {
      let id = UUID()
      sessionID = id
      let tools = StudyTools(library: library) { [weak self] event in
        guard let self, self.sessionID == id else { return }
        self.record(event, ticket: self.stamp)
      }
      let prompt = """
        Work through this task carefully. Independently verify the earlier answer if one is provided.
        Use Markdown and KaTeX, with \\( ... \\) inline and \\[ ... \\] for display math.
        \(settings.instructions)
        """
      session = CodexSession(
        prompt: prompt, model: settings.model, webSearch: state.web, study: tools)
      let prior = state.messages.dropLast().map {
        "User: " + $0.question + "\nAssistant: " + $0.answer
      }.joined(separator: "\n")
      let request =
        "\nResearch conversation:\n" + prior + "\nTask: "
        + (value.isEmpty ? "Check the original question and solve it independently." : value)
      switch snapshot.0 {
      case .png:
        question = snapshot.0
        caption = (snapshot.1 ?? "") + request
      case .text(let context): question = .text(context + request)
      case .wav: question = .text(request)
      }
    }
    guard let session else { return }
    let level = effort
    publish()
    job = Task { [weak self] in
      do {
        try await session.answer(
          question, imageInstruction: caption, effort: level,
          onSearch: { [weak self] in
            self?.record(.action("Searched the web"), ticket: ticket)
          }
        ) { [weak self] text in
          guard let self, self.stamp == ticket else { return }
          self.state.messages[i].answer += text
          self.publish(streaming: true)
        }
        guard let self, self.stamp == ticket else { return }
        if self.library != nil {
          var reply = self.state.messages[i]
          for page in self.state.messages.dropLast().flatMap(\.sources)
          where reply.answer.contains("[\(page.key)]") && !reply.sources.contains(page) {
            reply.sources.append(page)
          }
          reply.incomplete = reply.sources.isEmpty
          self.state.messages[i] = reply
        }
        self.state.phase = "done"
        self.job = nil
        self.publish()
      } catch {
        guard let self, self.stamp == ticket else { return }
        self.stop()
        self.state.error = error.localizedDescription
        self.publish()
      }
    }
  }

  fileprivate func command(_ name: String, text: String, index: Int) async -> Any? {
    guard !closed, text.utf8.count < 32000 else { return false }
    switch name {
    case "close": close?()
    case "folder": chooseFolder()
    case "remove" where !running && state.messages.isEmpty:
      removeFolder()
      publish()
    case "stop" where running: stop()
    case "send" where !running:
      start(text)
      return running
    case "copy" where state.messages.indices.contains(index):
      NSPasteboard.general.clearContents()
      return NSPasteboard.general.setString(state.messages[index].answer, forType: .string)
    case "page" where state.messages.indices.contains(index):
      guard let source = state.messages[index].sources.first(where: { $0.key == text }), let library
      else { return false }
      let ticket = stamp
      guard let item = try? await library.read(source.document, page: source.page), !closed,
        ticket == stamp
      else { return false }
      return ["text": item.text, "image": item.image?.base64EncodedString() ?? ""]
    default: return false
    }
    return true
  }
}

@MainActor private final class StudyBridge: NSObject, WKScriptMessageHandlerWithReply {
  weak var owner: Research?
  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler: @escaping @MainActor (Any?, String?) -> Void
  ) {
    guard message.frameInfo.isMainFrame,
      message.frameInfo.request.url?.standardizedFileURL == Research.file?.standardizedFileURL,
      let owner, let data = message.body as? [String: Any], let command = data["command"] as? String
    else {
      replyHandler(false, nil)
      return
    }
    let text = data["text"] as? String ?? ""
    let index = data["index"] as? Int ?? -1
    Task { @MainActor in
      let result = await owner.command(command, text: text, index: index)
      replyHandler(result, nil)
    }
  }
}

struct ResearchView: NSViewRepresentable {
  let study: Research
  func makeNSView(context: Context) -> WKWebView { study.web }
  func updateNSView(_ web: WKWebView, context: Context) {}
}
