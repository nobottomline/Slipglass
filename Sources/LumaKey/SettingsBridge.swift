import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import LumaCore
import UniformTypeIdentifiers
import WebKit

// MARK: - Settings Wire Types (mirrors web/src/bridge/types.ts)

struct ShortcutSlotPayload: Encodable {
  let name: String
  let label: String
  let unavailable: Bool
  let tested: Bool
  let recording: Bool
  @JSONNullable var alternateLabel: String? = nil
  @JSONNullable var validationError: String? = nil
}

struct SettingsDraftPayload: Encodable {
  let api: Bool
  let base: String
  let codexModel: String
  let codexEffort: String
  let webSearch: Bool
  let apiModel: String
  let source: String
  let display: Bool
  let instructions: String
  let instantVoice: Bool
  let sharingMode: String
  let menuIcon: String
  @JSONNullable var researchFolderName: String? = nil
}

struct SettingsStatePayload: Encodable {
  let version: Int
  let activeTab: String
  let draft: SettingsDraftPayload
  let hasUnsavedChanges: Bool
  let hasStoredApiKey: Bool
  let codexInstalled: Bool
  let providerDisplay: String
  let screenAllowed: Bool
  let screenRequested: Bool
  let availableEfforts: [String]
  let effortsLoading: Bool
  @JSONNullable var catalogError: String? = nil
  let shortcuts: [ShortcutSlotPayload]
  let hasUnavailableShortcuts: Bool
  @JSONNullable var statusMessage: String? = nil
  let statusIsError: Bool
}

struct SettingsDraftPatch: Decodable {
  let api: Bool?
  let base: String?
  let codexModel: String?
  let codexEffort: String?
  let webSearch: Bool?
  let apiModel: String?
  let source: String?
  let display: Bool?
  let instructions: String?
  let instantVoice: Bool?
  let sharingMode: String?
  let menuIcon: String?
}

struct SettingsCommandEnvelope: Decodable {
  let type: String
  let tab: String?
  let patch: SettingsDraftPatch?
  let name: String?
  let apiKeyInput: String?
  let requestAccess: Bool?
}

// MARK: - SettingsController

