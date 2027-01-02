import AppKit
import Carbon
import KeyboardShortcuts
import SlipglassCore
import WebKit

@MainActor private func findWebView(_ view: NSView?) -> WKWebView? {
  guard let view else { return nil }
  if let web = view as? WKWebView { return web }
  for subview in view.subviews { if let web = findWebView(subview) { return web } }
  return nil
}

@MainActor func waitWeb(_ web: WKWebView, _ code: String) async throws {
  let deadline = ContinuousClock.now + .seconds(8)
  while true {
    let ok: Bool = await withCheckedContinuation { continuation in
      web.callAsyncJavaScript(code, arguments: [:], in: nil, in: .page) { result in
        continuation.resume(returning: (try? result.get() as? Bool) == true)
      }
    }
    if ok { return }
    if ContinuousClock.now >= deadline { throw CocoaError(.coderInvalidValue) }
    try await Task.sleep(for: .milliseconds(25))
  }
}

@MainActor func export(_ window: NSWindow, _ name: String) async throws {
  let file = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name + ".png")
  if let web = findWebView(window.contentView) {
    let image = try await web.takeSnapshot(configuration: nil)
    guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let data = rep.representation(using: .png, properties: [:])
    else { throw CocoaError(.coderInvalidValue) }
    try data.write(to: file)
    return
  }
  guard let view = window.contentView?.subviews.first else { throw CocoaError(.coderInvalidValue) }
  view.layoutSubtreeIfNeeded()
  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
  view.cacheDisplay(in: view.bounds, to: rep)
  let data = rep.representation(using: .png, properties: [:])!
  try data.write(to: file)
}

// Exercise the application Carbon handler within the QA process.
// Neither a system-wide event nor Accessibility permission is needed.
@MainActor private func dispatchPress(_ id: UInt32) throws {
  let t = GetCurrentEventTime()
  try keyEvent(id, true, t)
  try keyEvent(id, false, t + 0.08)
}

@MainActor private func keyEvent(_ id: UInt32, _ down: Bool, _ time: TimeInterval) throws {
  var event: EventRef?
  guard
    CreateEvent(
      nil, OSType(kEventClassKeyboard), UInt32(down ? kEventHotKeyPressed : kEventHotKeyReleased), time, 0,
      &event) == noErr, let event
  else {
    throw CocoaError(.coderInvalidValue)
  }
  defer { ReleaseEvent(event) }
  var key = EventHotKeyID(signature: GlobalShortcuts.signature, id: id)
  guard
    SetEventParameter(
      event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID),
      MemoryLayout<EventHotKeyID>.size, &key) == noErr
  else {
    throw CocoaError(.coderInvalidValue)
  }
  SendEventToEventTarget(event, GetApplicationEventTarget())
}

// A same-process duplicate can fail even for shared hotkeys. Use a different
// process so this assertion tests the actual WindowServer reservation.
@MainActor func probeShortcuts() -> Never {
  let keys = [(kVK_ANSI_A, optionKey), (kVK_ANSI_Z, optionKey), (kVK_ANSI_S, optionKey),
    (kVK_ANSI_A, optionKey | shiftKey), (kVK_ANSI_R, optionKey)]
  for (code, flags) in keys {
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(
      UInt32(code), UInt32(flags),
      EventHotKeyID(signature: 0x534c_5047, id: UInt32(code + 1)), GetApplicationEventTarget(),
      UInt32(kEventHotKeyExclusive), &ref)
    if let ref { UnregisterEventHotKey(ref) }
    guard status == eventHotKeyExistsErr else { exit(1) }
  }
  exit(0)
}

@MainActor private final class RecorderFixture: CallRecording, MicrophoneRecording {
  func start() async throws { try await start(bundleID: "mic") }
  var starts = [String]()
  var stops = 0
  var cancellations = 0
  var failStart = false
  var onStart: (() async -> Void)?
  func start(bundleID: String) async throws {
    starts.append(bundleID)
    if failStart { throw AssistantError("Call unavailable") }
    await onStart?()
  }
  func stop() async throws -> Data {
    stops += 1
    return Data([1, 2, 3])
  }
  func cancel() { cancellations += 1 }
}

