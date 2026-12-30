import AppKit
import KeyboardShortcuts
import LumaCore
import SwiftUI

@MainActor protocol CallRecording: AnyObject {
  func start(bundleID: String) async throws
  func stop() async throws -> Data
  func cancel()
}

extension CallAudio: CallRecording {}

@MainActor
final class Assistant: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate,
  ObservableObject
{
  @Published var settings = Settings.load() ?? Settings()
  @Published var text = ""
  @Published var draft = ""
  @Published private(set) var history: [Exchange] = []
  @Published private(set) var pendingText = ""
  var hasChat: Bool { !history.isEmpty || !pendingText.isEmpty || !text.isEmpty }
  @Published private(set) var lostAttachment = false
  private var hasAttachment = false
  private func interruptedTurn() {
    if hasAttachment && !settings.api { lostAttachment = true }
    if !pendingText.isEmpty {
      draft = draft.isEmpty ? pendingText : pendingText + " " + draft
    }
    text = history.last?.answer ?? ""
    renderer.restore(history)
  }
  var canSubmit: Bool {
    !busy && !confirmingVoice && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  @Published var problem: String?
  @Published var busy = false
  @Published var recording = false
  @Published var status = "Готово"
  let renderer = Renderer()
  lazy var panel = AnswerPanel(view: AnswerView(app: self))
  let setup = SetupStatus()
  var apiProvider: (Settings) throws -> HTTPProvider = { settings in
    try HTTPProvider(
      base: settings.base, model: settings.apiModel, key: Credentials.read(settings.base))
  }
  var capture: (Bool) async throws -> Data = { try await ScreenInput.png(display: $0) }
  private(set) var prefs: NSWindow?
  private(set) var item: NSStatusItem?
  private var zoomSession: NSRunningApplication?
  private var timer: Task<Void, Never>?
  private(set) var job: Task<Void, Never>?
  var makeRecorder: (@escaping @MainActor @Sendable () -> Void) -> any CallRecording = {
    CallAudio(interrupted: $0)
  }
  private var audio: (any CallRecording)?
  private var codex: CodexSession?
  private var regenerating: Int?
  var clipboard = NSPasteboard.general
  private var generation = UUID()
  @Published private(set) var confirmingVoice = false
  private var voiceApproved = false
  private var panelWasVisible = false
  private var window: RecordingWindow?
  private let expired = AssistantError("Запись удалена. Лимит — одна минута.")
  private var configured = Settings.load() != nil
  private let verify = CommandLine.arguments.contains("--verify")

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    renderer.actions.handle = { [weak self] revision, index, action in
      guard let self, revision == self.renderer.revision else { return false }
      return self.act(action, at: index)
    }
    panel.escape = { [weak self] in self?.cancel() }
    if verify || CommandLine.arguments.contains("--demo") {
      settings = Settings()
      demo()
      history = [Exchange(question: .text("Реши 2x² − 5x − 3 = 0."), answer: text)]
      if verify { return }
    }
    setup.changed = { [weak self] in self?.menu() }
    #if SETUP_CHECK
      runSetupChecks()
      return
    #else
      observeZoom()
      registerShortcuts()
      setup.refreshAccess()
      menu()
      if (!configured || !setup.screenAllowed || !setup.unavailable.isEmpty)
        && !CommandLine.arguments.contains("--demo")
      {
        preferences()
      }
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(refreshShortcuts), name: NSWorkspace.didWakeNotification,
        object: nil)
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(refreshShortcuts),
        name: NSWorkspace.sessionDidBecomeActiveNotification,
        object: nil)
    #endif
  }

  func registerShortcuts() {
    setup.shortcuts.pressed = { [weak self] name in self?.handleShortcut(name) }
    setup.refreshKeys()
    // Pinned KeyboardShortcuts 3.1 recorder notification. Never depend on a menu
    // or the lifetime of a SwiftUI field to restore the system registrations.
    NotificationCenter.default.addObserver(
      self, selector: #selector(recorderChanged(_:)),
      name: Notification.Name("KeyboardShortcuts_recorderActiveStatusDidChange"), object: nil)
  }

  @objc private func recorderChanged(_ notification: Notification) {
    let active = notification.userInfo?["isActive"] as? Bool == true
    setup.editShortcut(active && prefs?.isKeyWindow == true)
  }

  func windowWillClose(_ notification: Notification) {
    if let window = notification.object as? NSWindow, window === prefs { prefs = nil }
    setup.editShortcut(false)
  }

  func windowDidResignKey(_ notification: Notification) {
    setup.editShortcut(false)
  }

  @objc private func refreshShortcuts() {
    setup.retry()
  }
  func handleShortcut(_ name: KeyboardShortcuts.Name) {
    setup.received(name)
    guard !setup.unavailable.contains(name) else {
      preferences()
      return
    }
    if name != .toggleAnswer && prefs?.isVisible == true {
      NSApp.activate(ignoringOtherApps: true)
      (prefs?.contentView as? CaptureShield)?.refresh()
      prefs?.makeKeyAndOrderFront(nil)
      setup.tested = name
      return
    }
    switch name {
    case .askScreen: screen()
    case .askCall: voice()
    case .toggleAnswer: toggle()
    default: break
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    preferences()
    return false
  }
  func applicationWillTerminate(_ notification: Notification) {
    setup.shortcuts.stop()
    stopWork()
  }

  private func menu() {
    let visible: Bool
    switch settings.menuIcon ?? .always {
    case .always: visible = true
    case .outsideZoom: visible = zoomSession == nil && runningZoom == nil
    case .never: visible = false
    }
    guard visible else {
      if let item {
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
        if !panel.isVisible && (audio != nil || recording) { stopWork() }
      }
      return
    }
    if item == nil { item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength) }
    item?.button?.image = NSImage(
      systemSymbolName: recording ? "record.circle.fill" : "square.stack.3d.up.fill",
      accessibilityDescription: "LumaKey")
    item?.button?.contentTintColor = recording ? .systemRed : nil
    let menu = NSMenu()
    menu.delegate = self
    populate(menu)
    item?.menu = menu
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    setup.refreshKeys()
    menu.removeAllItems()
    populate(menu)
  }

  private func populate(_ menu: NSMenu) {
    func add(_ label: String, _ action: Selector, _ key: KeyboardShortcuts.Name? = nil) {
      let entry = menu.addItem(withTitle: label, action: action, keyEquivalent: "")
      entry.target = self
      if let key, let combo = setup.labels[key] {
        entry.title += setup.unavailable.contains(key) ? "    · недоступно" : "    " + combo
      }
    }
    if audio == nil && !recording {
      add(settings.display ? "Снять экран" : "Снять активное окно", #selector(screen), .askScreen)
    }
    add(
      recording ? "Остановить и отправить" : "Записать вопрос · " + settings.call, #selector(voice),
      .askCall)
    if !setup.unavailable.isEmpty && audio == nil && !recording {
      add("Проверить сочетания…", #selector(preferences))
    }
    if busy { add("Отменить", #selector(cancel)) }
    add(panel.isVisible ? "Скрыть ответ" : "Показать ответ", #selector(toggle), .toggleAnswer)
    menu.addItem(.separator())
    if zoomSession != nil || runningZoom != nil {
      add("Режим Zoom" + (zoomSession == nil ? "…" : ""), #selector(toggleZoom))
      menu.items.last?.state = zoomSession == nil ? .off : .on
      menu.addItem(.separator())
    }
    let last = setup.lastPress.map { "Получено " + $0 } ?? "Нажатий пока нет"
    menu.addItem(withTitle: last, action: nil, keyEquivalent: "")
    add("Переподключить клавиши", #selector(refreshShortcuts))
    menu.addItem(.separator())
    if audio == nil && !recording {
      add("Настройки…", #selector(preferences))
    } else {
      add("Показать запись", #selector(preferences))
    }
    menu.addItem(
      withTitle: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
  }
  #if SETUP_CHECK
    var testZoom: NSRunningApplication?
  #endif
  private var runningZoom: NSRunningApplication? {
    #if SETUP_CHECK
      return testZoom
    #else
      return NSRunningApplication.runningApplications(withBundleIdentifier: "us.zoom.xos")
        .first { !$0.isTerminated && $0.isFinishedLaunching }
    #endif
  }

  func observeZoom() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(self, selector: #selector(zoomLaunched(_:)),
      name: NSWorkspace.didLaunchApplicationNotification, object: nil)
    center.addObserver(self, selector: #selector(zoomExited(_:)),
      name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    if settings.automaticZoom == true, let app = runningZoom { setZoomSession(app) }
  }

  @objc private func zoomLaunched(_ event: Notification) {
    guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app == runningZoom, !app.isTerminated else { return }
    if settings.automaticZoom == true { setZoomSession(app) } else { menu() }
  }

  @objc private func toggleZoom() {
    if zoomSession != nil {
      setZoomSession(nil)
      return
    }
    guard let zoom = runningZoom else { return }
    confirmZoomSession(zoom) { alert in
      NSApp.activate(ignoringOtherApps: true)
      return alert.runModal()
    }
  }

  private var hasZoomContent: Bool {
    hasChat || !draft.isEmpty || problem != nil || busy || recording || audio != nil
  }

  func confirmZoomSession(
    _ zoom: NSRunningApplication, ask: (NSAlert) -> NSApplication.ModalResponse
  ) {
    let alert = NSAlert()
    let existing = hasZoomContent
    let canClear = existing && !busy && !recording && audio == nil
    let notice =
      existing
      ? "При открытии панели будут видны текущий диалог и черновик."
      : "Перед первым вопросом проверь пустую панель с другого устройства."
    alert.messageText = "Включить режим Zoom?"
    alert.informativeText = """
      В Zoom включи Use Mac System Picker for screen sharing. \(notice)

      До выхода из Zoom дополнительная защита окон будет отключена. При смене источника или в другой программе ответ и настройки могут попасть в запись.
      """
    alert.addButton(withTitle: existing ? "Включить с текущим чатом" : "Включить")
    alert.addButton(withTitle: "Отмена")
    if canClear {
      alert.addButton(withTitle: "Очистить чат и включить").hasDestructiveAction = true
    }
    let before = generation
    let previousDraft = draft
    let response = ask(alert)
    guard !zoom.isTerminated, existing == hasZoomContent,
      before == generation, previousDraft == draft else { return }
    switch response {
    case .alertFirstButtonReturn: break
    case .alertThirdButtonReturn where canClear && !busy && !recording && audio == nil:
      clearChat()
    default: return
    }
    setZoomSession(zoom)
  }

  func setZoomSession(_ app: NSRunningApplication?) {
    // A protection change orders both windows out. Never leave a live capture
    // without an on-screen control, including during asynchronous startup.
    if audio != nil || recording { stopWork() }
    panel.orderOut(nil)
    confirmingVoice = false
    zoomSession = app
    for window in [panel, prefs] {
      (window?.contentView as? CaptureShield)?.setZoomCompatibility(app != nil)
    }
    menu()
  }

  @objc private func zoomExited(_ event: Notification) {
    guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app == zoomSession || app.bundleIdentifier == "us.zoom.xos" else { return }
    if app == zoomSession { setZoomSession(nil) } else { menu() }
  }

  func commit(_ newValue: Settings, key: String, requestAccess: Bool) throws {
    try newValue.save(key: key)
    if !key.isEmpty { clearChat() }
    apply(newValue)
    if requestAccess {
      let openingSystemSettings = setup.requested
      setup.requestAccess()
      if !openingSystemSettings && !setup.screenAllowed { preferences() }
    }
  }

  func apply(_ newValue: Settings) {
    let changedZoom = settings.automaticZoom != newValue.automaticZoom
    var prior = settings
    prior.automaticZoom = newValue.automaticZoom
    prior.menuIcon = newValue.menuIcon
    prior.instantVoice = newValue.instantVoice
    if settings.instantVoice != newValue.instantVoice { voiceApproved = false }
    if prior != newValue {
      clearChat()
      voiceApproved = false
    }
    settings = newValue
    configured = true
    prefs?.makeFirstResponder(nil)
    prefs?.close()
    prefs = nil
    if changedZoom { setZoomSession(newValue.automaticZoom == true ? runningZoom : nil) }
    setup.retry()
    if !panel.isVisible { NSApp.deactivate() }
  }

  @objc func preferences() {
    confirmingVoice = false
    // Keep the recording controls available until the user stops or cancels.
    guard audio == nil && !recording else {
      panel.present()
      return
    }
    setup.refreshAccess()
    setup.retry()
    setup.tested = nil
    if !busy { panel.orderOut(nil) }
    if prefs == nil {
      let window = SettingsWindow(
        contentRect: NSRect(x: 0, y: 0, width: 518, height: 500),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.delegate = self
      window.title = "Настройки LumaKey"
      window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
      window.setProtectedContent(
        NSHostingView(
          rootView: Preferences(
            draft: settings, setup: setup, close: { [weak window] in window?.close() }
          ) {
            [weak self] newValue, key, requestAccess in
            try self?.commit(newValue, key: key, requestAccess: requestAccess)
          }))
      (window.contentView as? CaptureShield)?.setZoomCompatibility(zoomSession != nil)
      window.center()
      prefs = window
    }
    NSApp.activate(ignoringOtherApps: true)
    (prefs?.contentView as? CaptureShield)?.refresh()
    prefs?.makeKeyAndOrderFront(nil)
  }
  @objc func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
      confirmingVoice = false
      if item == nil && (audio != nil || recording) { stopWork() }
    } else {
      panel.present()
    }
  }
  func clearChat() {
    confirmingVoice = false
    stopWork()
    history = []
    hasAttachment = false
    lostAttachment = false
    text = ""
    draft = ""
    pendingText = ""
    problem = nil
    renderer.reset()
  }

  @objc func cancel() {
    if confirmingVoice {
      if !panelWasVisible { panel.orderOut(nil) }
      confirmingVoice = false
      return
    }
    if let index = regenerating {
      job?.cancel()
      endRegeneration(at: index)
      return
    }
    if busy {
      stopWork()
      interruptedTurn()
      pendingText = ""
      problem = nil
      if !history.isEmpty { return }
    }
    panel.orderOut(nil)
  }

  private func stopWork() {
    regenerating = nil
    generation = UUID()
    job?.cancel()
    job = nil
    timer?.cancel()
    timer = nil
    audio?.cancel()
    audio = nil
    codex?.cancel()
    codex = nil
    window = nil
    busy = false
    recording = false
    status = "Готово"
    menu()
  }

  private func begin(_ message: String) -> UUID {
    clearChat()
    status = message
    busy = true
    menu()
    if !settings.api { codex = CodexSession(prompt: settings.prompt, model: settings.model) }
    return generation
  }
  private func finish(_ id: UUID, error: Error? = nil) {
    guard generation == id else { return }
    generation = UUID()
    window = nil
    audio?.cancel()
    audio = nil
    if error != nil {
      codex?.cancel()
      codex = nil
      interruptedTurn()
    }
    pendingText = ""
    timer?.cancel()
    timer = nil
    job = nil
    busy = false
    recording = false
    status = error == nil ? "Готово" : "Не удалось получить ответ"
    problem = error?.localizedDescription
    if error == nil { renderer.render(text, final: true) }
    menu()
  }
  func checkCancellation() -> Bool {
    busy = true
    cancel()
    toggle()
    let ok = panel.isVisible && text.isEmpty && problem == nil && !busy
    toggle()
    return ok && !panel.isVisible
  }
  @objc func screen() {
    guard configured, prefs?.isVisible != true else {
      preferences()
      return
    }
    guard audio == nil else {
      panel.present()
      return
    }
    setup.refreshAccess()
    guard setup.screenAllowed else {
      preferences()
      return
    }
    let id = begin("Снимаю…")
    let display = settings.display
    panel.present()
    job = Task {
      do {
        try Task.checkCancellation()
        let data = try await capture(display)
        try await send(.png(data), id)
      } catch { finish(id, error: error) }
    }
  }
  func approveVoice() {
    guard confirmingVoice else { return }
    confirmingVoice = false
    voiceApproved = true
    voice()
  }

  @objc func voice() {
    guard configured, prefs?.isVisible != true else {
      preferences()
      return
    }
    if recording, let current = audio, let window {
      let id = generation
      guard window.canSend() else {
        finish(id, error: expired)
        return
      }
      recording = false
      timer?.cancel()
      timer = nil
      status = "Завершаю запись…"
      menu()
      job = Task {
        do {
          let data = try await current.stop()
          try Task.checkCancellation()
          guard window.canSend() else { throw expired }
          audio = nil
          try await send(.wav(data, window: window), id)
        } catch { finish(id, error: error) }
      }
      return
    }
    // Keep the recording window until the answer finishes. A third key press
    // must not interrupt the upload or begin a second capture.
    guard window == nil else { return }
    if audio != nil {
      job?.cancel()
      finish(generation, error: AssistantError("Запись ещё не началась. Дождись красного таймера."))
      return
    }
    setup.refreshAccess()
    guard setup.screenAllowed else {
      preferences()
      return
    }
    guard settings.instantVoice == true || voiceApproved else {
      if !confirmingVoice { panelWasVisible = panel.isVisible }
      confirmingVoice = true
      panel.present()
      return
    }
    let id = begin("Подключаюсь к \(settings.call)…")
    let current = makeRecorder { [weak self] in
      guard let self, self.generation == id, self.audio != nil else { return }
      self.job?.cancel()
      self.finish(id, error: AssistantError("Аудиопоток прерван. Проверь приложение звонка."))
    }
    audio = current
    panel.present()
    job = Task {
      do {
        try Task.checkCancellation()
        try await current.start(bundleID: settings.source)
        try Task.checkCancellation()
        let duration = RecordingWindow()
        window = duration
        recording = true
        status = "Запись · 0:00"
        menu()
        timer = Task {
          while duration.canSend() {
            let seconds = duration.elapsed()
            status = String(format: "Запись · 0:%02d", seconds)
            do {
              try await Task.sleep(
                until: duration.start.advanced(by: .seconds(seconds + 1)), clock: .continuous)
            } catch { return }
          }
          finish(id, error: expired)
        }
      } catch { finish(id, error: error) }
    }
  }
  func submit() {
    guard canSubmit else { return }
    guard configured, prefs?.isVisible != true else {
      preferences()
      return
    }
    let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    draft = ""
    pendingText = question
    problem = nil
    busy = true
    status = "Думаю…"
    text = ""
    renderer.begin(history, user: question)
    menu()
    let id = generation
    var input = Question.text(question)
    var instruction: String?
    if !settings.api && codex == nil {
      codex = CodexSession(prompt: settings.prompt, model: settings.model)
      (input, instruction) = codexInput(input, after: history)
    }
    job = Task {
      do { try await send(input, id, imageInstruction: instruction) } catch {
        finish(id, error: error)
      }
    }
  }

  // A selected branch starts a fresh ephemeral thread. Only its visible prefix
  // belongs in the request. No capture, microphone or prior audio is replayed.
  private func codexInput(_ question: Question, after prefix: [Exchange]) -> (
    Question, String?
  ) {
    guard !prefix.isEmpty, case .text(let query) = question else { return (question, nil) }
    let transcript = prefix.map { "User: " + $0.userText + "\nAssistant: " + $0.answer }.joined(
      separator: "\n")
    let input = "Conversation so far:\n" + transcript + "\nNew question:\n" + query
    if !lostAttachment, case .png(let data) = prefix[0].question {
      return (.png(data), input)
    }
    return (.text(input), nil)
  }

  @discardableResult func act(_ action: String, at index: Int) -> Bool {
    guard history.indices.contains(index) else { return false }
    if action == "copy" {
      clipboard.clearContents()
      return clipboard.setString(history[index].answer, forType: .string)
    }
    guard !busy else { return false }
    switch action {
    case "previous", "next":
      guard Exchange.select(in: &history, at: index, offset: action == "next" ? 1 : -1) else {
        return false
      }
      codex?.cancel()
      codex = nil
      problem = nil
      text = history.last?.answer ?? ""
      if !settings.api && hasAttachment && history.first?.userText == "" {
        if case .text = history[0].question { lostAttachment = true }
      }
      renderer.restore(history, anchor: index)
    case "retry":
      guard configured, prefs?.isVisible != true else {
        preferences()
        return false
      }
      regenerate(at: index)
    default: return false
    }
    return true
  }

  private func regenerate(at index: Int) {
    let prefix = Array(history.prefix(index))
    let source = history[index]
    var question = source.question
    // Inline-audio providers may return no transcript. Never replay raw voice.
    let voiceOnly =
      index == 0 && hasAttachment
      && (source.userText.isEmpty || source.userText == "[Голосовой вопрос]")
    if voiceOnly, case .text = question {
      question = .text(
        "Give a fresh answer to the original spoken question using this previous answer as context. If the question is unclear, ask for clarification.\n"
          + source.originalAnswer)
    }
    let id = generation
    regenerating = index
    busy = true
    problem = nil
    menu()
    job = Task {
      var result = ""
      let collect: @MainActor @Sendable (String) -> Void = { result += $0 }
      do {
        try Task.checkCancellation()
        var replacement: CodexSession?
        if settings.api {
          let api = try apiProvider(settings)
          try await api.answer(question, prompt: settings.prompt, history: prefix, onText: collect)
        } else {
          let session = CodexSession(prompt: settings.prompt, model: settings.model)
          replacement = session
          let (input, caption) = codexInput(question, after: prefix)
          try await session.answer(input, imageInstruction: caption, onText: collect)
        }
        try Task.checkCancellation()
        guard generation == id else { return }
        guard !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          Exchange.select(in: &history, at: index, newAnswer: result)
        else {
          throw AssistantError("Не удалось получить новый ответ.")
        }
        codex?.cancel()
        codex = replacement
        if !settings.api && hasAttachment {
          if case .png = history[0].question {
            if index == 0 { lostAttachment = false }
          } else {
            lostAttachment = true
          }
        }
        endRegeneration(at: index)
      } catch {
        guard generation == id else { return }
        problem = error.localizedDescription
        endRegeneration(at: index)
      }
    }
  }

  private func endRegeneration(at index: Int) {
    generation = UUID()
    regenerating = nil
    job = nil
    busy = false
    text = history.last?.answer ?? ""
    renderer.restore(history, anchor: index)
    menu()
  }

  private func send(_ question: Question, _ id: UUID, imageInstruction: String? = nil) async throws
  {
    try Task.checkCancellation()
    guard generation == id else { return }
    status = "Думаю…"
    let receive: @MainActor @Sendable (String) -> Void = { [weak self] delta in
      guard let self, id == self.generation else { return }
      self.status = "Отвечаю…"
      self.text += delta
      self.renderer.render(self.text)
    }
    let context: Question
    if let codex {
      try await codex.answer(question, imageInstruction: imageInstruction, onText: receive)
      if !pendingText.isEmpty {
        context = .text(pendingText)
      } else if case .png = question {
        context = question
      } else {
        context = .text("")
      }
    } else if settings.api {
      let api = try apiProvider(settings)
      context = try await api.answer(
        question, prompt: settings.prompt, history: history, onText: receive)
    } else {
      throw AssistantError("Выбери модель в настройках.")
    }
    try Task.checkCancellation()
    guard id == generation else { return }
    if history.isEmpty { hasAttachment = pendingText.isEmpty }
    history.append(Exchange(question: context, answer: text))
    finish(id)
  }
}
let application = NSApplication.shared
#if SETUP_CHECK
  if CommandLine.arguments.contains("--probe-shortcuts") { probeShortcuts() }
#endif
let delegate = Assistant()
application.delegate = delegate
application.run()
