import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import SlipglassCore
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

struct AudioSourceOptionPayload: Encodable {
  let id: String
  let label: String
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
  let extraCaptureProtection: Bool
  let menuIcon: String
  let floatingBar: String
  let liveLanguage: String
  let researchFolders: [CourseFolderPayload]
}

struct SettingsStatePayload: Encodable {
  let version: Int
  let appliedSeq: Int
  let mode: String
  let onboardingStep: String
  let appVersion: String
  let appBuild: String
  let activeTab: String
  let draft: SettingsDraftPayload
  let audioSources: [AudioSourceOptionPayload]
  let hasUnsavedChanges: Bool
  let hasStoredApiKey: Bool
  let codexInstalled: Bool
  let providerDisplay: String
  let screenAllowed: Bool
  let screenRequested: Bool
  let screenCaptureStatus: String
  let micStatus: String
  let updatesConfigured: Bool
  let canCheckForUpdates: Bool
  let automaticUpdateChecks: Bool
  @JSONNullable var availableUpdateVersion: String? = nil
  let liveModelsReady: Bool
  let liveModelsBytes: Int64
  let availableEfforts: [String]
  let effortsLoading: Bool
  @JSONNullable var catalogError: String? = nil
  let shortcuts: [ShortcutSlotPayload]
  let hasUnavailableShortcuts: Bool
  let researchIndexStatus: String
  let researchIndexSummary: String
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
  let extraCaptureProtection: Bool?
  let menuIcon: String?
  let floatingBar: String?
  let liveLanguage: String?
}

struct SettingsCommandEnvelope: Decodable {
  let type: String
  let seq: Int?
  let tab: String?
  let step: String?
  let patch: SettingsDraftPatch?
  let name: String?
  let id: String?
  let apiKeyInput: String?
  let requestAccess: Bool?
  let regions: [DragRectPayload]?
  let excluded: [DragRectPayload]?
  let overlayOpen: Bool?
}

// MARK: - SettingsController