private final class ReplyFixture: URLProtocol, @unchecked Sendable {
  @MainActor static var finishPages: (() -> Void)?
  @MainActor static var onLiveSteerStarted: (() -> Void)?
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let response = HTTPURLResponse(
      url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    let value = request.url!.pathComponents[1]
    if value == "hold" { return }
    if value == "pages" {
      let body = String(repeating: #"A paragraph to scroll past while reading the answer.\n\n"#, count: 45)
      let chunk = #"data: {"choices":[{"delta":{"content":"\#(body)"}}]}"#
      client?.urlProtocol(self, didLoad: Data((chunk + "\n\n").utf8))
      Task { @MainActor in
        Self.finishPages = {
          self.client?.urlProtocol(self, didLoad: Data("data: [DONE]\n\n".utf8))
          self.client?.urlProtocolDidFinishLoading(self)
        }
      }
      return
    }
    if value == "live-steer" {
      var body = request.httpBody ?? Data()
      if let stream = request.httpBodyStream {
        stream.open()
        defer { stream.close() }
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
          let n = stream.read(&buf, maxLength: buf.count)
          if n <= 0 { break }
          body.append(contentsOf: buf.prefix(n))
        }
      }
      let payload = String(decoding: body, as: UTF8.self)
      // First request stays open until steered; steered retry carries the clarification
      // and must NOT leak prior Quick history or screenshots.
      guard payload.contains("Keep it one sentence") else {
        Task { @MainActor in Self.onLiveSteerStarted?() }
        return
      }
      guard payload.contains("ARC prevent retain cycles"),
        !payload.contains("PRIOR_QUICK_SECRET"),
        !payload.contains("base64,")
      else {
        client?.urlProtocol(self, didFailWithError: CocoaError(.coderInvalidValue))
        return
      }
      let chunk = #"data: {"choices":[{"delta":{"content":"Weak breaks cycles."},"finish_reason":"stop"}]}"#
      client?.urlProtocol(self, didLoad: Data((chunk + "\n\n").utf8))
      client?.urlProtocolDidFinishLoading(self)
      return
    }
    if value == "live-only" {
      var body = request.httpBody ?? Data()
      if let stream = request.httpBodyStream {
        stream.open()
        defer { stream.close() }
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
          let n = stream.read(&buf, maxLength: buf.count)
          if n <= 0 { break }
          body.append(contentsOf: buf.prefix(n))
        }
      }
      let payload = String(decoding: body, as: UTF8.self)
      guard payload.contains("ARC prevent retain cycles"),
        !payload.contains("PRIOR_QUICK_SECRET"),
        !payload.contains("base64,")
      else {
        client?.urlProtocol(self, didFailWithError: CocoaError(.coderInvalidValue))
        return
      }
      let chunk = #"data: {"choices":[{"delta":{"content":"Use weak or unowned references."},"finish_reason":"stop"}]}"#
      client?.urlProtocol(self, didLoad: Data((chunk + "\n\n").utf8))
      client?.urlProtocolDidFinishLoading(self)
      return
    }
    if value == "steering" {
      var body = request.httpBody ?? Data()
      if let stream = request.httpBodyStream {
        stream.open()
        defer { stream.close() }
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
          let n = stream.read(&buf, maxLength: buf.count)
          if n <= 0 { break }
          body.append(contentsOf: buf.prefix(n))
        }
      }
      let payload = String(decoding: body, as: UTF8.self)
      guard payload.contains("Focus on 2") else { return }
      guard payload.contains("spoken"), payload.contains("base64,") else {
        client?.urlProtocol(self, didFailWithError: CocoaError(.coderInvalidValue))
        return
      }
    }
    if value == "study-mic" {
      var body = request.httpBody ?? Data()
      if let stream = request.httpBodyStream {
        stream.open()
        defer { stream.close() }
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
          let n = stream.read(&buf, maxLength: buf.count)
          if n <= 0 { break }
          body.append(contentsOf: buf.prefix(n))
        }
      }
      let payload = String(decoding: body, as: UTF8.self)
      if payload.contains("input_audio") {
        let chunk = #"data: {"choices":[{"delta":{"content":"dictated"},"finish_reason":"stop"}]}"#
        client?.urlProtocol(self, didLoad: Data((chunk + "\n\n").utf8))
        client?.urlProtocolDidFinishLoading(self)
        return
      }
      if !payload.contains("Synthetic score 42") {
        let call = #"{"choices":[{"message":{"content":null,"tool_calls":[{"id":"c1","type":"function","function":{"name":"read_page","arguments":"{\"document\":\"D1\",\"page\":1}"}}]},"finish_reason":"tool_calls"}]}"#
        client?.urlProtocol(self, didLoad: Data(call.utf8))
        client?.urlProtocolDidFinishLoading(self)
        return
      }
      let answer = #"{"choices":[{"message":{"content":"Verified. [D1:1]"},"finish_reason":"stop"}]}"#
      client?.urlProtocol(self, didLoad: Data(answer.utf8))
      client?.urlProtocolDidFinishLoading(self)
      return
    }
    if value == "study" || value == "steering" {
      let answer = #"{"choices":[{"message":{"content":"Verified."},"finish_reason":"stop"}]}"#
      client?.urlProtocol(self, didLoad: Data(answer.utf8))
      client?.urlProtocolDidFinishLoading(self)
      return
    }
    let chunk = #"data: {"choices":[{"delta":{"content":"\#(value)"},"finish_reason":"stop"}]}"#
    client?.urlProtocol(self, didLoad: Data((chunk + "\n\n").utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@MainActor private func findField(_ view: NSView) -> NSTextField? {
  if let field = view as? NSTextField, field.isEditable { return field }
  for subview in view.subviews { if let field = findField(subview) { return field } }
  return nil
}

extension Assistant {
  private func measureHeight(_ web: WKWebView, selector: String) async throws -> Double {
    try await withCheckedThrowingContinuation { continuation in
      web.callAsyncJavaScript(
        "return document.querySelector(selector)?.getBoundingClientRect().height ?? 0;",
        arguments: ["selector": selector], in: nil, in: .page
      ) { result in
        continuation.resume(with: result.map { ($0 as? NSNumber)?.doubleValue ?? 0 })
      }
    }
  }

  private func checkGentleUpdates(
    expectedVersion: String,
    setMockScreen: (Bool) -> Void,
    setMockMic: (SetupStatus.MicAccess) -> Void,
    export: @MainActor (NSWindow, String) async throws -> Void,
    check: (Bool, String) throws -> Void
  ) async throws {
    configureUpdaterCallbacks()
    var updateCheckCount = 0
    var backgroundRetryCount = 0
    updater.onCheckForUpdates = { updateCheckCount += 1 }
    updater.onBackgroundRetry = { backgroundRetryCount += 1 }
    defer {
      updater.onCheckForUpdates = nil
      updater.onBackgroundRetry = nil
    }
    menu()
    try check(
      item?.menu?.items.contains(where: { $0.title == "Check for Updates…" }) == true,
      "menu bar exposes Check for Updates item")

    // Background checks stay enabled both in default sharing mode and with extra capture protection.
    let savedProtection = settings.extraCaptureProtection
    settings.extraCaptureProtection = false
    let allowedDefault = updater.shouldAllowBackgroundCheck() && !updater.deferredBackgroundCheck
    settings.extraCaptureProtection = true
    let allowedExtra = updater.shouldAllowBackgroundCheck() && !updater.deferredBackgroundCheck
    settings.extraCaptureProtection = savedProtection
    try check(
      allowedDefault && allowedExtra,
      "background update checks stay allowed regardless of extra capture protection")

    // Background checks defer during onboarding and retry immediately when onboarding transitions to settings.
    openSettingsWindow(mode: "onboarding", initialTab: "overview", onboardingStep: "permissions")
    guard let deferredOnboardingWin = prefs, let deferredOnboardingCtrl = settingsController else {
      throw CocoaError(.coderInvalidValue)
    }
    let deferredDuringOnboarding =
      !updater.shouldAllowBackgroundCheck() && updater.deferredBackgroundCheck && backgroundRetryCount == 0
    try check(deferredDuringOnboarding, "background update check defers during onboarding")
    try await waitWeb(
      deferredOnboardingCtrl.web,
      "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'openFullSettings',tab:'overview'});")
    try check(
      backgroundRetryCount == 1 && !updater.deferredBackgroundCheck,
      "deferred background check retries immediately when leaving onboarding for full settings")
    deferredOnboardingWin.close()

    // Manual check clears any pending deferred background retry.
    openSettingsWindow(mode: "onboarding", initialTab: "overview", onboardingStep: "permissions")
    guard let deferredManualWin = prefs else { throw CocoaError(.coderInvalidValue) }
    try check(
      !updater.shouldAllowBackgroundCheck() && updater.deferredBackgroundCheck,
      "second onboarding check marks deferred retry")
    updater.checkForUpdates()
    try check(
      updateCheckCount == 1 && !updater.deferredBackgroundCheck,
      "manual update check clears deferred background retry")
    deferredManualWin.close()
    try check(
      backgroundRetryCount == 1,
      "closing onboarding after manual check does not fire redundant background retry")

    preferences()
    guard let settingsWin2 = prefs, let settingsCtrl2 = settingsController else {
      throw CocoaError(.coderInvalidValue)
    }
    let settingsWeb2 = settingsCtrl2.web
    try await waitWeb(
      settingsWeb2,
      """
      return (document.querySelector('[data-testid="app-version"]')?.textContent ?? '').includes('\(expectedVersion)')
        && !!document.querySelector('[data-testid="mic-access"]')
        && !!document.querySelector('[data-testid="updates"]');
      """)
    try await waitWeb(
      settingsWeb2,
      "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'checkForUpdates'});")
    try check(updateCheckCount == 2, "Settings updates row triggers Check for Updates")

    // Gentle scheduled update reminder surfaces in menu bar, Settings Overview, Settings footer (even alongside warnings), and Quick panel.
    updater.recordAvailableUpdate("v0.8.0")
    let menuHasUpdate = item?.menu?.items.contains(where: { $0.title == "Update Available (0.8.0)…" }) == true
    let menuHasCheck = item?.menu?.items.contains(where: { $0.title == "Check for Updates…" }) == true
    try check(
      updater.availableUpdateVersion == "0.8.0" && menuHasUpdate && !menuHasCheck,
      "gentle update reminder normalizes version and updates menu bar title")
    try await waitWeb(
      settingsWeb2,
      """
      const row = document.querySelector('[data-testid="updates"]');
      return !!row && row.textContent.includes('v0.8.0 available')
        && row.querySelector('button')?.textContent?.trim() === 'Install Update';
      """)
    try check(true, "Settings Overview shows gentle update reminder and Install Update button")
    try await waitWeb(
      settingsWeb2,
      "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'setTab',tab:'answers'});")
    try await waitWeb(
      settingsWeb2,
      """
      const link = document.querySelector('[data-testid="footer-update"]');
      const status = document.querySelector('[data-testid="settings-status"]');
      return !!link && link.textContent.includes('Update v0.8.0')
        && !!status && status.textContent.includes('Screen access required');
      """)
    try check(true, "Settings footer shows update link alongside status warnings on other tabs")
    try await waitWeb(
      settingsWeb2,
      "document.querySelector('[data-testid=\"footer-update\"]')?.click(); return true;")
    try await waitWeb(
      settingsWeb2,
      "return !!document.querySelector('[data-testid=\"updates\"]');")
    try check(true, "clicking Settings footer update link returns to Overview")
    panel.present()
    try await waitWeb(
      panelBridge.web,
      "return !!document.querySelector('[data-testid=\"update-dot\"]');")
    try check(true, "Quick panel Settings button displays subtle accent dot for available update")
    updater.finishUpdateSession()
    let menuRestored = item?.menu?.items.contains(where: { $0.title == "Check for Updates…" }) == true
    try check(
      updater.availableUpdateVersion == nil && menuRestored,
      "finishing update session clears reminder in menu bar")
    // Auto-installed updates staged for install-on-quit stay surfaced after the background cycle finishes,
    // and still permit deferred background retries once transient busy states end.
    updater.recordInstallOnQuitUpdate("v0.9.0")
    updater.finishUpdateCycle(isBackground: true, hadError: false)
    try check(
      updater.availableUpdateVersion == "0.9.0"
        && item?.menu?.items.contains(where: { $0.title == "Update Available (0.9.0)…" }) == true,
      "install-on-quit update stays surfaced after background update cycle finishes")
    // Post-update relaunch reopens Settings on Overview only when Settings was already visible.
    UserDefaults.standard.removeObject(forKey: Self.reopenAfterUpdateKey)
    updater.willRelaunchForUpdate()
    try check(
      UserDefaults.standard.string(forKey: Self.reopenAfterUpdateKey) == "overview",
      "update relaunch records Overview reopen when Settings is visible")
    UserDefaults.standard.removeObject(forKey: Self.reopenAfterUpdateKey)

    // Overview hides permission rows once granted so steady-state Settings stays uncluttered,
    // including fresh-launch .idle capture state, while keeping Screen shown if direct capture needs confirmation.
    setMockScreen(true)
    setMockMic(.allowed)
    setup.screenCaptureStatus = .idle
    setup.refreshAccess()
    settingsCtrl2.refresh()
    try await waitWeb(
      settingsWeb2,
      """
      return !document.querySelector('[data-testid="screen-access"]')
        && !document.querySelector('[data-testid="mic-access"]')
        && !!document.querySelector('[data-testid="updates"]');
      """)
    settingsWin2.appearance = NSAppearance(named: .aqua)
    await Task.yield()
    try await export(settingsWin2, "setup-ready")
    settingsWin2.appearance = NSAppearance(named: .darkAqua)
    await Task.yield()
    try await export(settingsWin2, "setup-ready-dark")
    settingsWin2.appearance = NSAppearance(named: .aqua)
    try check(true, "Overview hides Screen and Microphone rows once access is granted")

    // If macOS declines direct capture while Screen Recording TCC is allowed, capture transitions
    // from .idle to .needsConfirmation and Overview surfaces the Confirm Access action.
    settingsWin2.close()
    let savedCapture = capture
    let savedProbe = setup.probeCaptureAccess
    defer {
      capture = savedCapture
      setup.probeCaptureAccess = savedProbe
    }
    capture = { _ in throw ScreenInput.directCaptureDeclined }
    captureScreen(usingDraft: false)
    for _ in 0..<40 where job != nil || setup.screenCaptureStatus != .needsConfirmation {
      try await Task.sleep(for: .milliseconds(25))
    }
    capture = savedCapture
    try check(
      setup.screenCaptureStatus == .needsConfirmation
        && problem == ScreenInput.directCaptureDeclined.errorDescription,
      "declined direct capture moves status from .idle to .needsConfirmation")
    panel.orderOut(nil)
    clearChat()
    preferences()
    guard let confirmWin = prefs, let confirmCtrl = settingsController else {
      throw CocoaError(.coderInvalidValue)
    }
    try await waitWeb(
      confirmCtrl.web,
      """
      const screenRow = document.querySelector('[data-testid="screen-access"]');
      return !!screenRow
        && screenRow.textContent.includes('Confirm Access')
        && !document.querySelector('[data-testid="mic-access"]');
      """)
    try check(true, "Overview surfaces Screen row with Confirm Access after declined direct capture")
    confirmWin.close()

    // Verify startup routing for post-update reopen, including when both update and permission flags are set.
    let savedOnboardingDone = UserDefaults.standard.bool(forKey: Self.onboardingCompletedKey)
    defer {
      if savedOnboardingDone {
        UserDefaults.standard.set(true, forKey: Self.onboardingCompletedKey)
      } else {
        UserDefaults.standard.removeObject(forKey: Self.onboardingCompletedKey)
      }
      UserDefaults.standard.removeObject(forKey: Self.reopenAfterPermissionKey)
      UserDefaults.standard.removeObject(forKey: Self.reopenAfterUpdateKey)
    }
    var reopenProbeCount = 0
    setup.probeCaptureAccess = {
      reopenProbeCount += 1
      return false
    }
    setup.screenCaptureStatus = .idle
    setup.refreshAccess()
    UserDefaults.standard.removeObject(forKey: Self.onboardingCompletedKey)
    UserDefaults.standard.set("onboarding", forKey: Self.reopenAfterPermissionKey)
    UserDefaults.standard.set("overview", forKey: Self.reopenAfterUpdateKey)
    openLaunchSettingsIfNeeded(forceActivate: false)
    guard let reopenedWin = prefs, let reopenedCtrl = settingsController else {
      throw CocoaError(.coderInvalidValue)
    }
    reopenedCtrl.screenCaptureProbeDelayMs = 20
    try check(
      !reopenedCtrl.isOnboarding
        && UserDefaults.standard.string(forKey: Self.reopenAfterUpdateKey) == nil
        && UserDefaults.standard.string(forKey: Self.reopenAfterPermissionKey) == nil,
      "post-update reopen wins over onboarding permission restart flag and clears both flags")
    try await waitWeb(
      reopenedCtrl.web,
      """
      const screenRow = document.querySelector('[data-testid="screen-access"]');
      return !!document.querySelector('[data-testid="updates"]')
        && !document.querySelector('[data-testid="onboarding"]')
        && !!screenRow && screenRow.textContent.includes('Confirm Access');
      """)
    try check(
      reopenProbeCount == 1 && setup.screenCaptureStatus == .needsConfirmation,
      "post-update reopen preserves screen capture probe when a permission restart flag was also pending")
    reopenedWin.close()
    setup.probeCaptureAccess = savedProbe
    setup.screenCaptureStatus = .idle
    setup.refreshAccess()

    UserDefaults.standard.set(true, forKey: Self.onboardingCompletedKey)
    UserDefaults.standard.removeObject(forKey: Self.reopenAfterUpdateKey)
    openLaunchSettingsIfNeeded(forceActivate: false)
    try check(
      prefs == nil,
      "steady-state launch without reopenAfterUpdate stays silent in the menu bar")

    setMockScreen(false)
    setMockMic(.denied)
    setup.refreshAccess()
    openLaunchSettingsIfNeeded(forceActivate: false)
    guard let missingAccessWin = prefs, let missingAccessCtrl = settingsController else {
      throw CocoaError(.coderInvalidValue)
    }
    try await waitWeb(
      missingAccessCtrl.web,
      """
      return !document.querySelector('[data-testid="onboarding"]')
        && !!document.querySelector('[data-testid="screen-access"]')
        && !!document.querySelector('[data-testid="mic-access"]');
      """)
    try check(true, "launch without reopen flag still opens Overview when access is missing")
    missingAccessWin.close()

    UserDefaults.standard.set("overview", forKey: Self.reopenAfterUpdateKey)
    updater.willRelaunchForUpdate()
    try check(
      UserDefaults.standard.string(forKey: Self.reopenAfterUpdateKey) == nil,
      "update relaunch stays silent and clears stale flag when Settings is closed")
    openSettingsWindow(mode: "onboarding", initialTab: "overview", onboardingStep: "permissions")
    guard let stagedOnboardingWin = prefs, let stagedOnboardingCtrl = settingsController else {
      throw CocoaError(.coderInvalidValue)
    }
    updater.willRelaunchForUpdate()
    try check(
      UserDefaults.standard.string(forKey: Self.reopenAfterUpdateKey) == nil,
      "update relaunch does not record Settings reopen during onboarding")
    try check(
      !updater.shouldAllowBackgroundCheck() && updater.deferredBackgroundCheck,
      "staged install-on-quit update still records deferred background check during onboarding")
    try await waitWeb(
      stagedOnboardingCtrl.web,
      "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'openFullSettings',tab:'overview'});")
    try check(
      backgroundRetryCount == 2 && !updater.deferredBackgroundCheck
        && updater.availableUpdateVersion == "0.9.0",
      "deferred background check still retries when an install-on-quit update is already staged")
    let stagedSettingsWeb = stagedOnboardingCtrl.web
    updater.finishUpdateSession()
    try await waitWeb(
      panelBridge.web,
      "return !document.querySelector('[data-testid=\"update-dot\"]');")
    try await waitWeb(
      stagedSettingsWeb,
      """
      const row = document.querySelector('[data-testid="updates"]');
      return !!row && row.querySelector('button')?.textContent?.trim() === 'Check Now'
        && !row.textContent.includes('0.9.0');
      """)
    try check(true, "finishing update session clears reminder in Settings and Quick panel")
    panel.orderOut(nil)
    setMockScreen(false)
    setup.refreshAccess()
    stagedOnboardingWin.close()
  }

  private func checkVoiceGestures(
    _ call: RecorderFixture, _ check: (Bool, String) throws -> Void
  ) async throws {
    let invalid = CocoaError(.coderInvalidValue)
    guard let key = setup.shortcuts.eventID(for: .askCall) else { throw invalid }
    for flags in [UInt32(0), UInt32(optionKey)] {
      var ref: EventHotKeyRef?
      let result = RegisterEventHotKey(
        UInt32(kVK_Escape), flags, EventHotKeyID(signature: 0x534c_5047, id: 33),
        GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
      guard result == noErr, let ref else { throw invalid }
      defer { UnregisterEventHotKey(ref) }
      try dispatchPress(key)
      await job?.value
      try check(!busy && !recording && problem != nil && setup.shortcuts.escapeIDs.isEmpty,
        "Escape conflict blocks capture and releases partial registrations")
    }
    let t = GetCurrentEventTime()
    try keyEvent(key, true, t)
    await job?.value
    try keyEvent(key, true, t + 0.4)
    try check(recording && setup.shortcuts.escapeIDs.count == 2, "held key ignores repeats and reserves Escape")
    try keyEvent(key, false, t + 0.7)
    await job?.value
    try check(!recording && call.stops == 2 && history.count == 1 && setup.shortcuts.escapeIDs.isEmpty,
      "release submits exactly once and returns Escape")
    try keyEvent(key, true, t + 1)
    await job?.value
    guard let esc = setup.shortcuts.escapeIDs.first else { throw invalid }
    try dispatchPress(esc)
    try keyEvent(key, false, t + 2)
    try check(!busy && !recording && call.stops == 2 && setup.shortcuts.escapeIDs.isEmpty,
      "Escape during hold discards audio and suppresses release")
    try dispatchPress(key)
    await job?.value
    try check(recording, "short tap leaves the recorder running")
    stopRecording()
    await job?.value
    let original = text
    draft = "Draft"
    let mic = RecorderFixture()
    makeMicrophone = { _ in mic }
    let idleCapsuleHeight = try await measureHeight(
      panelBridge.web, selector: "[data-pane=\"quick\"] [data-testid=\"capsule\"]")
    dictate()
    await job?.value
    try dispatchPress(key)
    try check(recording && dictating && mic.starts == ["mic"] && call.stops == 3,
      "call shortcut never submits microphone audio")
    try await waitWeb(
      panelBridge.web,
      """
      const bar = document.querySelector('[data-pane="quick"] [data-testid="dictation"][data-phase="recording"]');
      return !!bar && !!bar.querySelector('[data-testid="dictation-cancel"]')
        && !!bar.querySelector('[data-testid="dictation-wave"] canvas')
        && !!bar.querySelector('[data-testid="dictation-stop"]')
        && !!bar.querySelector('[data-testid="dictation-send"]');
      """)
    panelBridge.pushAudioLevel(target: "quick", level: 0.72)
    let recordingCapsuleHeight = try await measureHeight(
      panelBridge.web, selector: "[data-pane=\"quick\"] [data-testid=\"capsule\"]")
    try check(
      idleCapsuleHeight > 0 && abs(recordingCapsuleHeight - idleCapsuleHeight) <= 1.0,
      "inline dictation bar preserves exact single-row composer capsule height")
    await Task.yield()
    try await export(panel, "microphone")
    guard let micEscape = setup.shortcuts.escapeIDs.first else { throw invalid }
    try dispatchPress(micEscape)
    try check(!recording && !dictating && text == original && history.count == 1
      && draft == "Draft" && mic.cancellations == 1 && mic.stops == 0,
      "microphone Escape preserves draft and history")
    dictate()
    await job?.value
    stopRecording()
    await job?.value
    try check(draft == "Draft 45" && text == original && history.count == 1 && mic.stops == 1,
      "microphone transcript appends to the draft without sending a chat turn")
    dictate()
    await job?.value
    cancel()
    try check(!busy && mic.cancellations == 2 && mic.stops == 1 && setup.shortcuts.escapeIDs.isEmpty,
      "cancel button discards microphone input")
    dictate()
    await job?.value
    try await waitWeb(
      panelBridge.web,
      "return !!document.querySelector('[data-pane=\"quick\"] [data-testid=\"dictation-send\"]:not(:disabled)');")
    try await waitWeb(
      panelBridge.web,
      "document.querySelector('[data-pane=\"quick\"] [data-testid=\"dictation-send\"]').click(); return true;")
    let sendDeadline = ContinuousClock.now + .seconds(5)
    while (history.count < 2 || busy || recording || dictating) && ContinuousClock.now < sendDeadline {
      try? await Task.sleep(for: .milliseconds(25))
    }
    let sendOk =
      !recording && !dictating && !busy && history.count == 2
      && history.last?.question.caption == "Draft 45 46"
      && history.last?.answer == "47" && draft.isEmpty && mic.stops == 2
    try check(sendOk, "dictation send button transcribes and immediately submits the message")
    var hidden = settings
    hidden.menuIcon = .never
    apply(hidden)
    dictate()
    await job?.value
    try check(recording && item == nil, "microphone has a panel indicator only")
    panel.orderOut(nil)
    try check(!busy && !recording && mic.cancellations == 3 && mic.stops == 2,
      "unexpected panel dismissal cancels microphone capture without uploading")
  }

  private func checkProviderSwitches(check: (Bool, String) throws -> Void) async throws {
    var draft = Settings()
    draft.api = false
    draft.webSearch = true
    draft.base = "https://example.org/v1"
    let secondBase = "https://example.org/v2"
    try Credentials.write("fixture", base: draft.base)
    try Credentials.write("fixture-2", base: secondBase)
    defer {
      try? Credentials.delete(draft.base)
      try? Credentials.delete(secondBase)
    }

    let controller = SettingsController(
      settings: draft, setup: setup, extraCaptureProtection: false, initialTab: "answers")
    controller.window.orderFrontRegardless()
    defer {
      controller.window.close()
      controller.shutdown()
    }
    try await waitWeb(controller.web, "return document.querySelector('#web-search')?.dataset.state === 'checked'")
    let script = """
      const find = selector => document.querySelector(selector);
      const tab = label => [...document.querySelectorAll('[aria-label="Provider"] [role="tab"]')]
        .find(button => button.textContent.trim() === label);
      const api = tab('Your own API'), codex = tab('Codex subscription');
      const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
      const setInput = (input, value) => {
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, value);
        input.dispatchEvent(new Event('input', {bubbles: true}));
      };
      async function mounted(selector) {
        const deadline = performance.now() + 3000;
        while (!find(selector)) {
          if (performance.now() > deadline) throw Error('Missing ' + selector);
          await delay(10);
        }
      }

      let lastSentSeq = 0, lastAppliedSeq = 0;
      const handler = webkit.messageHandlers.slipglassSettings;
      const origPost = handler.postMessage.bind(handler);
      handler.postMessage = message => {
        if (message && typeof message.seq === 'number' && message.seq > lastSentSeq) lastSentSeq = message.seq;
        return origPost(message);
      };
      const origSetState = window.slipglassSettings.setState;
      window.slipglassSettings.setState = state => {
        if (state && typeof state.appliedSeq === 'number' && state.appliedSeq > lastAppliedSeq)
          lastAppliedSeq = state.appliedSeq;
        return origSetState(state);
      };
      async function settled() {
        const target = lastSentSeq;
        const deadline = performance.now() + 3000;
        while (lastAppliedSeq < target) {
          if (performance.now() > deadline) throw Error('Unacknowledged seq ' + target + ' (got ' + lastAppliedSeq + ')');
          await delay(10);
        }
        await Promise.resolve();
      }

      // Observe the parent document because switching providers replaces both sets of controls.
      let unchecked = false, transitions = 0, keyFlashed = false, watchKey = true, watchBounce = false, bounced = false;
      const saved = () => find('#api-key')?.placeholder === 'Saved in Keychain'
        && find('[aria-label="Delete key"]')?.disabled === false;
      const unsaved = () => find('#api-key')?.placeholder === 'Enter key'
        && find('[aria-label="Delete key"]')?.disabled === true;
      const observer = new MutationObserver(records => {
        if (find('#web-search')?.dataset.state === 'unchecked') unchecked = true;
        if (watchKey && find('#api-key') && !saved()) keyFlashed = true;
        if (watchBounce && find('#web-search')) bounced = true;
        for (const {target, attributeName, oldValue} of records) {
          if (target.id === 'web-search' && oldValue === 'unchecked') unchecked = true;
          if (watchKey && target.id === 'api-key' && oldValue === 'Enter key') keyFlashed = true;
          if (watchKey && target.matches('[aria-label="Delete key"]') && attributeName === 'disabled'
              && oldValue !== null) keyFlashed = true;
          if (watchBounce && target === codex && oldValue === 'active') bounced = true;
        }
      });
      observer.observe(document.body, { subtree: true, childList: true, attributeOldValue: true,
        attributeFilter: ['data-state', 'placeholder', 'disabled'] });
      document.addEventListener('transitionrun', event => {
        if (event.target.closest('#web-search')) transitions++;
      }, true);

      try {
        api.click();
        await mounted('#api-base');
        const keyReady = saved();
        await settled();
        codex.click();
        await mounted('#web-search');
        await settled();
        await delay(40);
        const checked = find('#web-search')?.dataset.state === 'checked' && !unchecked;
        const still = transitions === 0;

        // Flush each React click in a microtask, without yielding to WebKit's native replies.
        api.click();
        await Promise.resolve();
        const firstAPI = !!find('#api-base');
        setInput(find('#api-model'), 'qa-model');
        codex.click();
        await Promise.resolve();
        const middleCodex = !!find('#web-search');
        api.click();
        await Promise.resolve();
        const remountedText = find('#api-model')?.value;
        // Drain observer records for our own clicks before waiting for Swift's final seq acknowledgement.
        observer.takeRecords();
        watchBounce = true;
        await settled();
        await delay(30);
        const stable = firstAPI && middleCodex && !bounced && !!find('#api-base')
          && api.getAttribute('aria-selected') === 'true' && lastAppliedSeq >= lastSentSeq && lastSentSeq > 0;
        const text = remountedText === 'qa-model' && find('#api-model')?.value === 'qa-model';
        const key = keyReady && !keyFlashed && saved();
        watchBounce = false;
        watchKey = false;

        // Base URL edits: warm v2 so both v1 and v2 are known saved, then edit v1 -> v (unsaved) -> v2
        // and switch providers rapidly before Swift confirms the intermediate /v reply.
        setInput(find('#api-base'), 'https://example.org/v2');
        await settled();
        const v2Saved = saved();
        setInput(find('#api-base'), 'https://example.org/v1');
        await settled();
        let baseKeyFlashed = false;
        const baseObserver = new MutationObserver(() => {
          if (find('#api-base')?.value === 'https://example.org/v2' && !saved()) baseKeyFlashed = true;
        });
        baseObserver.observe(document.body, { subtree: true, childList: true,
          attributeFilter: ['placeholder', 'disabled'] });
        setInput(find('#api-base'), 'https://example.org/v');
        await Promise.resolve();
        setInput(find('#api-base'), 'https://example.org/v2');
        await Promise.resolve();
        codex.click();
        await Promise.resolve();
        api.click();
        await Promise.resolve();
        const immediateV2 = find('#api-base')?.value === 'https://example.org/v2' && saved();
        await settled();
        await delay(30);
        baseObserver.disconnect();
        const finalV2 = find('#api-base')?.value === 'https://example.org/v2' && saved();

        // Switching to an unseen endpoint with no saved key must not borrow the previous endpoint's key state.
        setInput(find('#api-base'), 'https://example.org/v3');
        await Promise.resolve();
        const immediateV3Unsaved = unsaved();
        await settled();
        const finalV3Unsaved = unsaved();

        return {
          checked,
          still,
          text,
          key: key && v2Saved,
          stable,
          baseKey: immediateV2 && finalV2 && !baseKeyFlashed && immediateV3Unsaved && finalV3Unsaved
        };
      } finally {
        observer.disconnect();
        handler.postMessage = origPost;
        window.slipglassSettings.setState = origSetState;
      }
      """
    let result: [String: Bool] = try await withCheckedThrowingContinuation { continuation in
      controller.web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
        continuation.resume(with: result.map { $0 as? [String: Bool] ?? [:] })
      }
    }
    try check(result["checked"] == true, "Web search stays checked across provider switches")
    try check(result["still"] == true, "Web search switch and thumb never animate on remount")
    try check(result["key"] == true, "API key and Delete button show saved state from first mount")
    try check(result["text"] == true, "typing before a provider switch survives the field remount")
    try check(result["stable"] == true, "rapid API, Codex, API switches never bounce back to Codex")
    try check(result["baseKey"] == true, "API key status tracks each Base URL without flashing across rapid edits")
  }

  func runSetupChecks() {
    precondition(Bundle.main.bundleIdentifier == "com.greatlove.slipglass.qa.setup")
    let expectedVersion =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.4"
    let directory = Bundle.main.bundleURL.deletingLastPathComponent()
    UserDefaults.standard.removePersistentDomain(forName: "com.greatlove.slipglass.qa.setup")
    settings = Settings()
    Task { @MainActor in
      var report = ""
      defer {
        try? Data(report.utf8).write(to: directory.appendingPathComponent("report"))
        RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
      }
      do {
        func check(_ condition: Bool, _ title: String) throws {
          report += (condition ? "PASS " : "FAIL ") + title + "\n"
          if !condition { throw CocoaError(.coderInvalidValue) }
        }
        if CommandLine.arguments.contains("--chat") {
          setup.checkAccess = { true }
          registerShortcuts()
          var options = Settings()
          options.api = true
          apply(options)
          clipboard = NSPasteboard.withUniqueName()
          defer { clipboard.releaseGlobally() }
          preferences()
          guard let editor = prefs, let settingsWeb = settingsController?.web else {
            throw CocoaError(.coderInvalidValue)
          }
          try await waitWeb(settingsWeb, "return !!document.querySelector('[data-testid=\"settings-body\"]')")
          try await export(editor, "setup")
          try await waitWeb(settingsWeb, """
            return await webkit.messageHandlers.slipglassSettings.postMessage({type:'setTab',tab:'shortcuts'});
            """)
          try await waitWeb(settingsWeb, "return !!document.querySelector('[data-recorder=askRegion]')")
          try await export(editor, "page-shortcuts")
          for name in [KeyboardShortcuts.Name.collectPage, .askRegion] {
            guard let id = setup.shortcuts.eventID(for: name) else { throw CocoaError(.coderInvalidValue) }
            try dispatchPress(id)
            try check(setup.tested == name && !busy && !collecting && regionPicker == nil,
              "new shortcut tests in Settings never capture")
          }
          var savedInstructions: String?
          settingsController?.onSave = { options, _, _, _ in savedInstructions = options.instructions }
          try await waitWeb(settingsWeb, """
            return await webkit.messageHandlers.slipglassSettings.postMessage({type:'setTab',tab:'answers'});
            """)
          try await waitWeb(settingsWeb, "return !!document.querySelector('#instructions')")
          try check(editor.makeFirstResponder(settingsWeb), "Settings WebKit can take focus")
          try await waitWeb(settingsWeb, """
            const field = document.querySelector('#instructions');
            field.focus();
            Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(field, 'Example');
            field.dispatchEvent(new Event('input', {bubbles:true}));
            return true;
            """)
          for key in ["a", "ф"] {
            try await waitWeb(settingsWeb, """
              const field = document.querySelector('#instructions');
              field.focus();
              field.setSelectionRange(2,2);
              return document.activeElement === field && field.value === 'Example';
              """)
            try check(try editShortcut(editor, key, code: 0), "Settings accepts Command \(key)")
            try await waitWeb(settingsWeb, """
              const field = document.querySelector('#instructions');
              return field.selectionStart === 0 && field.selectionEnd === field.value.length;
              """)
            try check(true, "Command \(key) selects all instructions in WebKit")
          }
          try await waitWeb(settingsWeb, """
            document.querySelector('[data-testid=save]').click();
            return true;
            """)
          let deadline = ContinuousClock.now + .seconds(5)
          while savedInstructions == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
          }
          try check(savedInstructions == "Example", "Settings Save delivers edited instructions to Swift")
          editor.close()
          panel.present()
          let config = URLSessionConfiguration.ephemeral
          config.protocolClasses = [ReplyFixture.self]
          let session = URLSession(configuration: config)
          defer { session.invalidateAndCancel() }
          defer { clearChat() }
          try await checkResearchFeatures(session: session, check: check)
          try check(true, "complete")
          return
        }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
          UInt32(kVK_ANSI_A), UInt32(optionKey), EventHotKeyID(signature: 0x534c_5047, id: 1),
          GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
        try check(status == noErr, "reserve Option A")
        observeZoom()
        registerShortcuts()
        try check(setup.labels[.askScreen] != nil, "load screen shortcut")
        try check(
          setup.shortcuts.eventID(for: .askScreen) == nil, "initial conflict blocks registration")
        preferences()
        try check(setup.shortcuts.eventID(for: .askScreen) == nil, "conflict persists after retry")
        guard let editor = prefs else { throw CocoaError(.coderInvalidValue) }
        try check(setup.unavailable.contains(.askScreen), "report unavailable shortcut")
        try check(
          item?.menu?.items.first?.title.contains("⌥") == false,
          "menu does not promise a broken shortcut")
        editor.appearance = NSAppearance(named: .aqua)
        if let settingsWeb = settingsController?.web {
          try await waitWeb(settingsWeb, "return !!document.querySelector('[data-testid=\"settings-body\"]')")
        }
        try await export(editor, "conflict")
        try check(
          editor.sharingType == .none
            && (editor.contentView as? CaptureShield)?.layer?.mask == nil,
          "settings window defaults to sharingType.none without video mask")
        try await CaptureCheck().verifySharingNone(editor)
        try check(true, "settings excluded from live capture via sharingType.none with control")
        setup.replace(.askScreen)
        try check(setup.shortcuts.eventID(for: .askScreen) != nil, "alternate shortcut")
        if let ref { UnregisterEventHotKey(ref) }
        KeyboardShortcuts.reset(.askScreen)
        setup.retry()
        try check(setup.unavailable.isEmpty, "recover original shortcut")
        try check(
          setup.duplicate(.init(.a, modifiers: [.option]), for: .askCall),
          "reject duplicate assignment")
        editor.appearance = NSAppearance(named: .aqua)
        await Task.yield()
        try await export(editor, "setup")
        editor.appearance = NSAppearance(named: .darkAqua)
        await Task.yield()
        try await export(editor, "setup-dark")
        editor.appearance = NSAppearance(named: .aqua)
        @MainActor func press(_ name: KeyboardShortcuts.Name) throws {
          guard let id = setup.shortcuts.eventID(for: name) else {
            throw CocoaError(.coderInvalidValue)
          }
          try dispatchPress(id)
        }
        try press(.toggleAnswer)
        try check(
          panel.isVisible && editor.isVisible && !busy, "Option Z opens the panel even during setup"
        )
        try press(.toggleAnswer)
        try check(!panel.isVisible && editor.isVisible, "Option Z hides only the answer")
        try press(.askScreen)
        try check(setup.tested == .askScreen && !busy, "Carbon key-down receipt tests shortcut without starting capture")
        await Task.yield()
        try await export(editor, "keys")
        var settingsDraft = Settings()
        try check(settingsDraft.effort == .low && !settingsDraft.searchEnabled,
          "existing settings default to Low and no web access")
        settingsDraft.codexEffort = .high
        settingsDraft.webSearch = true
        let answersPreview = SettingsController(
          settings: settingsDraft, setup: setup, extraCaptureProtection: false, initialTab: "answers")
        answersPreview.window.appearance = NSAppearance(named: .aqua)
        answersPreview.window.orderFrontRegardless()
        try await waitWeb(answersPreview.web, "return !!document.querySelector('#codex-model')")
        try await export(answersPreview.window, "answers")
        answersPreview.window.appearance = NSAppearance(named: .darkAqua)
        await Task.yield()
        try await export(answersPreview.window, "answers-dark")
        answersPreview.window.close()
        answersPreview.shutdown()
        try await checkProviderSwitches(check: check)

        var apiDraft = settingsDraft
        apiDraft.api = true
        apiDraft.base = "https://openrouter.ai/api/v1"
        apiDraft.apiModel = "provider/model"
        let apiPreview = SettingsController(
          settings: apiDraft, setup: setup, extraCaptureProtection: false, initialTab: "answers")
        apiPreview.window.appearance = NSAppearance(named: .aqua)
        apiPreview.window.orderFrontRegardless()
        try await waitWeb(apiPreview.web, "return !!document.querySelector('#api-base')")
        try await export(apiPreview.window, "api-settings")
        apiPreview.window.close()
        apiPreview.shutdown()

        let course = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
          "Calculus")
        let course2 = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
          "Physics")
        try FileManager.default.createDirectory(at: course, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: course2, withIntermediateDirectories: false)
        try Data("Synthetic calculus material".utf8).write(
          to: course.appendingPathComponent("Notes.md"))
        try Data("Synthetic physics formulas".utf8).write(
          to: course2.appendingPathComponent("Mechanics.md"))
        var courseDraft = settingsDraft
        let calculusFolder = try Settings.CourseFolder(course)
        let physicsFolder = try Settings.CourseFolder(course2)
        courseDraft.researchFolders = [calculusFolder, physicsFolder]
        courseIndex.syncConfiguredFolders(courseDraft.researchFolders)
        let deadlinePreindex = ContinuousClock.now + .seconds(10)
        while courseIndex.instantPreindexed(for: courseDraft.researchFolders) == nil {
          try check(ContinuousClock.now < deadlinePreindex, "background pre-indexing completes")
          try await Task.sleep(for: .milliseconds(25))
        }
        let coursePreview = SettingsController(
          settings: courseDraft, setup: setup, extraCaptureProtection: false, initialTab: "research",
          indexManager: courseIndex)
        coursePreview.window.appearance = NSAppearance(named: .aqua)
        coursePreview.window.orderFrontRegardless()
        try await waitWeb(
          coursePreview.web,
          "return document.querySelectorAll('[data-testid=\"course-folder-item\"]').length === 2")
        try await export(coursePreview.window, "research-settings")
        coursePreview.window.close()
        coursePreview.shutdown()
        let reloaded = try JSONDecoder().decode(
          Settings.self, from: JSONEncoder().encode(courseDraft))
        try check(reloaded.researchFolders.count == 2, "multi-folder settings round-trip")
        // Verify legacy single-folder JSON still migrates cleanly into researchFolders.
        let legacyJSON = try JSONSerialization.data(withJSONObject: [
          "researchFolder": try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(calculusFolder)),
          "source": "us.zoom.xos",
        ])
        let migrated = try JSONDecoder().decode(Settings.self, from: legacyJSON)
        try check(
          migrated.researchFolders.count == 1 && migrated.researchFolders[0].name == "Calculus",
          "legacy single researchFolder migrates to researchFolders")
        try check(
          migrated.source == "us.zoom.xos" && migrated.call == "Zoom",
          "legacy saved app audio source is preserved without silently widening capture")
        let emptySourceJSON = try JSONSerialization.data(withJSONObject: ["api": false])
        let defaulted = try JSONDecoder().decode(Settings.self, from: emptySourceJSON)
        try check(
          defaulted.source == CallAudio.systemSource && defaulted.call == "System audio",
          "settings without saved audio source default to All system audio")
        var telegramDraft = Settings()
        telegramDraft.source = "ru.keepcoder.Telegram"
        telegramDraft.sourceName = "Telegram"
        let decodedTelegram = try JSONDecoder().decode(
          Settings.self, from: JSONEncoder().encode(telegramDraft))
        try check(
          decodedTelegram.source == "ru.keepcoder.Telegram" && decodedTelegram.call == "Telegram",
          "v2 specific app audio source persists across round-trip")
        let menuTitles = item?.menu?.items.map(\.title) ?? []
        try check(
          !menuTitles.contains(where: {
            $0.contains("Slipglass \(expectedVersion)") || $0 == "Reconnect Shortcuts"
              || $0.hasPrefix("Received ") || $0 == "No shortcuts pressed yet"
          }),
          "menu bar omits version line and shortcut diagnostics")

        // Verify Onboarding UI, upfront Screen + Microphone permissions, version, and relaunch flag.
        var mockScreen = false
        var mockProbeResult = true
        var probeCallCount = 0
        var mockMic: SetupStatus.MicAccess = .notDetermined
        var openedScreenPrefs = false
        var relaunched = false
        let savedCheckAccess = setup.checkAccess
        let savedPromptAccess = setup.promptForAccess
        let savedOpenScreen = setup.openScreenSettings
        let savedProbeCapture = setup.probeCaptureAccess
        let savedCheckMic = setup.checkMicStatus
        let savedReqMic = setup.requestMicAccess
        let savedRelaunch = relaunchHandler
        setup.checkAccess = { mockScreen }
        setup.promptForAccess = {}
        setup.openScreenSettings = { openedScreenPrefs = true }
        setup.probeCaptureAccess = {
          probeCallCount += 1
          return mockProbeResult
        }
        setup.checkMicStatus = { mockMic }
        setup.requestMicAccess = { completion in
          mockMic = .allowed
          completion(true)
        }
        relaunchHandler = { relaunched = true }
        setup.requested = false
        setup.screenCaptureStatus = .idle
        UserDefaults.standard.removeObject(forKey: Self.onboardingCompletedKey)
        UserDefaults.standard.removeObject(forKey: Self.reopenAfterPermissionKey)
        prefs?.close()
        openSettingsWindow(mode: "onboarding", initialTab: "overview", forceActivate: false)
        guard let onboardingWin = prefs, let onboardingWeb = settingsController?.web else {
          throw CocoaError(.coderInvalidValue)
        }
        try await waitWeb(
          onboardingWeb,
          """
          return !!document.querySelector('[data-testid="onboarding"]')
            && (document.querySelector('[data-testid="app-version"]')?.textContent ?? '').includes('\(expectedVersion)')
            && !!document.querySelector('[data-testid="screen-access"]')
            && !!document.querySelector('[data-testid="mic-access"]');
          """)
        onboardingWin.appearance = NSAppearance(named: .aqua)
        await Task.yield()
        try await export(onboardingWin, "onboarding")
        onboardingWin.appearance = NSAppearance(named: .darkAqua)
        await Task.yield()
        try await export(onboardingWin, "onboarding-dark")
        onboardingWin.appearance = NSAppearance(named: .aqua)
        try await waitWeb(
          onboardingWeb,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'requestScreenAccess'});")
        try check(
          setup.requested
            && UserDefaults.standard.string(forKey: Self.reopenAfterPermissionKey) == "onboarding",
          "onboarding screen request records relaunch target")
        try await waitWeb(
          onboardingWeb,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'requestScreenAccess'});")
        try check(openedScreenPrefs, "second screen request opens System Settings")
        try await waitWeb(
          onboardingWeb,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'relaunchApp'});")
        try check(
          relaunched
            && UserDefaults.standard.string(forKey: Self.reopenAfterPermissionKey) == "onboarding",
          "restart button preserves onboarding relaunch target")
        let frontBeforeMic = settingsController?.bringToFrontCount ?? 0
        try await waitWeb(
          onboardingWeb,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'requestMicAccess'});")
        try await waitWeb(
          onboardingWeb,
          "return (document.querySelector('[data-testid=\"mic-access\"]')?.textContent ?? '').includes('Allowed');")
        try check(
          setup.micStatus == .allowed
            && (settingsController?.bringToFrontCount ?? 0) > frontBeforeMic,
          "onboarding microphone request grants access live and restores window focus")
        // With Screen still missing, onboarding stays on step 1.
        try await waitWeb(
          onboardingWeb,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('1 of 2');")
        // Simulate post-relaunch onboarding: Screen TCC enabled, macOS 15 direct-capture probe runs automatically.
        onboardingWin.close()
        mockScreen = true
        mockProbeResult = false
        probeCallCount = 0
        mockMic = .notDetermined
        setup.screenCaptureStatus = .idle
        openSettingsWindow(
          mode: "onboarding", initialTab: "overview", forceActivate: false,
          probeScreenCapture: true)
        guard let onboardingWin2 = prefs, let onboardingCtrl2 = settingsController else {
          throw CocoaError(.coderInvalidValue)
        }
        onboardingCtrl2.onboardingAutoAdvanceDelayMs = 80
        onboardingCtrl2.screenCaptureProbeDelayMs = 20
        let onboardingWeb2 = onboardingCtrl2.web
        let frontBeforeDeclinedProbe = onboardingCtrl2.bringToFrontCount
        // When user declines the macOS 15 direct-capture prompt (Open System Settings), show Confirm Access without stealing focus.
        try await waitWeb(
          onboardingWeb2,
          "return (document.querySelector('[data-testid=\"screen-access\"]')?.textContent ?? '').includes('Confirm Access');")
        try check(
          probeCallCount == 1 && setup.screenCaptureStatus == .needsConfirmation
            && onboardingCtrl2.bringToFrontCount == frontBeforeDeclinedProbe,
          "declined ScreenCaptureKit probe shows Confirm Access without stealing System Settings focus")
        // Reopening the existing onboarding window after decline must not auto-reprompt.
        openSettingsWindow(
          mode: "onboarding", initialTab: "overview", onboardingStep: "permissions",
          forceActivate: false, probeScreenCapture: true)
        try await Task.sleep(for: .milliseconds(80))
        try check(
          probeCallCount == 1 && setup.screenCaptureStatus == .needsConfirmation,
          "reopening existing onboarding window after decline does not auto-reprompt")
        // Clicking Confirm Access retries the probe; when allowed, it restores focus and marks Screen Allowed.
        mockProbeResult = true
        try await waitWeb(
          onboardingWeb2,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'requestScreenAccess'});")
        try await waitWeb(
          onboardingWeb2,
          "return (document.querySelector('[data-testid=\"screen-access\"]')?.textContent ?? '').includes('Allowed');")
        try check(
          probeCallCount == 2 && setup.screenCaptureStatus == .verified
            && onboardingCtrl2.bringToFrontCount > frontBeforeDeclinedProbe,
          "Confirm Access verifies direct screen capture and restores window focus")
        // Now granting Microphone completes onboarding permissions and auto-advances to step 2.
        let frontBeforeFinalMic = onboardingCtrl2.bringToFrontCount
        try await waitWeb(
          onboardingWeb2,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'requestMicAccess'});")
        try await waitWeb(
          onboardingWeb2,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('2 of 2');")
        try check(
          onboardingWin2.isVisible && onboardingCtrl2.bringToFrontCount > frontBeforeFinalMic,
          "granting final microphone permission keeps onboarding in front and advances to step 2")
        // Clicking Back to step 1 when both permissions are already verified must stay on step 1.
        try await waitWeb(
          onboardingWeb2,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'setOnboardingStep',step:'permissions'});")
        try await Task.sleep(for: .milliseconds(160))
        try await waitWeb(
          onboardingWeb2,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('1 of 2');")
        try check(true, "going back to permissions step does not auto-bounce to step 2")
        // Reopening existing onboarding window with onboardingStep: provider switches straight to step 2.
        openSettingsWindow(
          mode: "onboarding", initialTab: "overview", onboardingStep: "provider",
          forceActivate: false)
        try await waitWeb(
          onboardingWeb2,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('2 of 2');")
        try check(true, "reopening existing onboarding window honors requested provider step")
        // Reopening onboarding from settings mode switches back to onboarding step 2.
        try await waitWeb(
          onboardingWeb2,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'openFullSettings'});")
        try await waitWeb(onboardingWeb2, "return !document.querySelector('[data-testid=\"onboarding\"]');")
        openSettingsWindow(
          mode: "onboarding", initialTab: "overview", onboardingStep: "provider",
          forceActivate: false)
        try await waitWeb(
          onboardingWeb2,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('2 of 2');")
        try check(true, "reopening onboarding while in settings mode switches back to onboarding")
        // Post-relaunch when Mic is already allowed and Screen TCC is granted: auto-probe verifies ScreenCaptureKit and advances straight to step 2.
        onboardingWin2.close()
        setup.screenCaptureStatus = .idle
        mockScreen = true
        mockMic = .allowed
        mockProbeResult = true
        let probesBeforeAutoAdvance = probeCallCount
        openSettingsWindow(
          mode: "onboarding", initialTab: "overview", forceActivate: false,
          probeScreenCapture: true)
        guard let onboardingWinAuto = prefs, let onboardingCtrlAuto = settingsController else {
          throw CocoaError(.coderInvalidValue)
        }
        onboardingCtrlAuto.onboardingAutoAdvanceDelayMs = 40
        onboardingCtrlAuto.screenCaptureProbeDelayMs = 20
        try await waitWeb(
          onboardingCtrlAuto.web,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('2 of 2');")
        try check(
          probeCallCount == probesBeforeAutoAdvance + 1 && setup.screenCaptureStatus == .verified,
          "post-relaunch ScreenCaptureKit auto-probe advances straight to step 2 when mic is already allowed")
        // Polling a System Settings permission grant updates step 2 without stealing focus.
        onboardingWinAuto.close()
        mockScreen = true
        mockMic = .denied
        openSettingsWindow(mode: "onboarding", initialTab: "overview", forceActivate: false)
        guard let onboardingWinPoll = prefs, let onboardingCtrlPoll = settingsController else {
          throw CocoaError(.coderInvalidValue)
        }
        onboardingCtrlPoll.onboardingAutoAdvanceDelayMs = 40
        let onboardingWebPoll = onboardingCtrlPoll.web
        try await waitWeb(
          onboardingWebPoll,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('1 of 2');")
        let frontBeforePollGrant = onboardingCtrlPoll.bringToFrontCount
        mockMic = .allowed
        try await waitWeb(
          onboardingWebPoll,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('2 of 2');")
        try check(
          onboardingCtrlPoll.bringToFrontCount == frontBeforePollGrant,
          "permission poll advances to step 2 without stealing focus from System Settings")
        // Opening onboarding when both permissions are already verified starts directly on step 2.
        onboardingWinPoll.close()
        openSettingsWindow(
          mode: "onboarding", initialTab: "overview", onboardingStep: "provider",
          forceActivate: false)
        guard let onboardingWeb3 = settingsController?.web else {
          throw CocoaError(.coderInvalidValue)
        }
        try await waitWeb(
          onboardingWeb3,
          "return (document.querySelector('[data-testid=\"onboarding-step\"]')?.textContent ?? '').includes('2 of 2');")
        if let step2Win = prefs {
          step2Win.appearance = NSAppearance(named: .aqua)
          await Task.yield()
          try await export(step2Win, "onboarding-step2")
          step2Win.appearance = NSAppearance(named: .darkAqua)
          await Task.yield()
          try await export(step2Win, "onboarding-step2-dark")
          step2Win.appearance = NSAppearance(named: .aqua)
        }
        try await waitWeb(
          onboardingWeb3,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'updateDraft',patch:{api:true,base:'https://example.org/v1',apiModel:'fixture'}});")
        try await waitWeb(
          onboardingWeb3,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'completeOnboarding',apiKeyInput:'fixture'});")
        try check(
          UserDefaults.standard.bool(forKey: Self.onboardingCompletedKey)
            && UserDefaults.standard.string(forKey: Self.reopenAfterPermissionKey) == nil
            && prefs == nil && panel.isVisible,
          "completing onboarding saves settings, marks done, and opens panel")
        panel.orderOut(nil)

        // Verify Settings mode displays version, mic row, updates row, gentle reminders, and deferral rules.
        mockScreen = false
        mockMic = .denied
        setup.requestMicAccess = { completion in completion(false) }
        try await checkGentleUpdates(
          expectedVersion: expectedVersion,
          setMockScreen: { mockScreen = $0 },
          setMockMic: { mockMic = $0 },
          export: export,
          check: check)
        preferences()
        guard let settingsWin2 = prefs, let settingsCtrl2 = settingsController else {
          throw CocoaError(.coderInvalidValue)
        }
        let settingsWeb2 = settingsCtrl2.web
        let frontBeforeDeniedMic = settingsCtrl2.bringToFrontCount
        try await waitWeb(
          settingsWeb2,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'requestMicAccess'});")
        try check(
          UserDefaults.standard.string(forKey: Self.reopenAfterPermissionKey) == "overview"
            && settingsCtrl2.bringToFrontCount == frontBeforeDeniedMic,
          "denied mic settings request records overview relaunch target without stealing System Settings focus")
        try await waitWeb(
          settingsWeb2,
          "return await webkit.messageHandlers.slipglassSettings.postMessage({type:'setTab',tab:'sharing'});")
        try await waitWeb(
          settingsWeb2,
          "return (document.querySelector('[data-testid=\"call-source\"]')?.textContent ?? '').includes('All system audio');")
        try check(true, "Settings Sharing tab defaults Call audio to All system audio")
        settingsWin2.close()
        setup.checkAccess = savedCheckAccess
        setup.promptForAccess = savedPromptAccess
        setup.openScreenSettings = savedOpenScreen
        setup.probeCaptureAccess = savedProbeCapture
        setup.checkMicStatus = savedCheckMic
        setup.requestMicAccess = savedReqMic
        relaunchHandler = savedRelaunch
        setup.requested = false
        setup.screenCaptureStatus = .idle
        setup.refreshAccess()
        UserDefaults.standard.removeObject(forKey: Self.reopenAfterPermissionKey)
        try? Credentials.delete("https://example.org/v1")
        // Opening Research with pre-indexed folders must be ready IMMEDIATELY on frame 0 (no re-indexing!).
        let instantStudy = Research(
          settings: reloaded, anchor: -1, snapshot: .text(""), subject: "",
          shortcuts: setup.shortcuts, indexManager: courseIndex)
        try check(
          !instantStudy.running && instantStudy.state.phase == "ready"
            && instantStudy.state.folders.count == 2
            && instantStudy.state.count.contains("2 files"),
          "pre-indexed multi-folder opens immediately without re-indexing")
        instantStudy.setDefaultFolders([])
        try check(
          instantStudy.state.folder.isEmpty && instantStudy.state.folders.isEmpty,
          "changing the default updates empty Research")
        instantStudy.load(course)
        instantStudy.setDefaultFolders([])
        try check(instantStudy.state.folder == "Calculus", "explicit folder survives default changes")
        instantStudy.shutdown()
        // Deleting all files after pre-indexing must block Research once freshness check runs.
        try FileManager.default.removeItem(at: course.appendingPathComponent("Notes.md"))
        try FileManager.default.removeItem(at: course2.appendingPathComponent("Mechanics.md"))
        let emptiedStudy = Research(
          settings: reloaded, anchor: -1, snapshot: .text(""), subject: "",
          shortcuts: setup.shortcuts, indexManager: courseIndex)
        let deadlineEmptied = ContinuousClock.now + .seconds(5)
        while emptiedStudy.state.phase != "blocked" {
          try check(
            ContinuousClock.now < deadlineEmptied,
            "emptied pre-indexed folders transition Research to blocked")
          try await Task.sleep(for: .milliseconds(25))
        }
        try check(!emptiedStudy.state.web, "emptied folders disable web while blocked")
        emptiedStudy.shutdown()
        courseIndex.syncConfiguredFolders([])
        try FileManager.default.removeItem(at: course)
        try FileManager.default.removeItem(at: course2)
        let missing = Research(
          settings: reloaded, anchor: -1, snapshot: .text(""), subject: "",
          shortcuts: setup.shortcuts, indexManager: courseIndex)
        try check(
          missing.state.phase == "blocked" && !missing.state.web,
          "missing folders block research")
        missing.shutdown()
        // Verify native drag region hit-testing respects regions, excluded controls, and open overlays.
        panelBridge.web.updateDragRegions(
          regions: [CGRect(x: 0, y: 0, width: 420, height: 46)],
          excluded: [CGRect(x: 380, y: 8, width: 32, height: 32)],
          overlayOpen: false)
        let webHeight = panelBridge.web.bounds.height
        let headerWindowPoint = panelBridge.web.convert(
          NSPoint(x: 180, y: panelBridge.web.isFlipped ? 20 : webHeight - 20), to: nil)
        let buttonWindowPoint = panelBridge.web.convert(
          NSPoint(x: 396, y: panelBridge.web.isFlipped ? 20 : webHeight - 20), to: nil)
        try check(
          panelBridge.web.isPointInNativeDragRegion(headerWindowPoint)
            && !panelBridge.web.isPointInNativeDragRegion(buttonWindowPoint),
          "native drag hit-test matches header drag area and excludes interactive controls")
        panelBridge.web.updateDragRegions(
          regions: [CGRect(x: 0, y: 0, width: 420, height: 46)],
          excluded: [],
          overlayOpen: true)
        try check(
          !panelBridge.web.isPointInNativeDragRegion(headerWindowPoint),
          "native drag pauses while a menu or dialog overlay is open")
        panelBridge.web.clearDragRegions()
        settingsDraft.instructions = "Synthetic persistence check"
        var savedBeforePrompt = false
        setup.checkAccess = { false }
        setup.promptForAccess = { savedBeforePrompt = Settings.load() == settingsDraft }
        try commit(settingsDraft, key: "", requestAccess: true)
        try check(savedBeforePrompt, "settings persisted before permission prompt")
        try check(Settings.load()?.effort == .high && Settings.load()?.searchEnabled == true,
          "reasoning and search persist together")
        try check(prefs?.isVisible == true, "denied access keeps recovery visible")
        screen()
        voice()
        try check(!busy && prefs?.isVisible == true, "menu commands preserve setup drafts")
        try commit(settingsDraft, key: "", requestAccess: false)
        try check(Settings.load() == settingsDraft, "save without permission round trips")
        try check(
          prefs == nil && setup.shortcuts.eventID(for: .askScreen) != nil,
          "registration survives saving")

        try press(.askScreen)
        try check(prefs?.isVisible == true && !busy, "missing access opens setup without capture")
        prefs?.close()
        voice()
        try check(prefs?.isVisible == true && !busy, "missing access blocks recording")
        // Exercise the permitted path without screen pixels, Keychain or a provider.
        setup.checkAccess = { true }
        capture = { _ in throw CocoaError(.userCancelled) }
        apply(Settings(api: true))
        draft = "Unsent"
        try press(.askScreen)
        try check(
          panel.isVisible && busy && prefs == nil, "screen shortcut immediately shows the panel")
        await job?.value
        try check(panel.isVisible && problem != nil, "capture errors stay visible")
        cancel()
        panel.setFrameOrigin(NSPoint(x: -100000, y: -100000))
        try press(.toggleAnswer)
        try check(
          panel.isVisible
            && NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }),
          "recover off-screen panel")
        try press(.toggleAnswer)
        try check(!panel.isVisible, "hide panel")
        recording = true
        preferences()
        try check(
          prefs?.isVisible != true && panel.isVisible,
          "recording stays in control of the stop shortcut")
        recording = false
        cancel()
        let center = NotificationCenter.default
        let original = setup.shortcuts.eventID(for: .askScreen)
        center.post(name: NSMenu.didBeginTrackingNotification, object: item?.menu)
        let probe = Process()
        probe.executableURL = Bundle.main.executableURL
        probe.arguments = ["--probe-shortcuts"]
        try probe.run()
        probe.waitUntilExit()
        try check(probe.terminationStatus == 0, "other processes see all three reservations")
        var collision: EventHotKeyRef?
        let collisionStatus = RegisterEventHotKey(
          UInt32(kVK_ANSI_A), UInt32(optionKey),
          EventHotKeyID(signature: 0x534c_5047, id: 2), GetApplicationEventTarget(),
          UInt32(kEventHotKeyExclusive), &collision)
        center.post(name: NSMenu.didEndTrackingNotification, object: item?.menu)
        if let collision { UnregisterEventHotKey(collision) }
        try check(
          collisionStatus == eventHotKeyExistsErr, "menu tracking keeps Option A registered")
        try check(
          original == setup.shortcuts.eventID(for: .askScreen), "menu preserves event identity")
        setup.editShortcut(true)
        try check(setup.shortcuts.eventID(for: .askScreen) == nil, "recorder releases shortcuts")
        setup.editShortcut(false)
        try check(
          setup.unavailable.isEmpty && original != setup.shortcuts.eventID(for: .askScreen),
          "recorder restores shortcuts")
        if let original { try dispatchPress(original) }
        try check(!busy && !panel.isVisible, "stale key ignored")
        try press(.toggleAnswer)
        try check(panel.isVisible, "panel after restoring shortcuts")
        try press(.toggleAnswer)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ReplyFixture.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var reply = 42
        apiProvider = { _ in
          defer { reply += 1 }
          return try HTTPProvider(
            base: "https://example.org/\(reply)", model: "fixture", key: "fixture", session: session
          )
        }
        let recorder = RecorderFixture()
        makeRecorder = { _ in recorder }
        var systemQuick = settings
        systemQuick.source = CallAudio.systemSource
        apply(systemQuick)
        try press(.askCall)
        await job?.value
        try check(
          recording && panel.isVisible && recorder.starts == [CallAudio.systemSource]
            && self.status.hasPrefix("Recording"),
          "Option S records universal system audio by default")
        cancel()
        recorder.starts = []
        recorder.cancellations = 0
        var quick = settings
        quick.source = "us.zoom.xos"
        UserDefaults.standard.set(try JSONEncoder().encode(quick), forKey: "settings")
        apply(quick)
        try press(.askCall)
        await job?.value
        try check(
          recording && panel.isVisible && NSApp.modalWindow == nil
            && recorder.starts == ["us.zoom.xos"] && self.status.hasPrefix("Recording"),
          "first Option S immediately starts Zoom audio with a timer")
        await Task.yield()
        try await export(panel, "recording")
        try press(.askCall)
        try press(.askCall)
        await job?.value
        try check(
          !busy && !recording && recorder.stops == 1 && recorder.starts.count == 1
            && reply == 43 && history.count == 1 && text == "42",
          "second Option S sends once and an extra press during stop is ignored")
        try check(
          history.first?.userText == "42" && showResearch() && research?.state.subject == "42",
          "call audio becomes a text question in both modes")
        endResearch()
        try press(.askCall)
        await job?.value
        try check(recording && recorder.starts.count == 2, "next question starts immediately")
        cancel()
        try check(
          !recording && recorder.cancellations == 1 && recorder.stops == 1 && reply == 43,
          "cancel discards the recording without sending")
        try press(.askCall)
        let connecting = job
        try press(.askCall)
        await connecting?.value
        try check(
          !busy && !recording && recorder.starts.count == 2 && recorder.cancellations == 2
            && reply == 43 && problem != nil,
          "a second press before connection cannot leave capture running")
        let started = AsyncStream<Void>.makeStream()
        var resume: CheckedContinuation<Void, Never>?
        recorder.onStart = {
          await withCheckedContinuation { continuation in
            resume = continuation
            started.continuation.yield()
          }
        }
        try press(.askCall)
        let pending = job
        var signals = started.stream.makeAsyncIterator()
        _ = await signals.next()
        try press(.askCall)
        resume?.resume()
        await pending?.value
        recorder.onStart = nil
        try check(
          !busy && !recording && recorder.cancellations == 3 && recorder.stops == 1 && reply == 43,
          "late audio startup cannot restart or submit after second press")
        try await checkVoiceGestures(recorder, check)
        reply = 43
        let cancellations = recorder.cancellations
        quick.menuIcon = .outsideZoom
        quick.source = "com.hnc.Discord"
        apply(quick)
        try press(.askCall)
        await job?.value
        try press(.toggleAnswer)
        try check(recording && !panel.isVisible && item != nil, "menu shows active recording")
        testZoom = .current
        NSWorkspace.shared.notificationCenter.post(
          name: NSWorkspace.didLaunchApplicationNotification, object: NSWorkspace.shared,
          userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
        try check(
          !recording && item == nil && recorder.cancellations == cancellations + 1 && reply == 43,
          "removing the last recording indicator cancels even with manual Zoom mode")
        testZoom = nil
        quick.menuIcon = .always
        apply(quick)
        reply = 42
        capture = { _ in Data([1, 2]) }
        try press(.askScreen)
        await job?.value
        try check(history.count == 1 && text == "42", "initial screen answer")
        draft = "  "
        submit()
        try check(!busy && history.count == 1, "empty input ignored")
        draft = "What was the first number?"
        try press(.toggleAnswer)
        try press(.toggleAnswer)
        try check(
          draft == "What was the first number?" && history.count == 1,
          "hide keeps draft and conversation")
        panel.makeKeyAndOrderFront(nil)
        await Task.yield()
        panel.contentView?.layoutSubtreeIfNeeded()
        @MainActor func evaluate(_ code: String) async -> Bool {
          await withCheckedContinuation { continuation in
            panelBridge.web.callAsyncJavaScript(code, arguments: [:], in: nil, in: .page) { result in
              continuation.resume(returning: (try? result.get() as? Bool) == true)
            }
          }
        }
        try await waitWeb(panelBridge.web, "return !!document.querySelector('[data-pane=\"quick\"] textarea')")
        try check(panel.makeFirstResponder(panelBridge.web), "composer accepts keyboard focus")
        try check(
          panel.sharingType == .none
            && (panel.contentView as? CaptureShield)?.layer?.mask == nil,
          "panel defaults to sharingType.none without video mask")
        try await CaptureCheck().verifySharingNone(panel)
        try check(true, "answer and focused input excluded from live capture via sharingType.none")
        try check(
          await evaluate(
            """
            const field = document.querySelector('[data-pane="quick"] textarea');
            field.focus();
            Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(field, 'Why?');
            field.dispatchEvent(new Event('input', { bubbles: true }));
            return field.value === 'Why?';
            """), "composer updates draft")
        try await Task.sleep(for: .milliseconds(50))
        try check(draft == "Why?", "composer syncs draft to host")
        try check(
          await evaluate(
            """
            const field = document.querySelector('[data-pane="quick"] textarea');
            field.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
            return true;
            """), "Return triggers submission")
        try await Task.sleep(for: .milliseconds(50))
        await job?.value
        try check(
          history.count == 2 && history.last?.userText == "Why?" && draft.isEmpty,
          "Return submits one follow-up")
        draft = "Continue"
        submit()
        submit()
        await job?.value
        try check(history.count == 3, "double submission blocked")
        draft = "Interrupted"
        submit()
        draft = "Next"
        cancel()
        try check(
          history.count == 3 && draft == "Interrupted Next" && panel.isVisible,
          "cancel restores prior answer and draft")
        clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        let links = await evaluate(
          """
          const div = document.createElement('div');
          window.showAnswer('[Source](https://example.org/p) [Bad](file:///tmp/test) [Unsafe](http://example.org) [Auth](https://a:b@example.org) <a onclick="x()" href="javascript:x()">No</a>', true, div);
          const items = div.querySelectorAll('a');
          return items.length === 1 && items[0].href === 'https://example.org/p'
            && items[0].title === 'example.org' && !div.querySelector('[onclick]');
          """)
        try check(links && PanelBridge.sourceURL(URL(string: "https://example.org")!)
          && !PanelBridge.sourceURL(URL(string: "file:///tmp/test")!)
          && !PanelBridge.sourceURL(URL(string: "https://a:b@example.org")!),
          "only HTTPS source links without credentials can open externally")
        var changed = settings
        changed.codexEffort = .xhigh
        changed.webSearch = true
        apply(changed)
        try check(history.count == 3 && draft == "Interrupted Next" && !settings.searchEnabled,
          "changing reasoning keeps the conversation and custom API stays separate")
        try await waitWeb(panelBridge.web, "return document.querySelectorAll('[data-pane=\"quick\"] .actions .copy').length === 3")
        try check(
          await evaluate(
            """
            const buttons = document.querySelectorAll('[data-pane="quick"] .actions .copy');
            buttons[1].click();
            return true;
            """), "trigger copy via WebKit")
        try await waitWeb(
          panelBridge.web,
          """
          const buttons = document.querySelectorAll('[data-pane="quick"] .actions .copy');
          return buttons[1].getAttribute('aria-label') === 'Copied' && buttons[0].getAttribute('aria-label') === 'Copy answer';
          """)
        try check(
          clipboard.string(forType: .string) == "43",
          "copy only one answer through WebKit")
        let stale = await evaluate(
          """
          return !await webkit.messageHandlers.slipglassPanel.postMessage({type:'quick.messageAction',revision:\(quickRevision - 1),index:0,action:'retry'});
          """)
        try check(stale && !busy, "stale action rejected")
        try check(
          await evaluate(
            """
            document.querySelector('[data-pane="quick"] .retry').click();
            return true;
            """), "trigger retry via WebKit")
        try await Task.sleep(for: .milliseconds(50))
        await job?.value
        try check(
          history.count == 1 && history[0].count == 2 && history[0].selected == 1
            && draft == "Interrupted Next", "retry first answer keeps draft and creates a branch")
        try check(
          act("copy", at: 0) && clipboard.string(forType: .string) == history.first?.answer
            && history.first?.answer != "42", "copy selected variant")
        try await waitWeb(panelBridge.web, "return !!document.querySelector('[data-pane=\"quick\"] .previous:enabled')")
        try check(
          await evaluate(
            """
            document.querySelector('[data-pane="quick"] .previous').click();
            return true;
            """), "click previous version")
        try await Task.sleep(for: .milliseconds(60))
        try check(
          history.count == 3 && history.last?.userText == "Continue",
          "restore original conversation through WebKit")
        try check(
          act("next", at: 0) && history.count == 1 && act("previous", at: 0),
          "switch versions without a request")
        try check(act("retry", at: 1) && !act("retry", at: 2), "block duplicate regeneration")
        let cancelled = job
        cancel()
        await cancelled?.value
        try check(
          !busy && history.count == 3 && history[1].count == 1 && problem == nil,
          "cancel retry leaves transcript unchanged")
        let provider = apiProvider
        apiProvider = { _ in throw AssistantError("Synthetic error") }
        try check(act("retry", at: 1), "start failing retry")
        await job?.value
        try check(
          !busy && problem != nil && history.count == 3 && history[1].count == 1
            && draft == "Interrupted Next", "failed retry preserves answer, continuation and draft")
        apiProvider = provider
        try press(.askScreen)
        await job?.value
        try check(
          history.count == 4 && draft == "Interrupted Next"
            && history.flatMap { $0.question.images }.count == 2,
          "second page keeps context and draft")
        try await checkResearchFeatures(session: session, check: check)
        apiProvider = provider
        clearChat()
        try press(.askScreen)
        await job?.value
        try check(history.count == 1 && draft.isEmpty, "new chat starts a fresh task")
        try await checkSharingAndProtection(press: press, export: export, check: check)
        try await checkLiveCall(press: press, export: export, check: check)
        setup.shortcuts.stop()
        try check(
          SetupStatus.names.allSatisfy { setup.shortcuts.eventID(for: $0) == nil },
          "shutdown releases keys")
        report += "PASS complete\n"
      } catch { report += "FAIL suite\n" }
    }
  }
}

