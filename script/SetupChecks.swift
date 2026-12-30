import AppKit
import Carbon
import KeyboardShortcuts

@MainActor func export(_ window: NSWindow, _ name: String) throws {
  guard let view = window.contentView else { throw CocoaError(.coderInvalidValue) }
  view.layoutSubtreeIfNeeded()
  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
  view.cacheDisplay(in: view.bounds, to: rep)
  let data = rep.representation(using: .png, properties: [:])!
  try data.write(
    to: Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name + ".png"))
}

// Exercise the application Carbon handler within the QA process.
// Neither a system-wide event nor Accessibility permission is needed.
@MainActor private func dispatchPress(_ id: UInt32) throws {
  var event: EventRef?
  guard
    CreateEvent(
      nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(), 0,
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
  for code in [kVK_ANSI_A, kVK_ANSI_Z, kVK_ANSI_S] {
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(
      UInt32(code), UInt32(optionKey),
      EventHotKeyID(signature: 0x4c55_4d41, id: UInt32(code + 1)), GetApplicationEventTarget(),
      UInt32(kEventHotKeyExclusive), &ref)
    if let ref { UnregisterEventHotKey(ref) }
    guard status == eventHotKeyExistsErr else { exit(1) }
  }
  exit(0)
}

extension Assistant {
  func runSetupChecks() {
    precondition(Bundle.main.bundleIdentifier == "app.lumakey.qa.setup")
    let directory = Bundle.main.bundleURL.deletingLastPathComponent()
    UserDefaults.standard.removePersistentDomain(forName: "app.lumakey.qa.setup")
    Task { @MainActor in
      var report = ""
      defer {
        try? Data(report.utf8).write(to: directory.appendingPathComponent("report"))
        NSApp.terminate(nil)
      }
      do {
        func check(_ condition: Bool, _ title: String) throws {
          report += (condition ? "PASS " : "FAIL ") + title + "\n"
          if !condition { throw CocoaError(.coderInvalidValue) }
        }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
          UInt32(kVK_ANSI_A), UInt32(optionKey), EventHotKeyID(signature: 0x4c55_4d41, id: 1),
          GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
        try check(status == noErr, "reserve Option A")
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
        await Task.yield()
        try export(editor, "conflict")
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
        try export(editor, "setup")
        editor.appearance = NSAppearance(named: .darkAqua)
        await Task.yield()
        try export(editor, "setup-dark")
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
        try check(setup.lastPress?.contains("⌥") == true, "Carbon key-down receipt")
        try check(setup.tested == .askScreen && !busy, "shortcut test never starts capture")
        await Task.yield()
        try export(editor, "keys")
        var draft = Settings()
        draft.instructions = "Synthetic persistence check"
        var savedBeforePrompt = false
        setup.checkAccess = { false }
        setup.promptForAccess = { savedBeforePrompt = Settings.load() == draft }
        try commit(draft, key: "", requestAccess: true)
        try check(savedBeforePrompt, "settings persisted before permission prompt")
        try check(prefs?.isVisible == true, "denied access keeps recovery visible")
        screen()
        voice()
        try check(!busy && prefs?.isVisible == true, "menu commands preserve setup drafts")
        try commit(draft, key: "", requestAccess: false)
        try check(Settings.load() == draft, "save without permission round trips")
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
          EventHotKeyID(signature: 0x4c55_4d41, id: 2), GetApplicationEventTarget(),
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
        setup.shortcuts.stop()
        try check(
          SetupStatus.names.allSatisfy { setup.shortcuts.eventID(for: $0) == nil },
          "shutdown releases keys")
        report += "PASS complete\n"
      } catch { report += "FAIL suite\n" }
    }
  }
}