@MainActor final class SettingsController: NSObject, NSWindowDelegate, WKNavigationDelegate,
  WKScriptMessageHandlerWithReply
{
  let window: SettingsWindow
  let web: LumaWebView
  private let setup: SetupStatus
  private var draft: Settings
  private let baseline: Settings
  private var activeTab = "overview"
  private var version = 0
  private var ready = false
  private var availableEfforts: [ReasoningEffort] = []
  private var effortsLoading = false
  private var catalogError: String?
  private var catalogTask: Task<Void, Never>?
  private var loadedModelForCatalog = ""
  private var statusMessage: String?
  private var statusIsError = false
  private var recordingShortcut: KeyboardShortcuts.Name?
  private var shortcutValidationError: String?
  private var keyMonitor: Any?
  private var folderPanel: NSOpenPanel?
  private var isShutDown = false

  var onSave: ((Settings, String, Bool) throws -> Void)?
  var onClose: (() -> Void)?

  static var fileURL: URL? {
    Bundle.main.url(forResource: "settings", withExtension: "html")
  }

  init(settings: Settings, setup: SetupStatus, zoomCompatible: Bool, initialTab: String = "overview")
  {
    self.draft = settings
    self.baseline = settings
    self.setup = setup
    self.activeTab = initialTab

    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    web = LumaWebView(frame: .zero, configuration: config)
    window = SettingsWindow(
      contentRect: NSRect(x: 0, y: 0, width: 580, height: 540),
      styleMask: [.borderless], backing: .buffered, defer: false)
    super.init()

    config.userContentController.addScriptMessageHandler(
      self, contentWorld: .page, name: "lumaSettings")
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")

    window.isReleasedWhenClosed = false
    window.delegate = self
    window.title = "LumaKey Settings"
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.isRecordingShortcut = { [weak self] in self?.recordingShortcut != nil }
    window.cancelShortcutRecord = { [weak self] in self?.stopShortcutRecording() }
    window.setProtectedContent(web)
    (window.contentView as? CaptureShield)?.setZoomCompatibility(zoomCompatible)
    window.center()

    NotificationCenter.default.addObserver(
      self, selector: #selector(appDidBecomeActive),
      name: NSApplication.didBecomeActiveNotification, object: nil)

    if let file = Self.fileURL {
      web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
    }
    loadCatalogIfNeeded()
  }

  func present() {
    setup.refreshAccess()
    setup.retry()
    NSApp.activate(ignoringOtherApps: true)
    (window.contentView as? CaptureShield)?.refresh()
    window.makeKeyAndOrderFront(nil)
    publish()
  }

  func setZoomCompatibility(_ enabled: Bool) {
    (window.contentView as? CaptureShield)?.setZoomCompatibility(enabled)
  }

  func notifyShortcutTested() {
    activeTab = "shortcuts"
    publish()
  }

  func refresh() {
    publish()
  }

  func shutdown() {
    guard !isShutDown else { return }
    isShutDown = true
    stopShortcutRecording()
    catalogTask?.cancel()
    catalogTask = nil
    folderPanel?.cancel(nil)
    folderPanel = nil
    NotificationCenter.default.removeObserver(self)
    web.stopLoading()
    web.configuration.userContentController.removeScriptMessageHandler(
      forName: "lumaSettings", contentWorld: .page)
  }

  @objc private func appDidBecomeActive() {
    setup.refreshAccess()
    setup.refreshKeys()
    publish()
  }

  // MARK: - NSWindowDelegate

  func windowWillClose(_ notification: Notification) {
    stopShortcutRecording()
    catalogTask?.cancel()
    onClose?()
  }

  func windowDidResignKey(_ notification: Notification) {
    stopShortcutRecording()
  }

  // MARK: - Native NSEvent Shortcut Recorder

  private func beginShortcutRecording(_ name: KeyboardShortcuts.Name) {
    stopShortcutRecording()
    recordingShortcut = name
    shortcutValidationError = nil
    setup.editShortcut(true)
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, let target = self.recordingShortcut else { return event }
      let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
      if event.keyCode == UInt16(kVK_Escape) && flags.isEmpty {
        self.stopShortcutRecording()
        return nil
      }
      if (event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete))
        && flags.isEmpty
      {
        KeyboardShortcuts.setShortcut(nil, for: target)
        self.stopShortcutRecording()
        return nil
      }
      let isFunctionKey =
        event.keyCode == UInt16(kVK_F1) || event.keyCode == UInt16(kVK_F2)
        || event.keyCode == UInt16(kVK_F3) || event.keyCode == UInt16(kVK_F4)
        || event.keyCode == UInt16(kVK_F5) || event.keyCode == UInt16(kVK_F6)
        || event.keyCode == UInt16(kVK_F7) || event.keyCode == UInt16(kVK_F8)
        || event.keyCode == UInt16(kVK_F9) || event.keyCode == UInt16(kVK_F10)
        || event.keyCode == UInt16(kVK_F11) || event.keyCode == UInt16(kVK_F12)
      guard !flags.intersection([.command, .option, .control]).isEmpty || isFunctionKey,
        let shortcut = KeyboardShortcuts.Shortcut(event: event)
      else {
        self.shortcutValidationError = "Include Command, Option, or Control."
        self.publish()
        return nil
      }
      if shortcut.isTakenBySystem {
        self.shortcutValidationError = "This shortcut is reserved by macOS."
        self.publish()
        return nil
      }
      if self.setup.duplicate(shortcut, for: target) {
        self.shortcutValidationError = "LumaKey already uses this shortcut."
        self.publish()
        return nil
      }
      KeyboardShortcuts.setShortcut(shortcut, for: target)
      self.stopShortcutRecording()
      return nil
    }
    publish()
  }

  private func stopShortcutRecording() {
    if let monitor = keyMonitor {
      NSEvent.removeMonitor(monitor)
      keyMonitor = nil
    }
    let wasRecording = recordingShortcut != nil
    recordingShortcut = nil
    shortcutValidationError = nil
    if wasRecording {
      setup.editShortcut(false)
      publish()
    }
  }

  // MARK: - Codex Effort Catalog

  private func loadCatalogIfNeeded() {
    guard !draft.api else { return }
    let model = draft.codexModel
    guard model != loadedModelForCatalog || (availableEfforts.isEmpty && catalogError == nil) else {
      return
    }
    loadedModelForCatalog = model
    catalogTask?.cancel()
    availableEfforts = []
    catalogError = nil
    effortsLoading = true
    publish()
    catalogTask = Task { [weak self] in
      do {
        try await Task.sleep(for: .milliseconds(250))
        let choices = try await CodexSession.supportedEfforts(for: model)
        guard let self, !Task.isCancelled, self.draft.codexModel == model else { return }
        guard let first = choices.first else {
          throw AssistantError("No supported reasoning levels for this model.")
        }
        self.availableEfforts = choices
        self.effortsLoading = false
        if !choices.contains(self.draft.effort) { self.draft.codexEffort = first }
        self.publish()
      } catch {
        guard let self, !Task.isCancelled, self.draft.codexModel == model else { return }
        self.effortsLoading = false
        self.catalogError = "Check the model name and Codex CLI sign-in."
        self.publish()
      }
    }
  }

  // MARK: - Course Folder Picker

  private func chooseCourseFolder() {
    guard folderPanel == nil else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Use Folder"
    panel.message =
      "Choose a default course folder. Research indexes PDF, Markdown and text files on this Mac."
    panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
    folderPanel = panel
    NSApp.activate(ignoringOtherApps: true)
    panel.begin { [weak self, weak panel] response in
      guard let self, let panel, self.folderPanel === panel else { return }
      self.folderPanel = nil
      guard response == .OK, let url = panel.url else { return }
      do {
        self.draft.researchFolder = try Settings.CourseFolder(url)
        self.statusMessage = nil
        self.statusIsError = false
      } catch {
        self.statusMessage = error.localizedDescription
        self.statusIsError = true
      }
      self.publish()
    }
  }

  // MARK: - State Serialization

  private func makeStatePayload() -> SettingsStatePayload {
    version += 1
    let slots = SetupStatus.names.map { name -> ShortcutSlotPayload in
      let busy = setup.unavailable.contains(name)
      var alternate: String? = nil
      if let k = name.initialShortcut?.key, busy || name.shortcut == name.initialShortcut {
        let candidate = KeyboardShortcuts.Shortcut(k, modifiers: [.control, .option])
        if candidate != name.shortcut && !setup.duplicate(candidate, for: name) {
          alternate = candidate.description
        }
      }
      return ShortcutSlotPayload(
        name: name.wireID,
        label: setup.labels[name] ?? "",
        unavailable: busy,
        tested: setup.tested == name,
        recording: recordingShortcut == name,
        alternateLabel: alternate,
        validationError: recordingShortcut == name ? shortcutValidationError : nil
      )
    }

    let draftPayload = SettingsDraftPayload(
      api: draft.api,
      base: draft.base,
      codexModel: draft.codexModel,
      codexEffort: draft.effort.rawValue,
      webSearch: draft.searchEnabled,
      apiModel: draft.apiModel,
      source: draft.source,
      display: draft.display,
      instructions: draft.instructions,
      instantVoice: draft.instantVoice == true,
      sharingMode: draft.sharingMode.rawValue,
      menuIcon: (draft.menuIcon ?? .always).rawValue,
      researchFolderName: draft.researchFolder?.name
    )

    return SettingsStatePayload(
      version: version,
      activeTab: activeTab,
      draft: draftPayload,
      hasUnsavedChanges: draft != baseline,
      hasStoredApiKey: draft.api && Credentials.exists(draft.base),
      codexInstalled: CodexSession.installed != nil,
      providerDisplay: draft.provider,
      screenAllowed: setup.screenAllowed,
      screenRequested: setup.requested,
      availableEfforts: availableEfforts.map(\.rawValue),
      effortsLoading: effortsLoading,
      catalogError: catalogError,
      shortcuts: slots,
      hasUnavailableShortcuts: !setup.unavailable.isEmpty,
      statusMessage: statusMessage,
      statusIsError: statusIsError
    )
  }

  private func publish() {
    guard ready else { return }
    let state = makeStatePayload()
    guard let bytes = try? JSONEncoder().encode(state),
      let object = try? JSONSerialization.jsonObject(with: bytes)
    else { return }
    web.callAsyncJavaScript(
      "window.lumaSettings?.setState(state)",
      arguments: ["state": object], in: nil, in: .page, completionHandler: nil)
  }

  // MARK: - Command Dispatch

  private func handle(_ command: SettingsCommandEnvelope) -> Any {
    switch command.type {
    case "windowDrag":
      web.performWindowDrag()
      return true
    case "close":
      window.close()
      return true
    case "setTab":
      if let tab = command.tab, ["overview", "answers", "research", "shortcuts", "sharing"].contains(tab) {
        if activeTab == "shortcuts" && tab != "shortcuts" { setup.tested = nil }
        stopShortcutRecording()
        activeTab = tab
        if tab == "answers" { loadCatalogIfNeeded() }
        publish()
      }
      return true
    case "updateDraft":
      if let patch = command.patch { applyPatch(patch) }
      return true
    case "setPresetOpenRouter":
      if draft.base != "https://openrouter.ai/api/v1" {
        draft.base = "https://openrouter.ai/api/v1"
        draft.apiModel = ""
      }
      statusMessage = nil
      statusIsError = false
      publish()
      return true
    case "deleteApiKey":
      do {
        try Credentials.delete(draft.base)
        statusMessage = "Key deleted."
        statusIsError = false
      } catch {
        statusMessage = error.localizedDescription
        statusIsError = true
      }
      publish()
      return true
    case "chooseCourseFolder":
      chooseCourseFolder()
      return true
    case "removeCourseFolder":
      draft.researchFolder = nil
      statusMessage = nil
      statusIsError = false
      publish()
      return true
    case "beginShortcutRecord":
      if let wireID = command.name, let name = KeyboardShortcuts.Name.fromWireID(wireID) {
        beginShortcutRecording(name)
      }
      return true
    case "cancelShortcutRecord":
      stopShortcutRecording()
      return true
    case "clearShortcut":
      if let wireID = command.name, let name = KeyboardShortcuts.Name.fromWireID(wireID) {
        stopShortcutRecording()
        KeyboardShortcuts.setShortcut(nil, for: name)
        setup.retry()
        publish()
      }
      return true
    case "replaceShortcut":
      if let wireID = command.name, let name = KeyboardShortcuts.Name.fromWireID(wireID) {
        stopShortcutRecording()
        setup.replace(name)
        publish()
      }
      return true
    case "retryShortcuts":
      stopShortcutRecording()
      setup.retry()
      publish()
      return true
    case "requestScreenAccess":
      setup.requestAccess()
      publish()
      return true
    case "save":
      stopShortcutRecording()
      let key = command.apiKeyInput ?? ""
      let requestAccess = command.requestAccess ?? false
      do {
        try onSave?(draft, key, requestAccess)
        return true
      } catch {
        activeTab = "answers"
        statusMessage = error.localizedDescription
        statusIsError = true
        publish()
        return false
      }
    case "quitApp":
      NSApp.terminate(nil)
      return true
    default:
      return false
    }
  }

  private func applyPatch(_ patch: SettingsDraftPatch) {
    let previousCodexModel = draft.codexModel
    let wasAPI = draft.api
    if let api = patch.api { draft.api = api }
    if let base = patch.base { draft.base = base }
    if let codexModel = patch.codexModel { draft.codexModel = codexModel }
    if let effortRaw = patch.codexEffort, let effort = ReasoningEffort(rawValue: effortRaw) {
      draft.codexEffort = effort
    }
    if let webSearch = patch.webSearch { draft.webSearch = webSearch }
    if let apiModel = patch.apiModel { draft.apiModel = apiModel }
    if let source = patch.source { draft.source = source }
    if let display = patch.display { draft.display = display }
    if let instructions = patch.instructions { draft.instructions = instructions }
    if let instantVoice = patch.instantVoice { draft.instantVoice = instantVoice }
    if let sharingRaw = patch.sharingMode, let mode = Settings.SharingMode(rawValue: sharingRaw) {
      draft.sharingMode = mode
    }
    if let iconRaw = patch.menuIcon, let icon = Settings.IconVisibility(rawValue: iconRaw) {
      draft.menuIcon = icon
    }
    statusMessage = nil
    statusIsError = false
    if !draft.api && (wasAPI || draft.codexModel != previousCodexModel) {
      loadCatalogIfNeeded()
    }
    publish()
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
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    ready = true
    publish()
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready = false
    stopShortcutRecording()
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
      let command = try? JSONDecoder().decode(SettingsCommandEnvelope.self, from: data)
    else {
      replyHandler(false, nil)
      return
    }
    replyHandler(handle(command), nil)
  }
}