extension Assistant {
  private func checkSharingAndProtection(
    press: @MainActor (KeyboardShortcuts.Name) throws -> Void,
    export: @MainActor (NSWindow, String) async throws -> Void,
    check: (Bool, String) throws -> Void
  ) async throws {
    // Legacy Zoom Mode keys decode safely with extraCaptureProtection off by default.
    let legacySharingJSON = try JSONSerialization.data(withJSONObject: [
      "automaticZoom": true,
      "alwaysCompatible": true,
      "menuIcon": "outsideZoom",
    ])
    let migratedSharing = try JSONDecoder().decode(Settings.self, from: legacySharingJSON)
    try check(
      !migratedSharing.extraCaptureProtection && migratedSharing.menuIcon == .outsideZoom,
      "legacy Zoom Mode settings migrate cleanly to extraCaptureProtection = false")
    let unknownIconJSON = try JSONSerialization.data(withJSONObject: [
      "menuIcon": "unknownFutureMode",
    ])
    let migratedUnknown = try JSONDecoder().decode(Settings.self, from: unknownIconJSON)
    try check(
      migratedUnknown.menuIcon == nil && !migratedUnknown.extraCaptureProtection,
      "unknown menuIcon raw value decodes safely without dropping settings")

    draft = "Synthetic draft"
    panel.present()
    guard let host = panel.contentView as? CaptureShield else {
      throw CocoaError(.coderInvalidValue)
    }
    try check(
      panel.isVisible && panel.sharingType == .none && host.layer?.mask == nil
        && !panel.ignoresMouseEvents,
      "panel defaults to sharingType.none without video mask")

    // Verify Sharing tab UI, toggle round-trip (no false unsaved state), and screenshots.
    let sharingPreview = SettingsController(
      settings: settings, setup: setup, extraCaptureProtection: settings.extraCaptureProtection,
      initialTab: "sharing")
    sharingPreview.window.appearance = NSAppearance(named: .aqua)
    sharingPreview.window.orderFrontRegardless()
    defer {
      sharingPreview.window.close()
      sharingPreview.shutdown()
    }
    try await waitWeb(
      sharingPreview.web,
      "return document.querySelector('#extra-capture-protection')?.dataset.state === 'unchecked'")
    try await export(sharingPreview.window, "sharing")
    sharingPreview.window.appearance = NSAppearance(named: .darkAqua)
    await Task.yield()
    try await export(sharingPreview.window, "sharing-dark")
    sharingPreview.window.appearance = NSAppearance(named: .aqua)
    let toggledOn = await withCheckedContinuation { continuation in
      sharingPreview.web.callAsyncJavaScript(
        """
        const sw = document.querySelector('#extra-capture-protection');
        const delay = ms => new Promise(r => setTimeout(r, ms));
        const noZoomDropdown = !document.querySelector('[data-testid="sharing"]');
        sw.click();
        const deadline = performance.now() + 2000;
        while (sw.dataset.state !== 'checked') {
          if (performance.now() > deadline) return false;
          await delay(10);
        }
        await delay(60);
        return noZoomDropdown && sw.dataset.state === 'checked';
        """, arguments: [:], in: nil, in: .page
      ) { result in
        continuation.resume(returning: (try? result.get() as? Bool) == true)
      }
    }
    try check(
      toggledOn && sharingPreview.hasUnsavedChanges,
      "Sharing tab exposes Extra capture protection switch without Zoom dropdown and marks unsaved when enabled")
    let toggledBackOff = await withCheckedContinuation { continuation in
      sharingPreview.web.callAsyncJavaScript(
        """
        const sw = document.querySelector('#extra-capture-protection');
        const delay = ms => new Promise(r => setTimeout(r, ms));
        sw.click();
        const deadline = performance.now() + 2000;
        while (sw.dataset.state !== 'unchecked') {
          if (performance.now() > deadline) return false;
          await delay(10);
        }
        await delay(60);
        return sw.dataset.state === 'unchecked';
        """, arguments: [:], in: nil, in: .page
      ) { result in
        continuation.resume(returning: (try? result.get() as? Bool) == true)
      }
    }
    try check(
      toggledBackOff && !sharingPreview.hasUnsavedChanges,
      "toggling Extra capture protection back off clears unsaved state cleanly")
    sharingPreview.window.close()
    sharingPreview.shutdown()

    // Menu bar icon policy responds to Zoom without altering panel visibility or mask, and never offers Zoom Mode.
    var displayOptions = settings
    displayOptions.extraCaptureProtection = false
    displayOptions.menuIcon = .outsideZoom
    apply(displayOptions)
    panel.present()
    testZoom = .current
    NSWorkspace.shared.notificationCenter.post(
      name: NSWorkspace.didLaunchApplicationNotification, object: NSWorkspace.shared,
      userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
    try check(
      panel.isVisible && host.layer?.mask == nil && item == nil,
      "Hide during Zoom removes only the menu bar icon when Zoom launches")
    try press(.toggleAnswer)
    try check(!panel.isVisible, "Option Z hides panel without menu bar icon")
    try press(.toggleAnswer)
    try check(panel.isVisible && !panel.ignoresMouseEvents, "hotkeys reopen panel without status item")
    try press(.askCall)
    await job?.value
    try check(
      recording && NSApp.modalWindow == nil && panel.isVisible && item == nil,
      "call recording works inside the panel when menu bar icon is hidden")
    cancel()
    try check(
      !recording && panel.isVisible && draft == "Synthetic draft" && history.count == 1,
      "cancel voice restores a previously visible chat")
    panel.orderOut(nil)
    try press(.toggleAnswer)
    recording = true
    try press(.toggleAnswer)
    try check(!recording && job == nil, "no hidden recording when status item is absent")

    testZoom = nil
    NSWorkspace.shared.notificationCenter.post(
      name: NSWorkspace.didTerminateApplicationNotification, object: NSWorkspace.shared,
      userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
    try check(
      host.layer?.mask == nil && item?.menu != nil,
      "closing Zoom restores menu bar icon without attaching video mask")
    try check(
      item?.menu?.items.contains(where: { $0.title.localizedCaseInsensitiveContains("Zoom Mode") })
        == false,
      "menu bar no longer contains Zoom Mode")

    // Verify menuIcon = .never hides icon immediately and cancels hidden recording.
    displayOptions.menuIcon = .always
    apply(displayOptions)
    try check(item != nil, "menuIcon.always shows status item")
    panel.orderOut(nil)
    recording = true
    displayOptions.menuIcon = .never
    apply(displayOptions)
    try check(
      item == nil && !recording && job == nil,
      "menuIcon.never hides status item immediately and cancels hidden recording")
    displayOptions.menuIcon = .always
    apply(displayOptions)
    try check(item != nil && history.count == 1 && draft == "Synthetic draft", "menu icon change keeps chat")

    // Opt-in Extra capture protection attaches the video mask cleanly without clearing chat.
    displayOptions.extraCaptureProtection = true
    apply(displayOptions)
    try check(
      !panel.isVisible && host.layer?.mask != nil && history.count == 1 && draft == "Synthetic draft",
      "enabling Extra capture protection hides panel, attaches video mask, and preserves chat")
    try press(.toggleAnswer)
    host.refresh()
    try check(
      panel.isVisible && panel.sharingType == .none && host.layer?.mask != nil,
      "panel reopens with opt-in video mask attached")
    try await CaptureCheck().verify(panel)
    try check(true, "opt-in Extra capture protection passes live video-mask capture check")

    preferences()
    guard let options = prefs, let settingsHost = options.contentView as? CaptureShield else {
      throw CocoaError(.coderInvalidValue)
    }
    try check(
      options.isVisible && options.sharingType == .none && settingsHost.layer?.mask != nil,
      "Settings window inherits opt-in Extra capture protection")
    if let settingsWeb = settingsController?.web {
      try await waitWeb(
        settingsWeb, "return !!document.querySelector('[data-testid=\"settings-body\"]')")
    }
    try await CaptureCheck().verify(options)
    try check(true, "Settings window passes live video-mask capture check when opted in")
    options.close()
    try check(prefs == nil, "closing settings discards the draft")

    // Disabling Extra capture protection removes the mask cleanly while preserving chat.
    displayOptions.extraCaptureProtection = false
    apply(displayOptions)
    try check(
      !panel.isVisible && host.layer?.mask == nil && panel.sharingType == .none
        && history.count == 1 && draft == "Synthetic draft",
      "disabling Extra capture protection removes video mask and keeps chat intact")
    try press(.toggleAnswer)
    try await CaptureCheck().verifySharingNone(panel)
    try check(true, "live sharingType.none capture check passes after disabling extra protection")
    panel.orderOut(nil)

    // Verify fail-closed mask failure/recovery when Extra capture protection is enabled.
    let maskWindow = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 64, height: 64),
      styleMask: .borderless, backing: .buffered, defer: false)
    maskWindow.isReleasedWhenClosed = false
    maskWindow.backgroundColor = .clear
    maskWindow.isOpaque = false
    let shield = CaptureShield(
      content: NSView(), size: maskWindow.frame.size, extraCaptureProtection: true)
    shield.simulateFailure = true
    maskWindow.contentView = shield
    maskWindow.orderFrontRegardless()
    try check(maskWindow.ignoresMouseEvents, "missing mask never blocks clicks")
    let timeout = ContinuousClock.now.advanced(by: .seconds(4))
    while maskWindow.isVisible && ContinuousClock.now < timeout {
      try await Task.sleep(for: .milliseconds(30))
    }
    try check(!maskWindow.isVisible && !shield.ready, "mask failure hides the window")
    shield.simulateFailure = false
    shield.refresh()
    maskWindow.orderFrontRegardless()
    let recovery = ContinuousClock.now.advanced(by: .seconds(4))
    while maskWindow.ignoresMouseEvents && ContinuousClock.now < recovery {
      try await Task.sleep(for: .milliseconds(30))
    }
    try check(
      shield.ready && maskWindow.isVisible && !maskWindow.ignoresMouseEvents,
      "mask recovers on reopen")
    maskWindow.close()
  }