@MainActor final class SettingsController: NSObject, NSWindowDelegate, WKNavigationDelegate,
  WKScriptMessageHandlerWithReply
{
  let window: SettingsWindow
  let web: SlipglassWebView
  private let setup: SetupStatus
  private let updater: AppUpdater
  private let modelStore: TinyASRModelStore
  private let indexManager: CourseIndexManager
  private var draft: Settings
  private var storedApiKeyBase = ""
  private var cachedHasStoredApiKey = false
  private let baseline: Settings
  private var mode = "settings"
  private var onboardingStep = "permissions"
  private var activeTab = "overview"
  private var version = 0
  private var appliedSeq = 0
  private var ready = false
  private var pendingBringToFront = false
  private var availableEfforts: [ReasoningEffort] = []
  private var effortsLoading = false
  private var catalogError: String?
  private var catalogTask: Task<Void, Never>?
  private var permissionPollTask: Task<Void, Never>?
  private var bringToFrontTask: Task<Void, Never>?
  private var autoAdvanceTask: Task<Void, Never>?
  private var screenProbeTask: Task<Void, Never>?
  private var probeScreenCaptureOnAppear: Bool
  private var lastScreenAllowed: Bool
  private var lastCaptureStatus: SetupStatus.ScreenCaptureStatus
  private var lastMicStatus: SetupStatus.MicAccess
  private var loadedModelForCatalog = ""
  private var statusMessage: String?
  private var statusIsError = false
  private var recordingShortcut: KeyboardShortcuts.Name?
  private var stoppingShortcutRecording = false
  private var shortcutValidationError: String?
  private var keyMonitor: Any?
  private var folderPanel: NSOpenPanel?
  private var isShutDown = false
  private var saved = false

  var onboardingAutoAdvanceDelayMs = 450
  var screenCaptureProbeDelayMs = 200
  private(set) var bringToFrontCount = 0

  var isOnboarding: Bool { mode == "onboarding" }
  var hasUnsavedChanges: Bool { draft != baseline }

  var onSave: ((Settings, String, Bool, String) throws -> Void)?
  var onCompleteOnboarding: ((Settings, String) throws -> Void)?
  var onMarkPermissionRelaunch: ((String) -> Void)?
  var onRelaunch: (() -> Void)?
  var onClearLiveModels: (() throws -> Void)?
  var onClose: (() -> Void)?

  static var fileURL: URL? {
    Bundle.main.url(forResource: "settings", withExtension: "html")
  }

  init(
    settings: Settings, setup: SetupStatus, updater: AppUpdater = AppUpdater(),
    modelStore: TinyASRModelStore = TinyASRModelStore(),
    extraCaptureProtection: Bool = false, initialTab: String = "overview",
    mode: String = "settings", onboardingStep: String = "permissions",
    probeScreenCaptureOnAppear: Bool = false, indexManager: CourseIndexManager = CourseIndexManager()
  ) {
    self.draft = settings
    self.baseline = settings
    self.setup = setup
    self.updater = updater
    self.modelStore = modelStore
    self.indexManager = indexManager
    self.mode = mode
    self.onboardingStep = onboardingStep
    self.activeTab = initialTab
    self.probeScreenCaptureOnAppear = probeScreenCaptureOnAppear
    self.lastScreenAllowed = setup.screenAllowed
    self.lastCaptureStatus = setup.screenCaptureStatus
    self.lastMicStatus = setup.micStatus

    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    web = SlipglassWebView(frame: .zero, configuration: config)
    window = SettingsWindow(
      contentRect: NSRect(x: 0, y: 0, width: 580, height: 540),
      styleMask: [.borderless], backing: .buffered, defer: false)
    super.init()
    refreshStoredApiKey(force: true)

    config.userContentController.addScriptMessageHandler(
      self, contentWorld: .page, name: "slipglassSettings")
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")

    window.isReleasedWhenClosed = false
    window.delegate = self
    window.trackedWebView = web
    window.title = mode == "onboarding" ? "Set up Slipglass" : "Slipglass Settings"
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.isRecordingShortcut = { [weak self] in self?.recordingShortcut != nil }
    window.cancelShortcutRecord = { [weak self] in self?.stopShortcutRecording() }
    window.setProtectedContent(web, extraCaptureProtection: extraCaptureProtection)
    window.center()

    NotificationCenter.default.addObserver(
      self, selector: #selector(appDidBecomeActive),
      name: NSApplication.didBecomeActiveNotification, object: nil)

    if let file = Self.fileURL {
      web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
    }
    loadCatalogIfNeeded()
    if !draft.researchFolders.isEmpty {
      indexManager.warmDraftFolders(draft.researchFolders)
    }
  }

  func present(forceActivate: Bool = false) {
    setup.retry()
    NSApp.activate(ignoringOtherApps: true)
    (window.contentView as? CaptureShield)?.refresh()
    if forceActivate {
      window.orderFrontRegardless()
      if ready {
        bringToFront(reassert: true)
      } else {
        pendingBringToFront = true
      }
    }
    window.makeKeyAndOrderFront(nil)
    syncPermissions(keepFrontOnAdvance: forceActivate)
    startPermissionPollIfNeeded()
    publish()
  }

  @discardableResult
  private func syncPermissions(keepFrontOnAdvance: Bool) -> Bool {
    let prevScreen = lastScreenAllowed
    let prevCapture = lastCaptureStatus
    let prevMic = lastMicStatus
    let wasComplete = prevScreen && prevCapture == .verified && prevMic == .allowed
    setup.refreshAccess()
    let nowScreen = setup.screenAllowed
    let nowCapture = setup.screenCaptureStatus
    let nowMic = setup.micStatus
    lastScreenAllowed = nowScreen
    lastCaptureStatus = nowCapture
    lastMicStatus = nowMic
    let changed = nowScreen != prevScreen || nowCapture != prevCapture || nowMic != prevMic
    let nowComplete = nowScreen && nowCapture == .verified && nowMic == .allowed
    if !wasComplete && nowComplete {
      scheduleOnboardingAutoAdvance(keepFront: keepFrontOnAdvance)
    }
    return changed
  }

  private func cancelScreenProbe() {
    screenProbeTask?.cancel()
    screenProbeTask = nil
  }

  private func startScreenCaptureProbe(auto: Bool) {
    guard !isShutDown, window.isVisible, screenProbeTask == nil,
      setup.screenAllowed,
      auto ? setup.screenCaptureStatus == .idle : setup.screenCaptureStatus != .verified
    else { return }
    if auto { probeScreenCaptureOnAppear = false }
    let delay = auto ? screenCaptureProbeDelayMs : 0
    screenProbeTask = Task { @MainActor [weak self] in
      if delay > 0 {
        try? await Task.sleep(for: .milliseconds(delay))
      }
      guard let self, !Task.isCancelled else { return }
      guard !self.isShutDown, self.window.isVisible,
        self.setup.screenAllowed,
        auto
          ? self.setup.screenCaptureStatus == .idle
          : self.setup.screenCaptureStatus != .verified
      else {
        self.screenProbeTask = nil
        return
      }
      self.bringToFrontTask?.cancel()
      self.bringToFrontTask = nil
      let allowed = await self.setup.verifyScreenCapture()
      guard !Task.isCancelled else { return }
      self.screenProbeTask = nil
      guard !self.isShutDown, self.window.isVisible else { return }
      self.syncPermissions(keepFrontOnAdvance: allowed)
      if allowed {
        self.bringToFront(reassert: true)
      }
      self.startPermissionPollIfNeeded()
      self.publish()
    }
    publish()
  }

  func scheduleScreenCaptureProbeOnAppear() {
    guard setup.screenCaptureStatus == .idle else { return }
    probeScreenCaptureOnAppear = true
    if ready && window.isVisible {
      startScreenCaptureProbe(auto: true)
    }
  }

  private func activateWindowNow() {
    guard !isShutDown, window.isVisible else { return }
    NSApp.activate(ignoringOtherApps: true)
    window.orderFrontRegardless()
    window.makeKeyAndOrderFront(nil)
  }

  func bringToFront(reassert: Bool = true) {
    guard !isShutDown, window.isVisible else { return }
    bringToFrontCount += 1
    activateWindowNow()
    bringToFrontTask?.cancel()
    bringToFrontTask = nil
    guard reassert else { return }
    bringToFrontTask = Task { @MainActor [weak self] in
      // macOS finishes dismissing system alerts (e.g. CoreServicesUIAgent TCC prompts)
      // slightly after the completion callback and tends to activate the previous regular
      // app over accessory windows. Reassert briefly if we lost frontmost status.
      for delay in [120, 220] {
        try? await Task.sleep(for: .milliseconds(delay))
        guard let self, !Task.isCancelled, !self.isShutDown, self.window.isVisible else {
          return
        }
        if !NSApp.isActive || !self.window.isKeyWindow {
          self.activateWindowNow()
        }
      }
      self?.bringToFrontTask = nil
    }
  }

  private func cancelAutoAdvance() {
    autoAdvanceTask?.cancel()
    autoAdvanceTask = nil
  }

  private func scheduleOnboardingAutoAdvance(keepFront: Bool) {
    guard !isShutDown, window.isVisible, mode == "onboarding", onboardingStep == "permissions",
      setup.screenReadyForOnboarding, setup.micStatus == .allowed
    else { return }
    cancelAutoAdvance()
    let delay = onboardingAutoAdvanceDelayMs
    autoAdvanceTask = Task { @MainActor [weak self] in
      if delay > 0 {
        try? await Task.sleep(for: .milliseconds(delay))
      }
      guard let self, !Task.isCancelled, !self.isShutDown, self.window.isVisible,
        self.mode == "onboarding", self.onboardingStep == "permissions",
        self.setup.screenReadyForOnboarding, self.setup.micStatus == .allowed
      else { return }
      self.autoAdvanceTask = nil
      self.onboardingStep = "provider"
      self.statusMessage = nil
      self.statusIsError = false
      self.loadCatalogIfNeeded()
      self.startPermissionPollIfNeeded()
      self.publish()
      if keepFront && (!NSApp.isActive || !self.window.isKeyWindow) {
        self.activateWindowNow()
      }
    }
  }

  func setExtraCaptureProtection(_ enabled: Bool) {
    (window.contentView as? CaptureShield)?.setExtraCaptureProtection(enabled)
  }

  func notifyShortcutTested() {
    guard mode == "settings" else { return }
    activeTab = "shortcuts"
    startPermissionPollIfNeeded()
    publish()
  }

  func switchMode(_ nextMode: String, tab: String? = nil, onboardingStep nextStep: String? = nil) {
    cancelAutoAdvance()
    cancelScreenProbe()
    mode = nextMode
    window.title = mode == "onboarding" ? "Set up Slipglass" : "Slipglass Settings"
    if let tab { activeTab = tab }
    if let nextStep, ["permissions", "provider"].contains(nextStep) {
      onboardingStep = nextStep
    }
    statusMessage = nil
    statusIsError = false
    if (mode == "settings" && activeTab == "answers")
      || (mode == "onboarding" && onboardingStep == "provider")
    {
      loadCatalogIfNeeded()
    }
    if mode == "settings" && activeTab == "research", !draft.researchFolders.isEmpty {
      indexManager.warmDraftFolders(draft.researchFolders)
    }
    if mode == "onboarding" && onboardingStep == "permissions" {
      setup.refreshAccess()
      lastScreenAllowed = setup.screenAllowed
      lastCaptureStatus = setup.screenCaptureStatus
      lastMicStatus = setup.micStatus
    }
    startPermissionPollIfNeeded()
    publish()
    if mode != "onboarding" {
      updater.retryDeferredBackgroundCheckIfNeeded()
    }
  }

  func refresh() {
    // Re-registering shortcuts synchronously calls back through SetupStatus.changed.
    guard !stoppingShortcutRecording else { return }
    publish()
  }

  func shutdown() {
    guard !isShutDown else { return }
    isShutDown = true
    stopShortcutRecording()
    catalogTask?.cancel()
    catalogTask = nil
    permissionPollTask?.cancel()
    permissionPollTask = nil
    bringToFrontTask?.cancel()
    bringToFrontTask = nil
    cancelScreenProbe()
    cancelAutoAdvance()
    folderPanel?.cancel(nil)
    folderPanel = nil
    if !saved { indexManager.discardDraftWarmup() }
    NotificationCenter.default.removeObserver(self)
    web.stopLoading()
    web.configuration.userContentController.removeScriptMessageHandler(
      forName: "slipglassSettings", contentWorld: .page)
  }

  private func startPermissionPollIfNeeded() {
    let watching =
      !isShutDown && window.isVisible
      && ((mode == "onboarding" && onboardingStep == "permissions")
        || (mode == "settings" && activeTab == "overview"))
      && (!setup.screenAllowed || setup.micStatus != .allowed)
    guard watching else {
      permissionPollTask?.cancel()
      permissionPollTask = nil
      return
    }
    guard permissionPollTask == nil else { return }
    permissionPollTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(750))
        guard let self, !Task.isCancelled, !self.isShutDown, self.window.isVisible else { break }
        if self.syncPermissions(keepFrontOnAdvance: false) {
          self.publish()
        }
        if self.setup.screenAllowed && self.setup.micStatus == .allowed { break }
      }
      self?.permissionPollTask = nil
    }
  }

  @objc private func appDidBecomeActive() {
    refreshStoredApiKey(force: true)
    syncPermissions(keepFrontOnAdvance: false)
    setup.refreshKeys()
    startPermissionPollIfNeeded()
    publish()
    if ready && window.isVisible && mode == "onboarding" && onboardingStep == "permissions"
      && setup.screenAllowed && setup.screenCaptureStatus == .idle
    {
      startScreenCaptureProbe(auto: true)
    }
  }

  // MARK: - NSWindowDelegate

  func windowWillClose(_ notification: Notification) {
    stopShortcutRecording()
    catalogTask?.cancel()
    permissionPollTask?.cancel()
    permissionPollTask = nil
    bringToFrontTask?.cancel()
    bringToFrontTask = nil
    cancelScreenProbe()
    cancelAutoAdvance()
    if !saved { indexManager.discardDraftWarmup() }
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
        self.shortcutValidationError = "Slipglass already uses this shortcut."
        self.publish()
        return nil
      }
      KeyboardShortcuts.setShortcut(shortcut, for: target)
      self.stopShortcutRecording()
      return nil
    }
    publish()
  }

  private func stopShortcutRecording(publish shouldPublish: Bool = true) {
    if let monitor = keyMonitor {
      NSEvent.removeMonitor(monitor)
      keyMonitor = nil
    }
    let wasRecording = recordingShortcut != nil
    recordingShortcut = nil
    shortcutValidationError = nil
    if wasRecording {
      stoppingShortcutRecording = true
      setup.editShortcut(false)
      stoppingShortcutRecording = false
      if shouldPublish { publish() }
    }
  }

  // MARK: - Codex Effort Catalog

  private func loadCatalogIfNeeded(publishLoading: Bool = true) {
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
    if publishLoading { publish() }
    catalogTask = Task { [weak self] in
      do {
        try await Task.sleep(for: .milliseconds(250))
        let choices = try await CodexSession.supportedEfforts(for: model)
        guard let self, !Task.isCancelled, !self.draft.api, self.draft.codexModel == model else {
          return
        }
        guard let first = choices.first else {
          throw AssistantError("No supported reasoning levels for this model.")
        }
        self.availableEfforts = choices
        self.effortsLoading = false
        if !choices.contains(self.draft.effort) { self.draft.codexEffort = first }
        self.publish()
      } catch {
        guard let self, !Task.isCancelled, !self.draft.api, self.draft.codexModel == model else {
          return
        }
        self.effortsLoading = false
        self.catalogError = "Check the model name and Codex CLI sign-in."
        self.publish()
      }
    }
  }

  // MARK: - Course Folder Picker (Multi-Folder)

  private func addCourseFolders() {
    guard folderPanel == nil else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    panel.prompt = "Add Folders"
    panel.message =
      "Choose one or more folders. Slipglass pre-indexes PDF, Markdown and text files in the background on this Mac."
    panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
    folderPanel = panel
    bringToFrontTask?.cancel()
    bringToFrontTask = nil
    NSApp.activate(ignoringOtherApps: true)
    panel.begin { [weak self, weak panel] response in
      guard let self, let panel, self.folderPanel === panel else { return }
      self.folderPanel = nil
      guard response == .OK, !panel.urls.isEmpty else {
        self.bringToFront(reassert: true)
        return
      }
      var added = 0
      var firstError: Error?
      for url in panel.urls {
        if self.draft.researchFolders.count >= Settings.CourseFolder.maxFolders {
          firstError = AssistantError("Add up to \(Settings.CourseFolder.maxFolders) folders.")
          break
        }
        do {
          let folder = try Settings.CourseFolder(url)
          if !self.draft.researchFolders.contains(where: { $0.id == folder.id }) {
            self.draft.researchFolders.append(folder)
            added += 1
          }
        } catch {
          if firstError == nil { firstError = error }
        }
      }
      if let firstError, added == 0 {
        self.statusMessage = firstError.localizedDescription
        self.statusIsError = true
      } else if let firstError {
        self.statusMessage = firstError.localizedDescription
        self.statusIsError = false
      } else {
        self.statusMessage = nil
        self.statusIsError = false
      }
      if added > 0 {
        self.indexManager.warmDraftFolders(self.draft.researchFolders)
      }
      self.publish()
      self.bringToFront(reassert: true)
    }
  }

  // MARK: - State Serialization

  private func refreshStoredApiKey(force: Bool = false) {
    guard force || draft.base != storedApiKeyBase else { return }
    storedApiKeyBase = draft.base
    cachedHasStoredApiKey = Credentials.exists(draft.base)
  }

  private func makeStatePayload() -> SettingsStatePayload {
    version += 1
    let slots = SetupStatus.names.map { name -> ShortcutSlotPayload in
      let busy = setup.unavailable.contains(name)
      let alternate = busy || name.shortcut == name.initialShortcut
        ? setup.alternative(for: name)?.description : nil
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

    let folderPresentation = indexManager.settingsPresentation(for: draft.researchFolders)
    let audioSources = Settings.availableAudioSources(
      currentSource: draft.source, storedName: draft.sourceName
    ).map { AudioSourceOptionPayload(id: $0.id, label: $0.label) }
    let appVersion =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.4"
    let appBuild =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""

    let draftPayload = SettingsDraftPayload(
      api: draft.api,
      base: draft.base,
      codexModel: draft.codexModel,
      codexEffort: draft.effort.rawValue,
      webSearch: draft.webSearch == true,
      apiModel: draft.apiModel,
      source: draft.source,
      display: draft.display,
      instructions: draft.instructions,
      extraCaptureProtection: draft.extraCaptureProtection,
      menuIcon: (draft.menuIcon ?? .always).rawValue,
      floatingBar: draft.floatingBarMode.rawValue,
      liveLanguage: draft.liveCallLanguage.rawValue,
      researchFolders: folderPresentation.items
    )

    let effectiveCaptureStatus: String
    if !setup.screenAllowed {
      effectiveCaptureStatus = "idle"
    } else if mode == "onboarding" || probeScreenCaptureOnAppear {
      effectiveCaptureStatus =
        setup.screenCaptureStatus == .idle
        ? ((screenProbeTask != nil || probeScreenCaptureOnAppear)
          ? "confirming" : "needsConfirmation")
        : setup.screenCaptureStatus.rawValue
    } else {
      effectiveCaptureStatus =
        setup.screenCaptureStatus == .idle ? "verified" : setup.screenCaptureStatus.rawValue
    }

    return SettingsStatePayload(
      version: version,
      appliedSeq: appliedSeq,
      mode: mode,
      onboardingStep: onboardingStep,
      appVersion: appVersion,
      appBuild: appBuild,
      activeTab: activeTab,
      draft: draftPayload,
      audioSources: audioSources,
      hasUnsavedChanges: hasUnsavedChanges,
      hasStoredApiKey: cachedHasStoredApiKey,
      codexInstalled: CodexSession.installed != nil,
      providerDisplay: draft.provider,
      screenAllowed: setup.screenAllowed,
      screenRequested: setup.requested,
      screenCaptureStatus: effectiveCaptureStatus,
      micStatus: setup.micStatus.rawValue,
      updatesConfigured: updater.isConfigured,
      canCheckForUpdates: updater.canCheckForUpdates,
      automaticUpdateChecks: updater.automaticallyChecksForUpdates,
      availableUpdateVersion: updater.availableUpdateVersion,
      liveModelsReady: modelStore.isReady(for: draft.liveCallLanguage),
      liveModelsBytes: modelStore.installedBytes(),
      availableEfforts: availableEfforts.map(\.rawValue),
      effortsLoading: effortsLoading,
      catalogError: catalogError,
      shortcuts: slots,
      hasUnavailableShortcuts: !setup.unavailable.isEmpty,
      researchIndexStatus: folderPresentation.status,
      researchIndexSummary: folderPresentation.summary,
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
      "window.slipglassSettings?.setState(state)",
      arguments: ["state": object], in: nil, in: .page, completionHandler: nil)
  }

  // MARK: - Command Dispatch

  private func handle(_ command: SettingsCommandEnvelope) -> Any {
    switch command.type {
    case "setDragRegions":
      web.updateDragRegions(
        regions: (command.regions ?? []).map(\.cgRect),
        excluded: (command.excluded ?? []).map(\.cgRect),
        overlayOpen: command.overlayOpen ?? false
      )
      return true
    case "windowDrag":
      web.performWindowDrag()
      return true
    case "close":
      window.close()
      return true
    case "setTab":
      guard let tab = command.tab, ["overview", "answers", "research", "shortcuts", "sharing"].contains(tab) else {
        return false
      }
      if let seq = command.seq { appliedSeq = seq }
      if activeTab == "shortcuts" && tab != "shortcuts" { setup.tested = nil }
      stopShortcutRecording(publish: false)
      activeTab = tab
      if tab == "overview" { setup.refreshAccess() }
      if tab == "answers" { loadCatalogIfNeeded() }
      if tab == "research", !draft.researchFolders.isEmpty {
        indexManager.warmDraftFolders(draft.researchFolders)
      }
      startPermissionPollIfNeeded()
      publish()
      return true
    case "setOnboardingStep":
      guard let step = command.step, ["permissions", "provider"].contains(step) else {
        return false
      }
      if let seq = command.seq { appliedSeq = seq }
      cancelAutoAdvance()
      cancelScreenProbe()
      onboardingStep = step
      statusMessage = nil
      statusIsError = false
      if step == "provider" { loadCatalogIfNeeded() }
      if step == "permissions" {
        setup.refreshAccess()
        lastScreenAllowed = setup.screenAllowed
        lastCaptureStatus = setup.screenCaptureStatus
        lastMicStatus = setup.micStatus
      }
      startPermissionPollIfNeeded()
      publish()
      return true
    case "openFullSettings":
      cancelAutoAdvance()
      cancelScreenProbe()
      mode = "settings"
      window.title = "Slipglass Settings"
      if let tab = command.tab, ["overview", "answers", "research", "shortcuts", "sharing"].contains(tab) {
        activeTab = tab
      } else {
        activeTab = "overview"
      }
      statusMessage = nil
      statusIsError = false
      setup.refreshAccess()
      if activeTab == "answers" { loadCatalogIfNeeded() }
      if activeTab == "research", !draft.researchFolders.isEmpty {
        indexManager.warmDraftFolders(draft.researchFolders)
      }
      startPermissionPollIfNeeded()
      publish()
      updater.retryDeferredBackgroundCheckIfNeeded()
      return true
    case "completeOnboarding":
      cancelAutoAdvance()
      cancelScreenProbe()
      stopShortcutRecording()
      let key = command.apiKeyInput ?? ""
      do {
        saved = true
        try onCompleteOnboarding?(draft, key)
        return true
      } catch {
        saved = false
        refreshStoredApiKey(force: true)
        onboardingStep = "provider"
        statusMessage = error.localizedDescription
        statusIsError = true
        publish()
        return false
      }
    case "updateDraft":
      guard let patch = command.patch else { return false }
      if let seq = command.seq { appliedSeq = seq }
      applyPatch(patch)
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
      refreshStoredApiKey(force: true)
      publish()
      return true
    case "addCourseFolders":
      addCourseFolders()
      return true
    case "removeCourseFolder":
      if let id = command.id {
        draft.researchFolders.removeAll { $0.id == id }
      } else {
        draft.researchFolders.removeAll()
      }
      statusMessage = nil
      statusIsError = false
      indexManager.warmDraftFolders(draft.researchFolders)
      publish()
      return true
    case "reindexCourseFolders":
      statusMessage = nil
      statusIsError = false
      indexManager.warmDraftFolders(draft.researchFolders, force: true)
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
      bringToFrontTask?.cancel()
      bringToFrontTask = nil
      syncPermissions(keepFrontOnAdvance: false)
      if setup.screenAllowed {
        startScreenCaptureProbe(auto: false)
      } else {
        onMarkPermissionRelaunch?(mode == "onboarding" ? "onboarding" : activeTab)
        setup.requestAccess()
        syncPermissions(keepFrontOnAdvance: false)
        startPermissionPollIfNeeded()
        publish()
      }
      return true
    case "requestMicAccess":
      syncPermissions(keepFrontOnAdvance: true)
      let wasNotDetermined = setup.micStatus == .notDetermined
      if setup.micStatus == .denied {
        bringToFrontTask?.cancel()
        bringToFrontTask = nil
        onMarkPermissionRelaunch?(mode == "onboarding" ? "onboarding" : activeTab)
      }
      setup.requestMicPermission { [weak self] in
        guard let self, !self.isShutDown, self.window.isVisible else { return }
        self.syncPermissions(keepFrontOnAdvance: wasNotDetermined)
        if wasNotDetermined {
          self.bringToFront(reassert: true)
        }
        self.startPermissionPollIfNeeded()
        self.publish()
      }
      startPermissionPollIfNeeded()
      publish()
      return true
    case "relaunchApp":
      onMarkPermissionRelaunch?(mode == "onboarding" ? "onboarding" : activeTab)
      onRelaunch?()
      return true
    case "checkForUpdates":
      updater.checkForUpdates()
      return true
    case "clearLiveModels":
      do {
        if let onClearLiveModels {
          try onClearLiveModels()
        } else {
          try modelStore.removeAllModels()
        }
        statusMessage = "Speech models removed."
        statusIsError = false
      } catch {
        statusMessage = error.localizedDescription
        statusIsError = true
      }
      publish()
      return true
    case "save":
      stopShortcutRecording()
      let key = command.apiKeyInput ?? ""
      let requestAccess = command.requestAccess ?? false
      do {
        saved = true
        try onSave?(draft, key, requestAccess, activeTab)
        return true
      } catch {
        saved = false
        refreshStoredApiKey(force: true)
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
    if let base = patch.base {
      draft.base = base
      refreshStoredApiKey()
    }
    if let codexModel = patch.codexModel { draft.codexModel = codexModel }
    if let effortRaw = patch.codexEffort, let effort = ReasoningEffort(rawValue: effortRaw) {
      draft.codexEffort = effort
    }
    if let webSearch = patch.webSearch { draft.webSearch = webSearch }
    if let apiModel = patch.apiModel { draft.apiModel = apiModel }
    if let source = patch.source {
      draft.source = source
      draft.sourceName =
        source == CallAudio.systemSource ? nil : Settings.appDisplayName(for: source)
    }
    if let display = patch.display { draft.display = display }
    if let instructions = patch.instructions { draft.instructions = instructions }
    if let extra = patch.extraCaptureProtection {
      draft.extraCaptureProtection = extra
    }
    if let iconRaw = patch.menuIcon, let icon = Settings.IconVisibility(rawValue: iconRaw) {
      draft.menuIcon = icon
    }
    if let barRaw = patch.floatingBar, let bar = Settings.FloatingBarMode(rawValue: barRaw) {
      draft.floatingBar = bar
    }
    if let langRaw = patch.liveLanguage, let lang = LiveLanguage(rawValue: langRaw) {
      draft.liveLanguage = lang
    }
    statusMessage = nil
    statusIsError = false
    if draft.api {
      catalogTask?.cancel()
      catalogTask = nil
      effortsLoading = false
    } else if wasAPI || draft.codexModel != previousCodexModel {
      loadCatalogIfNeeded(publishLoading: false)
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
    if pendingBringToFront {
      pendingBringToFront = false
      bringToFront(reassert: true)
    }
    if probeScreenCaptureOnAppear && setup.screenAllowed && setup.screenCaptureStatus == .idle {
      startScreenCaptureProbe(auto: true)
    } else {
      probeScreenCaptureOnAppear = false
      publish()
    }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready = false
    web.clearDragRegions()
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