  private func editShortcut(_ window: NSWindow, _ key: String, code: UInt16) throws -> Bool {
    guard
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .command,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
        keyCode: code
      )
    else { throw CocoaError(.coderInvalidValue) }
    return window.performKeyEquivalent(with: event)
  }

  private func checkPageCollection(session: URLSession, sample: Data, check: (Bool, String) throws -> Void)
    async throws
  {
    let root = Bundle.main.bundleURL.deletingLastPathComponent()
    let oldCapture = capture, oldCrop = regionCapture, oldAPI = apiProvider
    defer {
      clearChat()
      capture = oldCapture
      regionCapture = oldCrop
      apiProvider = oldAPI
      panel.present()
    }
    apiProvider = { _ in
      try HTTPProvider(base: "https://example.org/quick", model: "fixture", key: "fixture", session: session)
    }
    let invalid = CocoaError(.coderInvalidValue)
    guard let add = setup.shortcuts.eventID(for: .collectPage),
      let send = setup.shortcuts.eventID(for: .askScreen),
      let select = setup.shortcuts.eventID(for: .askRegion) else { throw invalid }
    func escape() throws {
      guard let id = setup.shortcuts.escapeIDs.first else { throw invalid }
      try dispatchPress(id)
    }
    var shots = 0
    var regions: [ScreenInput.Region] = []
    let second = try Data(contentsOf: root.appendingPathComponent(CommandLine.arguments.contains("--chat") ? "page-shortcuts.png" : "keys.png"))
    capture = { _ in shots += 1; return sample }
    regionCapture = { region in regions.append(region); return second }
    func drag() throws {
      guard let picker = regionPicker, let view = picker.contentView else { throw invalid }
      func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
        guard let event = NSEvent.mouseEvent(with: type,
          location: NSPoint(x: x, y: view.bounds.height - y), modifierFlags: [], timestamp: 0,
          windowNumber: picker.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
        else { throw invalid }
        return event
      }
      view.mouseDown(with: try event(.leftMouseDown, 230, 160))
      view.mouseDragged(with: try event(.leftMouseDragged, 150, 120))
      view.mouseUp(with: try event(.leftMouseUp, 30, 60))
    }
    panel.present()
    draft = "Only exercise 2"
    let start = GetCurrentEventTime()
    try keyEvent(add, true, start)
    try keyEvent(add, true, start + 0.1)
    try keyEvent(add, false, start + 0.2)
    await job?.value
    try check(collecting && shots == 1 && draftImages == [sample] && history.isEmpty && !busy,
      "holding Add captures once without submitting")
    toggle()
    try check(!panel.isVisible && collecting && draftImages == [sample], "hiding preserves collected pages")
    toggle()
    captureScreen(usingDraft: true)
    try check(collecting && !busy, "a delayed capture tile cannot submit collected pages")
    try dispatchPress(select)
    removeDraftImage(at: 0)
    try check(regionPicker != nil && collecting && draftImages == [sample] && !submit(),
      "invisible composer refuses removal and Send during selection")
    try escape()
    try check(collecting && regionPicker == nil && panel.alphaValue == 1 && regions.isEmpty,
      "Escape dismisses just the picker while collecting")
    try dispatchPress(select)
    try drag()
    await job?.value
    try check(regions.first?.rect == CGRect(x: 30, y: 60, width: 200, height: 100)
      && shots == 1 && draftImages == [sample, second] && history.isEmpty,
      "reverse drag adds only the selected area after the first page")
    try await waitWeb(panelBridge.web, """
      return document.querySelector('[data-testid=collection]')?.textContent.includes('2 pages') &&
        document.querySelectorAll('[data-testid=draft-images] img').length === 2;
      """)
    try await snapshot(root.appendingPathComponent("collect-pages.png"))
    let oldFrame = panel.frame, appearance = panel.appearance
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.setContentSize(NSSize(width: 334, height: 460))
    panel.contentView?.layoutSubtreeIfNeeded()
    try await waitWeb(panelBridge.web, """
      const dock = document.querySelector('[data-testid=capsule]');
      return innerWidth === 334 && matchMedia('(prefers-color-scheme: dark)').matches &&
        dock.scrollWidth <= dock.clientWidth && document.body.scrollWidth <= innerWidth;
      """)
    try await snapshot(root.appendingPathComponent("collect-pages-dark.png"))
    panel.setFrame(oldFrame, display: true)
    panel.appearance = appearance
    try dispatchPress(send)
    await job?.value
    try check(!collecting && history.count == 1 && history.first?.question.images == [sample, second]
      && history.first?.userText == "Only exercise 2" && shots == 1 && setup.shortcuts.escapeIDs.isEmpty,
      "Send submits both pages with the caption and no extra screenshot")

    draft = "Previous draft"
    panel.orderOut(nil)
    try dispatchPress(add)
    await job?.value
    try check(draft.isEmpty && draftImages == [sample], "hidden Quick starts a fresh collection")
    try escape()
    try check(!collecting && history.count == 1 && draft == "Previous draft" && draftImages.isEmpty,
      "discard restores prior hidden chat and draft")
    panel.orderOut(nil)
    try dispatchPress(select)
    toggle()
    try check(!panel.isVisible && regionPicker == nil && draft == "Previous draft" && regions.count == 1,
      "Toggle cancels the picker without attaching the hidden draft")
    let gate = AsyncStream<Void>.makeStream()
    var ordinal = 0
    capture = { _ in
      ordinal += 1
      if ordinal == 1 {
        for await _ in gate.stream { break }
        return sample
      }
      return second
    }
    try dispatchPress(add)
    try dispatchPress(add)
    draft = "Just the diagrams"
    let beforeSend = quickDraftRevision
    try dispatchPress(send)
    try dispatchPress(send)
    let collectingJob = job
    gate.continuation.finish()
    await collectingJob?.value
    await job?.value
    try check(ordinal == 2 && history.count == 1 && history.first?.question.images == [sample, second]
      && draft.isEmpty && !collecting && !busy, "queued Send waits for all pages and submits once")

    try check(history.first?.userText == "Just the diagrams" && quickDraftRevision == beforeSend + 1,
      "sending a collection started while hidden consumes its caption exactly once")
    clearChat()
    draft = "Keep my caption"
    try dispatchPress(select)
    try check(!submit() && !busy && draft == "Keep my caption", "Return cannot send during standalone selection")
    try drag()
    await job?.value
    try check(history.count == 1 && history.first?.question.images == [second] && regions.count == 2
      && ordinal == 2 && setup.shortcuts.escapeIDs.isEmpty, "standalone picker submits only the crop")
    clearChat()
    try dispatchPress(add)
    try dispatchPress(select)
    try drag()
    try dispatchPress(send)
    await job?.value
    await job?.value
    try check(history.count == 1 && history.first?.question.images == [second, second]
      && regions.count == 3 && ordinal == 3, "area selection works before the preceding page finishes")
    clearChat()
    draft = "Keep this"
    try dispatchPress(add)
    try dispatchPress(select)
    await job?.value
    try escape()
    try await waitWeb(panelBridge.web, """
      const quick = document.querySelector('[data-pane=quick]');
      return quick.querySelector('[data-testid=collection]') && !quick.querySelector('[data-testid=send]').disabled;
      """)
    try check(canSubmit && collecting, "cancelling a picker re-enables Send after a page finishes")
    try escape()
    capture = { _ in throw AssistantError("Unavailable") }
    try dispatchPress(add)
    try dispatchPress(send)
    await job?.value
    toggle()
    try dispatchPress(send)
    try check(panel.isVisible && collecting && history.isEmpty && draft == "Keep this" && problem != nil
      && !busy && !canSubmit, "Send after a failed first page never submits a draft or takes another shot")
    capture = { _ in sample }
    try dispatchPress(add)
    await job?.value
    capture = { _ in throw AssistantError("Unavailable") }
    try dispatchPress(add)
    try dispatchPress(send)
    await job?.value
    try check(collecting && history.isEmpty && draftImages == [sample] && !busy && problem != nil,
      "failed final page stops queued send and keeps earlier pages for review")
    try escape()
    let hold = AsyncStream<Void>.makeStream()
    capture = { _ in
      for await _ in hold.stream { break }
      return sample
    }
    try dispatchPress(add)
    try dispatchPress(send)
    let cancelled = job
    try escape()
    capture = { _ in second }
    try dispatchPress(add)
    hold.continuation.finish()
    await cancelled?.value
    await job?.value
    try check(collecting && history.isEmpty && draftImages == [second] && draft == "Keep this",
      "late capture cannot submit or corrupt a subsequent collection")
    removeDraftImage(at: 0)
    try check(!collecting && draft == "Keep this" && setup.shortcuts.escapeIDs.isEmpty,
      "removing the final page restores normal shortcuts")
    for _ in 0..<9 { try dispatchPress(add) }
    await job?.value
    try dispatchPress(send)
    try dispatchPress(select)
    try check(regionPicker == nil, "a full collection rejects the picker before a drag starts")
    try check(!busy && draftImages.count == 8 && problem != nil && history.isEmpty,
      "a ninth page is refused before capture")
    try escape()
    let previous = KeyboardShortcuts.Name.askScreen.shortcut
    KeyboardShortcuts.setShortcut(KeyboardShortcuts.Name.askRegion.initialShortcut, for: .askScreen)
    setup.retry()
    try check(setup.shortcuts.eventID(for: .askScreen) != nil && setup.unavailable.contains(.askRegion),
      "an existing custom binding takes priority over a new default")
    KeyboardShortcuts.setShortcut(previous, for: .askScreen)
    setup.retry()
  }

  private func checkResearchFeatures(session: URLSession, check: (Bool, String) throws -> Void)
    async throws
  {
    @MainActor func wait(_ name: String, _ test: @MainActor () async -> Bool) async throws {
      let end = ContinuousClock.now + .seconds(8)
      while !(await test()) {
        if ContinuousClock.now >= end { try check(false, name); return }
        try await Task.sleep(for: .milliseconds(20))
      }
      try check(true, name)
    }
    var path = "hold"
    apiProvider = { _ in
      try HTTPProvider(
        base: "https://example.org/" + path, model: "fixture", key: "fixture", session: session)
    }
    let root = Bundle.main.bundleURL.deletingLastPathComponent()
    let sample = try Data(contentsOf: root.appendingPathComponent("setup.png"))
    let savedCapture = capture
    defer { capture = savedCapture }
    capture = { _ in sample }
    @MainActor func quickJS(_ code: String) async -> Bool {
      await withCheckedContinuation { completion in
        panelBridge.web.callAsyncJavaScript(code, arguments: [:], in: nil, in: .page) { result in
          completion.resume(returning: (try? result.get() as? Bool) == true)
        }
      }
    }
    let popup = NSWindow(
      contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: false)
    popup.isReleasedWhenClosed = false
    popup.level = .popUpMenu
    popup.backgroundColor = .darkGray
    popup.orderFrontRegardless()
    defer { popup.orderOut(nil) }
    func panelOnTop() -> Bool? {
      guard
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
          as? [[String: Any]],
        let a = rows.firstIndex(where: {
          $0[kCGWindowNumber as String] as? Int == panel.windowNumber
        }),
        let b = rows.firstIndex(where: {
          $0[kCGWindowNumber as String] as? Int == popup.windowNumber
        })
      else { return nil }
      return a < b
    }
    try await wait("ordinary floating panel is below a Telegram-level photo") {
      panelOnTop() == false
    }
    panel.updateGalleryLevel(true)
    try await wait("panel clears the photo viewer in WindowServer") { panelOnTop() == true }
    panel.updateGalleryLevel(false)
    try await wait("panel returns to floating when the photo closes") { panelOnTop() == false }
    popup.orderOut(nil)

    clearChat()
    if let area = panel.screen?.visibleFrame, area.width >= 840 {
      let original = panel.frame
      defer { panel.setFrame(original, display: true) }
      panel.setFrame(NSRect(x: area.maxX - 420, y: area.maxY - 500, width: 420, height: 500), display: true)
      panel.present()
      try await waitWeb(panelBridge.web, """
        return innerWidth === 420 && document.querySelectorAll('.tile').length === 3;
        """)
      try check(await quickJS("""
        const root = document.querySelector('.panes');
        const thread = root.querySelector('[data-pane=quick] .thread');
        const tiles = [...thread.querySelectorAll('.tile')];
        const toggle = root.querySelector('[data-research-toggle]');
        const geometry = () => JSON.stringify(tiles.map(tile => {
          const r = tile.getBoundingClientRect();
          return [innerWidth - r.right, r.top, r.width, r.height, getComputedStyle(tile).backgroundColor];
        }));
        const initial = geometry();
        const probe = window.quickProbe = { stable: true, frames: 0, modes: new Set() };
        function measure() {
          probe.modes.add(root.dataset.transition ?? 'idle');
          probe.stable &&= tiles.every(tile => tile.isConnected) && geometry() === initial &&
            getComputedStyle(thread).opacity === '1' && root.dataset.split !== 'stack';
        }
        // Occluded WebViews pause animation frames. Check every layout commit
        // as well, including transitions that finish while the Mac is locked.
        probe.observer = new MutationObserver(measure);
        probe.observer.observe(root, { attributeFilter: ['data-transition', 'data-split'] });
        function observe() {
          if (window.quickProbe !== probe) return;
          probe.frames++;
          measure();
          requestAnimationFrame(observe);
        }
        requestAnimationFrame(observe);
        toggle.click();
        return true;
        """), "open Research from the empty Quick header")
      try await waitWeb(panelBridge.web, """
        return !!document.querySelector('.panes[data-split=side]:not([data-transition])');
        """)
      try check(await quickJS("""
        const toggle = document.querySelector('[data-research-toggle]');
        toggle.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true }));
        toggle.click();
        return true;
        """), "close Research from the Quick header")
      try await waitWeb(panelBridge.web, """
        return innerWidth === 420 && !!document.querySelector('.panes:not([data-split]):not([data-transition])');
        """)
      try check(await quickJS("""
        const {stable, frames, modes, observer} = window.quickProbe;
        observer.disconnect();
        delete window.quickProbe;
        return stable && modes.has('opening') && modes.has('closing') && modes.has('idle') &&
          (document.hidden || frames > 0);
        """), "Quick tiles keep their position, color and opacity while Research opens and closes")
      try check(panel.frame.width == 420 && (panel.contentView as? CaptureShield)?.isCovered == false,
        "the compact panel returns to live WebKit content")
    }
    let failingCall = RecorderFixture()
    failingCall.failStart = true
    let makeCall = makeRecorder
    makeRecorder = { _ in failingCall }
    setStudyFixture("Which variant?", "Variant 2")
    draft = "Continue"
    voice()
    await job?.value
    try check(
      problem == "Call unavailable" && history.count == 1 && draft == "Continue"
        && setup.shortcuts.escapeIDs.isEmpty, "failed call keeps the previous chat and draft")
    failingCall.failStart = false
    path = "hold"
    voice()
    await job?.value
    try check(recording && draft == "Continue", "connecting keeps the draft")
    stopRecording()
    try await wait("transcription keeps Cancel available") {
      self.status == "Transcribing…" && self.audioActive && !self.canSubmit
    }
    let transcription = job
    cancel()
    await transcription?.value
    try check(
      !busy && !audioActive && draft == "Continue" && history.count == 1,
      "cancelled transcription preserves the previous answer and draft")
    path = "spoken"
    voice()
    await job?.value
    stopRecording()
    await job?.value
    try check(
      !busy && !audioActive && history.count == 1 && draft.isEmpty
        && history.first?.userText == "spoken", "a successful call starts a fresh conversation")
    path = "hold"
    makeRecorder = makeCall
    clearChat()
    try await checkPageCollection(session: session, sample: sample, check: check)
    var completeSelection: (@MainActor ([URL]) -> Void)?
    var picker: NSOpenPanel?
    chooseQuickImages { picker = $0; completeSelection = $1 }
    clearChat()
    completeSelection?([root.appendingPathComponent("setup.png")])
    try check(picker != nil && completeSelection != nil && !importing && job == nil,
      "a delayed Attach cannot add images to a new chat")
    picker = nil
    completeSelection = nil
    chooseQuickImages { picker = $0; completeSelection = $1 }
    let slots = panelBridge.thumbnails(
      for: [sample, Data(), sample].map(DraftPage.init), retaining: [sample])
    let intact = slots.count == 3 && Set(slots.map(\.id)).count == 3
    let single = await quickJS("""
      const request = { type: 'quick.submit', text: 'First', revision: \(quickRevision),
                        draftRevision: \(quickDraftRevision), steering: false };
      const channel = webkit.messageHandlers.slipglassPanel;
      const answers = await Promise.all([channel.postMessage(request), channel.postMessage(request)]);
      return answers[0] && !answers[1];
      """)
    try check(intact && slots[1].preview.isEmpty, "duplicate and unavailable previews retain separate slots")
    try check(panelBridge.previewStrings(for: [Data()], retaining: []) == [""],
      "an unavailable preview keeps the sent prompt visible")
    try check(single && pendingText == "First", "a repeated submit cannot turn into a clarification")
    completeSelection?([root.appendingPathComponent("setup.png")])
    try check(picker != nil && completeSelection != nil && !importing && busy && acceptsSteer,
      "a delayed Attach cannot replace an active reply")
    picker = nil
    clearChat()
    path = "quick"
    _ = clipboard.copyQuestion("", images: [sample])
    _ = panel.pasteImages?()
    await job?.value
    try await wait("image-only draft ready") {
      await quickJS("return !!document.querySelector('[data-pane=quick] [data-testid=draft-images] img')")
    }
    try check(await quickJS("""
      document.querySelector('[data-pane=quick] [data-testid=send]').click();
      return true;
      """), "send an image without a caption through Quick")
    try await wait("image-only question delivered") {
      guard self.history.count == 1 && self.history[0].question.images.count == 1 else { return false }
      return await quickJS("return !!document.querySelector('[data-pane=quick] .copyPrompt')")
    }
    try check(await quickJS("""
      const field = document.querySelector('[data-pane=quick] textarea');
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(field, 'Old draft');
      field.dispatchEvent(new Event('input', { bubbles: true }));
      return true;
      """), "type after sending an image")
    try await wait("draft synced before reset") { self.draft == "Old draft" }
    clearChat()
    try await wait("new chat drops the draft after an image-only submit") {
      await quickJS("""
        const q = document.querySelector('[data-pane=quick]');
        return !!q.querySelector('[data-testid=tile-window]') && q.querySelector('textarea').value === '';
        """) && self.draft.isEmpty
    }
    path = "pages"
    _ = clipboard.copyQuestion("", images: [sample, sample])
    _ = panel.pasteImages?()
    await job?.value
    try await wait("two pages ready without a caption") {
      await quickJS("return document.querySelectorAll('[data-testid=draft-images] img').length === 2")
    }
    try check(await quickJS("""
      document.querySelector('[data-pane=quick] [data-testid=send]').click();
      return true;
      """), "send multiple pages without text")
    try await wait("scroll up during a long streamed answer") {
      guard ReplyFixture.finishPages != nil else { return false }
      return await quickJS("""
        const thread = document.querySelector('[data-testid=quick-thread]');
        if (thread.scrollHeight < thread.clientHeight * 2 || thread.querySelectorAll('.previews img').length !== 2)
          return false;
        thread.scrollTop = 100;
        return thread.scrollTop === 100 && !thread.querySelector('.question');
        """)
    }
    ReplyFixture.finishPages?()
    ReplyFixture.finishPages = nil
    await job?.value
    try await wait("multi-page answer finished in WebKit") {
      await quickJS("return !!document.querySelector('[data-pane=quick] .actions .copy')")
    }
    let heldPosition = await quickJS("""
      const thread = document.querySelector('[data-testid=quick-thread]');
      return Math.abs(thread.scrollTop - 100) <= 1 && !thread.querySelector('.question');
      """)
    let cleanCaption = history.last?.userText == ""
    let gate = AsyncStream<Void>.makeStream()
    defer { gate.continuation.finish() }
    path = "quick"
    capture = { _ in
      for await _ in gate.stream { break }
      return sample
    }
    draft = "Variant 2"
    screen()
    try await wait("next screenshot in progress with a typed draft") {
      await quickJS("""
        const q = document.querySelector('[data-pane=quick]');
        return !!q.querySelector('[aria-label=Steer]:enabled')
          && !q.querySelector('[aria-label=Stop]')
          && q.querySelector('textarea').value === 'Variant 2';
        """)
    }
    let ready = await quickJS("""
      const q = document.querySelector('[data-pane=quick]');
      if (!q.querySelector('[aria-label=Steer]:enabled') || q.querySelector('[aria-label=Stop]')) return false;
      const field = q.querySelector('textarea');
      for (let i = 0; i < 2; i++)
        field.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
      return true;
      """)
    if ready {
      try await wait("Return refines the request before pixels arrive") {
        self.pendingText == "Variant 2" && self.draft.isEmpty
      }
    }
    gate.continuation.finish()
    await job?.value
    capture = { _ in sample }
    try check(heldPosition, "finishing an uncaptioned answer keeps the reading position")
    try check(cleanCaption, "the page instruction stays out of the user's message")
    try check(ready, "Steer is enabled before the screenshot is ready")
    try check(history.count == 2 && history.last?.userText == "Variant 2"
      && history.last?.question.images == [sample], "two Returns submit one clarification")
    path = "hold"
    try check(act("retry", at: 0), "retry the two pages")
    try await wait("retry stays disabled until regeneration ends") {
      await quickJS("""
        const q = document.querySelector('[data-pane=quick]');
        return !!q.querySelector('.retry.working:disabled') && !q.querySelector('.retry:enabled');
        """)
    }
    stopReply()
    clearChat()
    path = "hold"
    clipboard.clearContents()
    clipboard.setString("Text only", forType: .string)
    try check(panel.pasteImages?() == false, "plain text uses the native paste action")
    _ = clipboard.copyQuestion("", images: [sample, sample])
    draft = "Compare"
    try await wait("Quick input is editable after the call") {
      guard self.panel.makeFirstResponder(self.panelBridge.web) else { return false }
      return await quickJS(
        """
        const field = document.querySelector('[data-pane="quick"] textarea');
        if (!field || field.value !== 'Compare') return false;
        field.focus();
        return document.activeElement === field;
        """)
    }
    try check(try editShortcut(panel, "v", code: 9), "Command V into Quick")
    await job?.value
    try check(
      draft == "Compare" && draftImages.count == 2 && history.isEmpty,
      "pasted pages stay in Quick until sent")
    _ = clipboard.copyQuestion("", images: [Data([1, 2, 3])])
    _ = panel.pasteImages?()
    await job?.value
    try check(draftImages.count == 2 && problem != nil, "bad paste leaves pages intact")
    clipboard.clearContents()
    let file = NSPasteboardItem()
    file.setString(root.appendingPathComponent("setup.png").absoluteString, forType: .fileURL)
    file.setData(Data([0]), forType: .tiff)
    clipboard.writeObjects([file])
    _ = panel.pasteImages?()
    await job?.value
    try check(
      draftImages.count == 3 && draftImages.last == draftImages.first,
      "Finder paste loads the selected image instead of its icon")
    path = "quick"
    try check(
      await quickJS("document.querySelector('[data-testid=\"tile-window\"] button').click(); return true"),
      "click capture tile with draft text and attached pages")
    await job?.value
    try check(
      history.count == 1 && history.first?.userText == "Compare"
        && history.first?.question.images.count == 4 && draft.isEmpty,
      "capture tile combines typed draft and existing draft pages")
    clearChat()
    var fullDisplay = settings
    fullDisplay.display = true
    apply(fullDisplay)
    panel.present()
    try await wait("capture tile reflects full display setting") {
      await quickJS("return document.querySelector('[data-testid=\"tile-window\"] button')?.getAttribute('aria-label') === 'Capture display'")
    }
    draft = "Solve this"
    try check(
      await quickJS("document.querySelector('[data-testid=\"tile-window\"] button').click(); return true"),
      "click capture display tile with typed draft only")
    await job?.value
    try check(
      history.count == 1 && history.first?.userText == "Solve this"
        && history.first?.question.images == [sample] && draft.isEmpty,
      "capture tile preserves typed draft when no pages were attached")
    fullDisplay.display = false
    apply(fullDisplay)
    panel.present()
    try await wait("capture tile reflects active window setting") {
      await quickJS("return document.querySelector('[data-testid=\"tile-window\"] button')?.getAttribute('aria-label') === 'Capture window'")
    }
    clearChat()
    screen()
    draft = "3"
    submit()
    cancel()
    try check(!busy && draft == "3", "Escape preserves an early clarification")
    clearChat()
    path = "quick"
    screen()
    draft = "1"
    submit()
    await job?.value
    try check(
      history.first?.userText == "1" && history.first?.question.images == [sample],
      "clarification entered before capture finishes")
    clearChat()
    path = "hold"
    screen()
    let captureRevision = quickRevision
    let draftAtCapture = quickDraftRevision
    try await wait("steer pending screenshot") { self.acceptsSteer && self.draftImages == [sample] }
    path = "quick"
    try check(await quickJS("""
      return await webkit.messageHandlers.slipglassPanel.postMessage({
        type:'quick.submit', text:'2', steering:true,
        revision:\(captureRevision), draftRevision:\(draftAtCapture)
      });
      """), "Steer sent during capture is still accepted after pixels arrive")
    await job?.value
    try check(
      history.count == 1 && history.first?.userText == "2"
        && history.first?.question.images == [sample] && draft.isEmpty,
      "API steering replaces the unfinished answer and retains the screenshot")
    try check(
      act("edit", at: 0) && draft == "2" && draftImages == [sample],
      "editing a steered question keeps both inputs")
    path = "hold"
    clearChat()
    screen()
    try await wait("screenshot visible during generation") {
      await quickJS(
        "const q=document.querySelector('[data-pane=\"quick\"]');const img=q?.querySelector('.previews img');return img?.naturalWidth>0 && img.naturalWidth<=300 && !!q.querySelector('[data-testid=\"answer\"][aria-busy=\"true\"]')"
      )
    }
    stopReply()
    try check(draftImages == [sample] && !busy && history.isEmpty, "stop returns the original PNG")
    try await wait("stopped image has left the conversation") {
      await quickJS("return !document.querySelector('[data-pane=\"quick\"] .previews img')")
    }
    draft = "Which setting should I change?"
    panel.contentView?.layoutSubtreeIfNeeded()
    try await snapshot(root.appendingPathComponent("quick-draft.png"))
    path = "quick"
    submit()
    await job?.value
    try await wait("sent message includes the image, caption and actions") {
      await quickJS(
        """
          const q = document.querySelector('[data-pane="quick"]');
          const prompt = q.querySelector('.prompt');
          const controls = prompt.querySelector('.prompt-actions');
          const bubble = prompt.querySelector('.question');
          return controls.getBoundingClientRect().top >= bubble.getBoundingClientRect().bottom
            && bubble.textContent==='Which setting should I change?' && prompt.querySelector('img').naturalWidth>0
            && !!controls.querySelector('.edit:enabled') && !!controls.querySelector('.copyPrompt')
            && !!q.querySelector('.actions .copy');
        """)
    }
    try await snapshot(root.appendingPathComponent("quick-sent.png"))
    try check(
      await quickJS("document.querySelector('[data-pane=\"quick\"] .copyPrompt').click();return true"),
      "click copyPrompt")
    try await wait("copy only the question and original image") {
      self.clipboard.string(forType: .string) == "Which setting should I change?"
        && self.clipboard.data(forType: .png) == sample
    }
    try check(
      await quickJS("document.querySelector('[data-pane=\"quick\"] .edit').click();return true"),
      "click edit prompt")
    try await wait("edit restores both caption and original screenshot") {
      self.draftImages == [sample] && self.draft == "Which setting should I change?"
        && self.history.isEmpty
    }
    path = "hold"
    submit()
    path = "quick"
    screen()
    await job?.value
    try check(
      history.count == 1 && history[0].question.images.count == 2
        && history[0].userText == "Which setting should I change?",
      "a second page keeps the caption of the unfinished question")
    try check(act("edit", at: 0), "edit combined question")
    try await wait("two identical pages are independently removable") {
      await quickJS("return document.querySelectorAll('[data-testid=draft-images] button').length === 2")
    }
    try check(await quickJS("""
      const key = document.querySelector('[data-testid=draft-images] [data-attachment-id]').dataset.attachmentId;
      const remove = () => webkit.messageHandlers.slipglassPanel.postMessage({type: 'quick.removeDraftImage', key});
      const results = await Promise.all([remove(), remove()]);
      return results[0] && !results[1];
      """) && draftImages == [sample], "a stale removal cannot remove the other page")
    try await wait("remaining Quick page rendered") {
      await quickJS("return document.querySelectorAll('[data-testid=draft-images] button').length === 1")
    }
    try check(await quickJS("document.querySelector('[data-testid=draft-images] button').click();return true"),
      "click remove in Quick")
    try await wait("last draft page removed") { self.draftImages.isEmpty }
    try check(draftImages.isEmpty && !draft.isEmpty, "removing a screenshot keeps the draft")
    path = "hold"
    clearChat()
    screen()
    try await wait("first pending page") { self.busy && self.draftImages.count == 1 }
    try check(showResearch(), "open research before first answer")
    let initial = research
    path = "quick"
    screen()
    await job?.value
    try check(
      history.count == 1 && history[0].question.images.count == 2,
      "page two replaces unfinished reply while preserving both images")
    try check(
      showResearch() && research !== initial && research?.state.subject.contains("2 pages") == true,
      "same turn index updates stale Research snapshot")
    endResearch()
    path = "hold"
    screen()
    try await wait("third page pending") { self.draftImages.count == 1 }
    stopReply()
    try check(
      !busy && draftImages.count == 1 && pendingText.isEmpty, "stop preserves page for resend")
    path = "quick"
    submit()
    await job?.value
    try check(history.flatMap { $0.question.images }.count == 3, "resend keeps all images")
    draft = "Try again"
    submit()
    stopReply()
    try check(stoppedPrompt == "Try again" && !busy, "Quick stop keeps editable message")
    editStopped()
    try check(draft == "Try again", "Quick edit stopped message")
    submit()
    await job?.value
    draft = "More"
    submit()
    await job?.value
    try check(
      act("edit", at: 2) && history.count == 2 && draft == "Try again",
      "Quick edit truncates only suffix")
    try await wait("restored history retains all three image previews") {
      await quickJS(
        "const images=[...document.querySelectorAll('[data-pane=\"quick\"] .previews img')];return images.length===3 && images.every(i=>i.naturalWidth>0)"
      )
    }
    try check(showResearch(), "custom API Research available")
    guard let side = research else { throw CocoaError(.coderInvalidValue) }
    @MainActor func js(_ code: String) async -> Bool {
      await withCheckedContinuation { completion in
        panelBridge.web.callAsyncJavaScript(code, arguments: [:], in: nil, in: .page) { result in
          completion.resume(returning: (try? result.get() as? Bool) == true)
        }
      }
    }
    try await wait("Research composer rendered") {
      await js("return !!document.querySelector('[data-pane=\"research\"] textarea')")
    }
    try check(await js("return await webkit.messageHandlers.slipglassPanel.postMessage({type:'quick.cancel'})")
      && self.research === side, "Quick Escape preserves the Research session")
    panel.present()
    panel.makeFirstResponder(panelBridge.web)
    _ = clipboard.copyQuestion("", images: [sample])
    try await wait("focus starts in the Research input with both panes visible") {
      await js("""
        const input = document.querySelector('[data-pane=research] textarea');
        input.focus();
        return document.activeElement === input && !!document.querySelector('[data-testid=splitter]');
        """) && self.activePane == "research"
    }
    try check(await js("""
      const input = document.querySelector('[data-pane=quick] textarea');
      input.focus();
      return document.activeElement === input;
      """), "move focus from Research to Quick")
    try await wait("Quick receives focus in split view") { self.activePane == "quick" }
    try check(try editShortcut(panel, "v", code: 9), "Command V into Quick with Research open")
    await job?.value
    try check(draftImages.count == 1 && side.state.attachments.isEmpty, "paste follows focus to Quick")
    removeDraftImage(at: 0)
    _ = clipboard.copyQuestion("", images: [sample, sample])
    panel.makeFirstResponder(panelBridge.web)
    try check(
      await js("document.querySelector('[data-pane=\"research\"] textarea').focus(); return true"),
      "focus Research input")
    try await wait("Research receives focus again") { self.activePane == "research" }
    try check(try editShortcut(panel, "v", code: 9), "Command V into Research")
    try await wait("pasted page stays in Research only") {
      !side.running && side.state.attachments.count == 2 && self.draftImages.isEmpty
    }
    try await wait("Research has two independent attachment slots") {
      await js("return document.querySelectorAll('[data-testid=attachments] [data-attachment-id]').length === 2")
    }
    try check(await js("""
      const key = document.querySelector('[data-testid=attachments] [data-attachment-id]').dataset.attachmentId;
      const remove = () => webkit.messageHandlers.slipglassPanel.postMessage({type: 'research.detach', key});
      const results = await Promise.all([remove(), remove()]);
      return results[0] && !results[1];
      """) && side.state.attachments.count == 1, "Research rejects a stale removal")
    try await wait("Research attachment has a remove button") {
      await js("return document.querySelectorAll('[data-testid=attachments] button').length === 1")
    }
    try check(await js("document.querySelector('[data-testid=attachments] button').click(); return true"),
      "click remove in Research")
    try await wait("remove pasted image") { side.state.attachments.isEmpty }
    let mic = RecorderFixture()
    makeMicrophone = { _ in mic }
    path = "spoken"
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [aria-label=\"Dictate a message\"]').click();return true"),
      "Research mic tap")
    try await wait("Research recording") { side.micReady }
    guard let esc = setup.shortcuts.escapeIDs.first else { throw CocoaError(.coderInvalidValue) }
    try dispatchPress(esc)
    try check(
      mic.stops == 0 && !side.dictating && setup.shortcuts.escapeIDs.isEmpty,
      "Escape discards Research audio")
    try check(
      await js("return await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.micStart'})"),
      "Research mic restart")
    try await wait("Research inline dictation controls ready") {
      await js("""
        const bar = document.querySelector('[data-pane="research"] [data-testid="dictation"][data-phase="recording"]');
        return !!bar && document.activeElement === bar
          && !!bar.querySelector('[data-testid="dictation-cancel"]')
          && !!bar.querySelector('[data-testid="dictation-wave"] canvas')
          && !!bar.querySelector('[data-testid="dictation-stop"]:not(:disabled)')
          && !!bar.querySelector('[data-testid="dictation-send"]:not(:disabled)');
        """)
    }
    // Pressing Enter in the other pane during split view must not submit Research dictation.
    try check(
      await js("""
        const q = document.querySelector('[data-pane="quick"] [data-testid="quick-thread"]');
        q.tabIndex = -1;
        q.focus();
        q.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
        return true;
        """),
      "Enter in sibling Quick pane does not leak into Research dictation")
    try check(side.micReady && mic.stops == 0, "Research dictation stays recording after Enter in sibling pane")
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [data-testid=\"dictation-stop\"]').click();return true"),
      "stop dictation tap")
    try await wait("dictation adds text without sending") {
      await js(
        "const r=document.querySelector('[data-pane=\"research\"]'); return r.querySelector('textarea').value==='spoken' && !r.querySelector('[data-testid=\"turn\"]')"
      )
    }
    // Oversized draft disables Research dictation-send while keeping Stop to draft enabled.
    try check(
      await js("""
        const field = document.querySelector('[data-pane="research"] textarea');
        Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(field, 'x'.repeat(32005));
        field.dispatchEvent(new Event('input', { bubbles: true }));
        return await webkit.messageHandlers.slipglassPanel.postMessage({ type: 'research.micStart' });
        """),
      "start Research dictation with oversized draft")
    try await wait("oversized Research draft disables dictation-send") {
      await js("""
        const bar = document.querySelector('[data-pane="research"] [data-testid="dictation"][data-phase="recording"]');
        return !!bar && !!bar.querySelector('[data-testid="dictation-send"]:disabled')
          && !!bar.querySelector('[data-testid="dictation-stop"]:not(:disabled)');
        """)
    }
    try check(
      await js("""
        await webkit.messageHandlers.slipglassPanel.postMessage({ type: 'research.micCancel' });
        const field = document.querySelector('[data-pane="research"] textarea');
        Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(field, 'spoken');
        field.dispatchEvent(new Event('input', { bubbles: true }));
        return await webkit.messageHandlers.slipglassPanel.postMessage({ type: 'research.setDraft', text: 'spoken' });
        """),
      "restore Research draft after oversized check")
    let folder = Bundle.main.bundleURL.deletingLastPathComponent()
    let note = folder.appendingPathComponent("Lecture.md")
    try Data("Synthetic score 42".utf8).write(to: note)
    side.attach([note, folder.appendingPathComponent("setup.png")])
    try await wait("individual image and document ready") {
      side.state.attachments.count == 1 && side.state.count.contains("1 file") && !side.running
    }
    path = "study"
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [data-testid=\"send\"]').click();return true"),
      "start custom Research")
    try await wait("Research reply and actions") {
      await js(
        "const r=document.querySelector('[data-pane=\"research\"]'); return !!r.querySelector('[aria-label=\"Regenerate answer\"]') && r.querySelector('article').textContent.includes('Verified.')"
      )
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [aria-label=\"Copy answer\"]').click();return true"),
      "copy Research")
    try await wait("Research renders the sent attachment") {
      await js("""
        const r = document.querySelector('[data-pane=research]');
        return r.querySelector('.previews img')?.naturalWidth > 0 && !r.querySelector('.spin');
        """)
    }
    try await wait("copy one Research answer") {
      self.clipboard.string(forType: .string) == "Verified."
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] .prompt-actions .copyPrompt').click();return true"),
      "copy Research question")
    try await wait("Research copies its own prompt and attachment") {
      self.clipboard.string(forType: .string) == "spoken"
        && self.clipboard.data(forType: .png) != nil
    }
    try check(
      await js(
        "return await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.send',text:'Another'})"),
      "Research follow-up")
    try await wait("two answers") {
      guard side.state.messages.count == 2 && !side.running else { return false }
      return await js(
        "return document.querySelectorAll('[data-pane=\"research\"] [aria-label=\"Regenerate answer\"]:enabled').length === 2")
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [aria-label=\"Regenerate answer\"]').click();return true"),
      "regenerate from UI")
    try await wait("new Research branch") {
      side.state.messages.count == 1 && side.state.messages[0].count == 2 && !side.running
    }
    try await wait("previous version enabled") {
      await js("return !!document.querySelector('[data-pane=\"research\"] [aria-label=\"Previous version\"]:enabled')")
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [aria-label=\"Previous version\"]').click();return true"),
      "switch Research version")
    try await wait("restore suffix and image") {
      side.state.messages.count == 2 && side.state.messages[0].images.count == 1
    }
    path = "steering"
    try check(
      await js(
        "return await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.send',text:'Variants'})"),
      "start pending Research reply")
    try await wait("running Research controls") {
      await js(
        "return !!document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Stop\"]:enabled') && !document.querySelector('[data-pane=\"research\"] footer [data-testid=\"send\"]')"
      )
    }
    try check(
      await js("return !document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Steer\"]')"),
      "Stop replaces Send while Research composer is empty")
    let enterClarification = """
      const field = document.querySelector('[data-pane="research"] textarea')
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(field,'Focus on 2')
      field.dispatchEvent(new Event('input',{bubbles:true}))
      return true
      """
    try check(await js(enterClarification), "type Research clarification")
    try await wait("Research Steer replaces Stop when draft is non-empty") {
      await js(
        "return !!document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Steer\"]:enabled') && !document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Stop\"]')"
      )
    }
    try await snapshot(root.appendingPathComponent("research-steer.png"))
    try check(
      await js(
        """
        document.querySelector('[data-pane="research"] textarea').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}))
        return true
        """), "Return steers Research")
    try await wait("Research steer retains original transcript and attachments") {
      side.state.messages.count == 3 && side.state.messages.last?.question == "Variants\nFocus on 2"
        && side.state.messages.last?.answer == "Verified." && !side.running
    }
    let staleID = side.state.messages.last!.id.uuidString
    path = "hold"
    try check(
      await js("return await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.messageAction',action:'retry',index:0})"),
      "retry with pending history")
    try await wait("regeneration pending") { side.running && side.state.messages.count == 1 }
    let retryID = side.state.messages[0].id.uuidString
    try check(
      await js(
        """
        return await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.steer',text:'Keep the units',messageId:'\(retryID)'})
        """), "clarify a regeneration")
    side.stop(keepPrompt: true)
    try await wait("cancelled regeneration recovers its clarification and original branch") {
      guard side.state.messages.count == 3, side.state.messages.last?.id.uuidString == staleID
      else {
        return false
      }
      return await js("return document.querySelector('[data-pane=\"research\"] textarea').value==='Keep the units'")
    }
    try check(
      await js(
        """
        const field = document.querySelector('[data-pane="research"] textarea')
        Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(field,'')
        field.dispatchEvent(new Event('input',{bubbles:true}))
        return true
        """), "clear recovered clarification")
    try check(
      await js(
        "return await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.send',text:'Stop me'})"),
      "start second pending Research reply")
    try await wait("second Research reply shows Stop in place of Send") {
      await js(
        "return !!document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Stop\"]:enabled') && !document.querySelector('[data-pane=\"research\"] footer [data-testid=\"send\"]')"
      )
    }
    try check(
      await js(
        """
        return !await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.steer',text:'Stale',messageId:'\(staleID)'})
        """) && side.state.messages.last?.question == "Stop me", "stale steer rejected")
    try check(await js(enterClarification), "enter second clarification")
    try await wait("second steer replaces Stop") {
      await js(
        "return !!document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Steer\"]:enabled') && !document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Stop\"]')"
      )
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Steer\"]').click();return true"),
      "click Research Steer")
    try await wait("second clarification added") {
      side.state.messages.last?.question == "Stop me\nFocus on 2" && side.running
    }
    try await wait("Stop returns after Steer clears draft") {
      await js(
        "return !!document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Stop\"]:enabled') && !document.querySelector('[data-pane=\"research\"] footer [data-testid=\"send\"]')"
      )
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] footer [aria-label=\"Stop\"]').click();return true"), "stop Research"
    )
    try await wait("stopped Research prompt retained") {
      side.state.stopped == "Stop me\nFocus on 2" && !side.running
    }
    try await wait("edit controls unlocked after stop") {
      await js(
        "const r=document.querySelector('[data-pane=\"research\"]'); return !!r.querySelector('[aria-label=\"Edit stopped message\"]') && !!r.querySelector('[aria-label=\"Edit message\"]:enabled')"
      )
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [aria-label=\"Edit stopped message\"]').click();return true"),
      "edit stopped prompt")
    try await wait("stopped message moved to composer") {
      await js("return document.querySelector('[data-pane=\"research\"] textarea').value==='Stop me\\nFocus on 2'")
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [aria-label=\"Edit message\"]').click();return true"),
      "edit Research question")
    try await wait("Research edit truncates native history") {
      side.state.messages.isEmpty && side.state.restored == "spoken"
    }
    try await wait("Research edit restores image, prompt and removes suffix") {
      await js(
        "const r=document.querySelector('[data-pane=\"research\"]'); return r.querySelector('textarea').value==='spoken' && !!r.querySelector('.attachments') && !r.querySelector('[data-testid=\"turn\"]')"
      )
    }
    panel.setContentSize(NSSize(width: 333, height: 440))
    try await wait("compact pane switcher visible") {
      await js("return innerWidth === 333 && !!document.querySelector('[data-testid=tab-quick]')")
    }
    collectPage()
    await job?.value
    try await wait("compact collection stays in front of Research") {
      await js("""
        const tab = document.querySelector('[data-testid=tab-research]');
        return tab?.getAttribute('aria-disabled') === 'true' && !document.querySelector('[data-pane=quick]').inert
          && !!document.querySelector('[data-testid=collection]');
        """)
    }
    cancelPages()
    try await wait("compact Research unlocks after discarding pages") {
      await js("return !document.querySelector('[data-testid=tab-research]').hasAttribute('aria-disabled')")
    }
    for pane in ["quick", "research"] {
      try check(await js("""
        const tab = document.querySelector('[data-testid=tab-\(pane)]');
        tab.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
        return true;
        """), "switch to \(pane) from the compact header")
      try await wait("compact \(pane) is the active paste target") {
        guard self.quickInFront == (pane == "quick"), self.activePane == pane else { return false }
        return await js("return !document.querySelector('[data-pane=\(pane)]').inert")
      }
      _ = clipboard.copyQuestion("", images: [sample])
      panel.makeFirstResponder(panelBridge.web)
      try check(try editShortcut(panel, "v", code: 9), "compact paste in \(pane)")
      try await wait("only the visible \(pane) receives the page") {
        !self.importing && !side.running && self.draftImages.count == 1
          && side.state.attachments.count == (pane == "quick" ? 1 : 2)
      }
    }
    path = "study-mic"
    try check(
      await js("return await webkit.messageHandlers.slipglassPanel.postMessage({type:'research.micStart'})"),
      "narrow Research dictation start")
    try await wait("narrow Research inline dictation bar fits without overflow") {
      await js("""
        const bar = document.querySelector('[data-pane="research"] [data-testid="dictation"][data-phase="recording"]');
        return !!bar && !!bar.querySelector('[data-testid="dictation-send"]:not(:disabled)')
          && document.documentElement.scrollWidth <= window.innerWidth;
        """)
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] [data-testid=\"dictation-send\"]').click();return true"),
      "Research dictation send button tap")
    try await wait("Research dictation send combines draft and submits immediately") {
      !side.dictating && !side.running && side.state.messages.count == 1
        && side.state.messages[0].question == "spoken dictated"
        && side.state.messages[0].answer.contains("Verified.") && side.state.draft.isEmpty
    }
    // Split view: Enter inside Research PageViewer must not submit Quick dictation;
    // focusing Quick's DictationBar and pressing Enter must submit exactly once.
    panel.setContentSize(NSSize(width: 860, height: 500))
    try await wait("split view with citation ready") {
      await js("return document.querySelector('[data-split=\"side\"]') !== null && !!document.querySelector('[data-pane=\"research\"] .cite')")
    }
    try check(
      await js("document.querySelector('[data-pane=\"research\"] .cite').click(); return true"),
      "open Research PageViewer in split view")
    try await wait("Research PageViewer visible") {
      await js("return !!document.querySelector('[data-pane=\"research\"] [data-testid=\"page-viewer\"]')")
    }
    path = "spoken"
    let quickStopsBefore = mic.stops
    let quickHistoryBefore = history.count
    dictate()
    await job?.value
    try await wait("Quick dictation ready alongside open Research PageViewer") {
      guard self.recording && self.dictating else { return false }
      return await js("return !!document.querySelector('[data-pane=\"quick\"] [data-testid=\"dictation\"][data-phase=\"recording\"]')")
    }
    try check(
      await js("""
        const viewer = document.querySelector('[data-pane="research"] [data-testid="page-viewer"]');
        viewer.tabIndex = -1;
        viewer.focus();
        if (document.activeElement !== viewer) return false;
        document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
        return true;
        """),
      "Enter inside Research PageViewer")
    try await Task.sleep(for: .milliseconds(60))
    try check(
      self.recording && self.dictating && mic.stops == quickStopsBefore,
      "Enter in Research PageViewer leaves Quick dictation recording")
    try check(
      await js("""
        const bar = document.querySelector('[data-pane="quick"] [data-testid="dictation"][data-phase="recording"]');
        bar.focus();
        if (document.activeElement !== bar) return false;
        document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
        return true;
        """),
      "focus Quick dictation bar and press Enter")
    try await wait("Enter on Quick dictation bar submits exactly once") {
      !self.recording && !self.dictating && !self.busy
        && mic.stops == quickStopsBefore + 1 && self.history.count == quickHistoryBefore + 1
    }
    // Restore Quick draft image consumed by submitting the dictation turn.
    _ = clipboard.copyQuestion("", images: [sample])
    panel.makeFirstResponder(panelBridge.web)
    try check(try editShortcut(panel, "v", code: 9), "restore Quick draft image after dictation send")
    try await wait("Quick draft image restored") { !self.importing && self.draftImages.count == 1 }
    try check(
      await js("document.querySelector('[aria-label=\"Back to Research\"]').click(); return true"),
      "close Research PageViewer")
    try await wait("Research PageViewer closed") {
      await js("return !document.querySelector('[data-testid=\"page-viewer\"]')")
    }
    panel.setContentSize(NSSize(width: 333, height: 440))
    try await wait("compact header restored") {
      await js("return innerWidth === 333 && !!document.querySelector('[aria-label=More]')")
    }
    try check(await js("""
      document.querySelector('[aria-label=More]').dispatchEvent(
        new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
      return true;
      """), "open More from compact header")
    try await wait("compact menu offers Close Research") {
      await js("return [...document.querySelectorAll('[role=menuitem]')].some(i => i.textContent.includes('Close Research'))")
    }
    try check(
      !floatingPill.isVisible,
      "floating pill remains hidden by default before Live Call starts")
    try check(
      await js("""
        [...document.querySelectorAll('[role=menuitem]')].find(i => i.textContent.includes('Close Research')).click();
        return true;
        """), "choose Close Research from More")
    try await wait("closing Research keeps the Quick draft") {
      self.research == nil && self.draftImages.count == 1
    }
  }
}

private final class MockLiveTranscriber: LiveTranscribing, @unchecked Sendable {
  private var onEvent: (@Sendable (LiveTranscriptEvent) -> Void)?
  private(set) var startedLanguage: LiveLanguage?
  private(set) var paused = false
  private(set) var stopped = false

  func start(
    language: LiveLanguage, contextTitle: String?,
    onEvent: @escaping @Sendable (LiveTranscriptEvent) -> Void
  ) throws {
    startedLanguage = language
    paused = false
    stopped = false
    self.onEvent = onEvent
    onEvent(.detectedLanguage(language == .auto ? "en" : language.rawValue))
  }

  func emitCommitted(_ text: String, audioStart: Double, audioEnd: Double) {
    onEvent?(.committed(text, audioStart: audioStart, audioEnd: audioEnd))
  }

  func push(samples: [Float], sampleRate: Double) {}
  func setPaused(_ paused: Bool) { self.paused = paused }
  func stop() {
    stopped = true
    onEvent = nil
  }
}

@MainActor private final class MockLiveAudioSource: LiveCallAudioSource {
  private(set) var startedBundleID: String?
  private(set) var stopped = false
  private var levelHandler: (@MainActor @Sendable (Double) -> Void)?

  func start(
    bundleID: String,
    onSamples: @escaping @Sendable ([Float], Double) -> Void,
    onLevel: (@MainActor @Sendable (Double) -> Void)?,
    interrupted: @escaping @MainActor @Sendable () -> Void
  ) async throws {
    startedBundleID = bundleID
    stopped = false
    levelHandler = onLevel
    onLevel?(0.65)
  }

  func stop() {
    stopped = true
    levelHandler = nil
  }
}

extension Assistant {
  private func checkLiveCall(
    press: @MainActor (KeyboardShortcuts.Name) throws -> Void,
    export: @MainActor (NSWindow, String) async throws -> Void,
    check: (Bool, String) throws -> Void
  ) async throws {
    // Unknown floatingBar and liveLanguage raw values decode safely to defaults,
    // and valid choices survive JSON encode/decode round-trips.
    let unknownJSON = try JSONSerialization.data(withJSONObject: [
      "floatingBar": "unknownFutureMode",
      "liveLanguage": "xx-ZZ",
      "codexModel": "gpt-6.3-astra",
    ])
    let decoded = try JSONDecoder().decode(Settings.self, from: unknownJSON)
    try check(
      decoded.floatingBarMode == .liveCall && decoded.liveCallLanguage == .auto,
      "unknown floatingBar and liveLanguage values decode safely to defaults")
    var persisted = Settings()
    persisted.floatingBar = .always
    persisted.liveLanguage = .ukrainian
    let roundTrip = try JSONDecoder().decode(
      Settings.self, from: try JSONEncoder().encode(persisted))
    try check(
      roundTrip.floatingBarMode == .always && roundTrip.liveCallLanguage == .ukrainian,
      "floatingBar and liveLanguage survive Settings encode/decode round-trip")

    let savedTranscriber = liveCall.makeTranscriber
    let savedAudio = liveCall.makeAudio
    let savedEnsure = liveCall.ensureModelsOverride
    let savedCheckAccess = setup.checkAccess
    let savedAPI = apiProvider
    let savedHistory = history
    var mockTranscriber = MockLiveTranscriber()
    var mockAudio = MockLiveAudioSource()
    liveCall.makeTranscriber = {
      let next = MockLiveTranscriber()
      mockTranscriber = next
      return next
    }
    liveCall.makeAudio = {
      let next = MockLiveAudioSource()
      mockAudio = next
      return next
    }
    liveCall.ensureModelsOverride = { _, onProgress in
      onProgress(0.5, "Downloading speech models…")
      onProgress(1.0, "Ready")
    }
    setup.checkAccess = { true }
    setup.refreshAccess()
    let liveSessionConfig = URLSessionConfiguration.ephemeral
    liveSessionConfig.protocolClasses = [ReplyFixture.self]
    let liveSession = URLSession(configuration: liveSessionConfig)
    defer {
      liveSession.invalidateAndCancel()
      stopLiveCall()
      var restore = settings
      restore.floatingBar = .liveCall
      restore.extraCaptureProtection = false
      apply(restore)
      liveCall.makeTranscriber = savedTranscriber
      liveCall.makeAudio = savedAudio
      liveCall.ensureModelsOverride = savedEnsure
      setup.checkAccess = savedCheckAccess
      setup.refreshAccess()
      apiProvider = savedAPI
      history = savedHistory
      while !draftImages.isEmpty { removeDraftImage(at: 0) }
    }

    // Default floatingBarMode (.liveCall) keeps the floating pill hidden when idle.
    try check(!floatingPill.isVisible, "floating pill stays hidden when idle in During Live Call mode")

    // Switching Floating bar to Always shows the idle quick bar without clearing Quick chat.
    let historyBefore = history.count
    var alwaysBar = settings
    alwaysBar.floatingBar = .always
    apply(alwaysBar)
    try check(
      floatingPill.isVisible && floatingPill.sharingType == .none
        && history.count == historyBefore,
      "Always floating bar shows protected idle pill without clearing Quick chat")
    floatingPill.appearance = NSAppearance(named: .aqua)
    await Task.yield()
    try await export(floatingPill, "pill-idle")
    floatingPill.appearance = NSAppearance(named: .darkAqua)
    await Task.yield()
    try await export(floatingPill, "pill-idle-dark")
    floatingPill.appearance = NSAppearance(named: .aqua)

    var liveOnlyBar = settings
    liveOnlyBar.floatingBar = .liveCall
    apply(liveOnlyBar)
    try check(!floatingPill.isVisible, "switching floating bar back to During Live Call hides idle pill")

    // Start Live Call via Option-L shortcut -> pill appears, menu updates, background updates defer.
    panel.orderOut(nil)
    try press(.toggleLiveCall)
    for _ in 0..<40 where !liveCall.isRunningAudio {
      try await Task.sleep(for: .milliseconds(25))
    }
    try check(
      liveCall.isRunningAudio && floatingPill.isVisible && shouldDeferBackgroundUpdateCheck
        && mockAudio.startedBundleID == settings.source && mockTranscriber.startedLanguage == settings.liveCallLanguage,
      "Option L starts Live Call, displays floating pill, and defers background updates")
    try check(
      item?.menu?.items.contains(where: { $0.title.contains("Stop Live Call") }) == true
        && item?.menu?.items.contains(where: { $0.title.contains("Answer Live Call") }) == true,
      "menu bar exposes Answer Live Call and Stop Live Call while active")
    floatingPill.appearance = NSAppearance(named: .aqua)
    await Task.yield()
    try await export(floatingPill, "pill-live")
    floatingPill.appearance = NSAppearance(named: .darkAqua)
    await Task.yield()
    try await export(floatingPill, "pill-live-dark")
    floatingPill.appearance = NSAppearance(named: .aqua)

    // Inject transcript, verify active Answer pill screenshots (light & dark),
    // and press Option-S inside Live Call -> instant Quick answer without leaking prior Quick
    // history/screenshots (S1) and without discarding unsent Quick draft images (S3).
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let samplePNG = rep.representation(using: .png, properties: [:])!
    history.append(Exchange(
      question: .combined("PRIOR_QUICK_SECRET", images: [samplePNG]),
      answer: "Prior answer"))
    _ = clipboard.copyQuestion("", images: [samplePNG])
    try check(pasteImages(into: nil), "paste unsent draft image before Live Call answer")
    await job?.value
    let attachedDraft = draftImages
    try check(attachedDraft.count == 1, "Quick draft holds one unsent image")
    apiProvider = { _ in
      try HTTPProvider(
        base: "https://example.org/live-only", model: "fixture", key: "fixture",
        session: liveSession)
    }
    liveCall.injectTranscriptForTesting("How does ARC prevent retain cycles in Swift?")
    try check(liveCall.state.hasSpeech, "Live Call transcript marks speech ready")
    floatingPill.appearance = NSAppearance(named: .aqua)
    await Task.yield()
    try await export(floatingPill, "pill-live-ready")
    floatingPill.appearance = NSAppearance(named: .darkAqua)
    await Task.yield()
    try await export(floatingPill, "pill-live-ready-dark")
    floatingPill.appearance = NSAppearance(named: .aqua)
    let turnsBefore = history.count
    try press(.askCall)
    await job?.value
    try check(
      liveCall.isRunningAudio && panel.isVisible && history.count == turnsBefore + 1
        && history.last?.userText.contains("ARC prevent retain cycles") == true
        && history.last?.answer.contains("weak or unowned") == true
        && draftImages == attachedDraft,
      "Option S inside Live Call sends only the live excerpt without prior history/images and preserves unsent draft images")

    // Steering / clarification restart during Live Call must preserve Live Call isolation
    // (no prior Quick history or screenshots) and keep unsent Quick draft images intact (S1, S3).
    apiProvider = { _ in
      try HTTPProvider(
        base: "https://example.org/live-steer", model: "fixture", key: "fixture",
        session: liveSession)
    }
    var firstLiveSteerReceived = false
    ReplyFixture.onLiveSteerStarted = { firstLiveSteerReceived = true }
    defer { ReplyFixture.onLiveSteerStarted = nil }
    liveCall.injectTranscriptForTesting("Explain ARC prevent retain cycles again")
    try press(.askCall)
    for _ in 0..<50 where !firstLiveSteerReceived {
      try await Task.sleep(for: .milliseconds(10))
    }
    try check(
      firstLiveSteerReceived && self.busy && self.acceptsSteer,
      "Live Call first HTTP request reached provider and accepts steering")
    draft = "Keep it one sentence"
    try check(submit(), "steer Live Call answer via restartWithClarification")
    await job?.value
    try check(
      history.last?.answer.contains("Weak breaks cycles.") == true
        && history.last?.userText.contains("Keep it one sentence") == true
        && draftImages == attachedDraft,
      "Live Call steering retry sends no prior Quick history/images and preserves draft images")

    // Live Call answer failure must keep both unrelated Quick text draft AND draft images intact,
    // putting the interrupted call question into stoppedPrompt separately, and editStopped must not
    // overwrite Quick's non-empty draft while resendStopped retries cleanly (S3).
    draft = "My unrelated Quick draft"
    apiProvider = { _ in throw AssistantError("Synthetic live error") }
    liveCall.injectTranscriptForTesting("Follow-up spoken question that errors")
    try press(.askCall)
    await job?.value
    try check(
      draftImages == attachedDraft && draft == "My unrelated Quick draft"
        && stoppedPrompt.contains("Follow-up spoken question that errors")
        && problem == "Synthetic live error",
      "failed Live Call answer preserves unrelated Quick draft and images while isolating interrupted speech")
    editStopped()
    try check(
      draft == "My unrelated Quick draft" && draftImages == attachedDraft
        && stoppedPrompt.contains("Follow-up spoken question that errors"),
      "editStopped does not overwrite non-empty Quick draft or mix with draft images")
    apiProvider = { _ in
      try HTTPProvider(
        base: "https://example.org/live-only", model: "fixture", key: "fixture",
        session: liveSession)
    }
    try check(
      resendStopped("How does ARC prevent retain cycles in Swift?"),
      "resendStopped sends edited stopped Live Call prompt separately")
    await job?.value
    try check(
      draft == "My unrelated Quick draft" && draftImages == attachedDraft
        && stoppedPrompt.isEmpty && history.last?.answer.contains("weak or unowned") == true,
      "resendStopped preserves Quick draft/images and sends without leaking Quick history")
    draft = ""
    problem = nil
    apiProvider = savedAPI
    try await waitWeb(
      panelBridge.web,
      "return !!document.querySelector('[data-testid=\"live-call-chip\"]');")
    try check(true, "Quick header displays live call chip while active")

    // Pause, verify timer still prunes expired partial while paused (S2),
    // switch speech language while paused, and verify transcript + pause state persist.
    liveCall.togglePause()
    try check(liveCall.state.isPaused && mockTranscriber.paused, "pause stops transcriber ingestion cleanly")
    var expiring = LiveTranscriptBuffer(retentionSeconds: 0.5, maxCharacters: 4000)
    expiring.updatePartial("Expiring paused partial", at: 0)
    liveCall.setTranscriptForTesting(expiring)
    try check(liveCall.state.hasSpeech, "paused Live Call initially sees partial speech")
    for _ in 0..<25 where liveCall.state.hasSpeech {
      try await Task.sleep(for: .milliseconds(100))
    }
    try check(
      liveCall.state.isPaused && !liveCall.state.hasSpeech,
      "paused Live Call prunes expired speech on timer tick and clears ready indicator")
    liveCall.setTranscriptForTesting(LiveTranscriptBuffer())
    liveCall.injectTranscriptForTesting("Preserved across language switch")
    floatingPill.appearance = NSAppearance(named: .aqua)
    await Task.yield()
    try await export(floatingPill, "pill-paused")
    liveCall.switchLanguage(.ukrainian)
    for _ in 0..<40 where !liveCall.isRunningAudio {
      try await Task.sleep(for: .milliseconds(25))
    }
    try check(
      liveCall.state.isPaused && mockTranscriber.paused && mockTranscriber.startedLanguage == .ukrainian
        && liveCall.state.hasSpeech,
      "switching speech language while paused preserves transcript and pause state")

    // Changing Call audio source in Settings while paused preserves pause state (S4).
    let prevSource = settings.source
    var switchedSource = settings
    switchedSource.source = prevSource == CallAudio.systemSource ? "us.zoom.xos" : CallAudio.systemSource
    apply(switchedSource)
    for _ in 0..<40 where !liveCall.isRunningAudio {
      try await Task.sleep(for: .milliseconds(25))
    }
    try check(
      liveCall.state.isPaused && mockTranscriber.paused && mockAudio.startedBundleID == switchedSource.source,
      "changing audio source while paused preserves pause state")
    liveCall.togglePause()
    try check(!liveCall.state.isPaused && !mockTranscriber.paused, "resume restarts transcriber ingestion")

    // Switching language after buffer expiry must keep audio timeline strictly past
    // lastAnsweredAudioAt so fresh speech still lights up Answer ready (S5).
    var expiredAfterAnswer = LiveTranscriptBuffer(retentionSeconds: 90, maxCharacters: 4000)
    expiredAfterAnswer.markAnswered(at: 120, audioAt: 120)
    liveCall.setTranscriptForTesting(expiredAfterAnswer)
    liveCall.switchLanguage(.russian)
    for _ in 0..<40 where !liveCall.isRunningAudio {
      try await Task.sleep(for: .milliseconds(25))
    }
    mockTranscriber.emitCommitted("Fresh speech after language switch", audioStart: 0.5, audioEnd: 1.5)
    for _ in 0..<20 where !liveCall.transcript.hasNewSpeechSinceAnswer {
      try await Task.sleep(for: .milliseconds(15))
    }
    try check(
      liveCall.transcript.hasNewSpeechSinceAnswer,
      "language switch after expired buffer keeps new audio timestamps ahead of lastAnsweredAudioAt")

    // Opt-in extraCaptureProtection propagates to the floating pill too.
    var protected = settings
    protected.extraCaptureProtection = true
    apply(protected)
    try check(
      (floatingPill.contentView as? CaptureShield)?.extraCaptureProtection == true,
      "floating pill inherits opt-in Extra capture protection")
    protected.extraCaptureProtection = false
    apply(protected)
    try check(
      (floatingPill.contentView as? CaptureShield)?.extraCaptureProtection == false,
      "floating pill clears Extra capture protection when disabled")

    // Stop Live Call via Option-L -> hides pill, rotates session token, stops audio/transcriber.
    let firstRunToken = liveCall.sessionToken
    try press(.toggleLiveCall)
    try check(
      !liveCall.isActive && !floatingPill.isVisible && mockAudio.stopped && mockTranscriber.stopped
        && liveCall.sessionToken != firstRunToken
        && !shouldDeferBackgroundUpdateCheck
        && item?.menu?.items.contains(where: { $0.title.contains("Start Live Call") }) == true,
      "Option L stops Live Call, rotates session token, hides pill, cleans up audio/transcriber, and restores menu bar")

    // Screen lock / pause during downloading or starting keeps Live Call paused once connected (S4).
    liveCall.ensureModelsOverride = { _, onProgress in
      onProgress(0.3, "Downloading…")
      try? await Task.sleep(for: .milliseconds(120))
      onProgress(1.0, "Ready")
    }
    try press(.toggleLiveCall)
    try await Task.sleep(for: .milliseconds(25))
    liveCall.pauseIfListening()
    for _ in 0..<40 where !liveCall.isRunningAudio {
      try await Task.sleep(for: .milliseconds(25))
    }
    try check(
      liveCall.state.isPaused && mockTranscriber.paused,
      "pausing during model download keeps Live Call paused after startup finishes")
    stopLiveCall()

    // Partially downloaded models still show Remove button in Settings -> Sharing (S7).
    let partialStoreDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("slipglass-partial-models-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: partialStoreDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: partialStoreDir) }
    try Data(repeating: 0x11, count: 2_000_000).write(
      to: partialStoreDir.appendingPathComponent("silero_vad.onnx"))
    let partialStore = TinyASRModelStore(directory: partialStoreDir)
    let partialController = SettingsController(
      settings: settings, setup: setup, updater: updater, modelStore: partialStore,
      extraCaptureProtection: false, initialTab: "sharing", mode: "settings")
    defer {
      partialController.window.close()
      partialController.shutdown()
    }
    partialController.present()
    try await waitWeb(
      partialController.web,
      """
      const text = document.body.innerText;
      const buttons = [...document.querySelectorAll('button')];
      return text.includes('Partially downloaded') && buttons.some(b => b.textContent.trim() === 'Remove');
      """)
    try check(true, "Settings -> Sharing exposes Remove when speech models are partially downloaded")
  }
}
