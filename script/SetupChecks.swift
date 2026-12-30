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

// Exercise the pinned KeyboardShortcuts Carbon handler within the QA process.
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
  var key = EventHotKeyID(signature: 1_397_967_699, id: id)
  guard
    SetEventParameter(
      event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID),
      MemoryLayout<EventHotKeyID>.size, &key) == noErr
  else {
    throw CocoaError(.coderInvalidValue)
  }
  SendEventToEventTarget(event, GetEventDispatcherTarget())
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
          GetEventDispatcherTarget(), 0, &ref)
        try check(status == noErr, "reserve Option A")
        registerShortcuts()
        preferences()
        guard let editor = prefs else { throw CocoaError(.coderInvalidValue) }
        try check(setup.unavailable.contains(.askScreen), "report unavailable shortcut")
        try check(
          item?.menu?.items.first?.title.contains("⌥") == false,
          "menu does not promise a broken shortcut")
        editor.appearance = NSAppearance(named: .aqua)
        await Task.yield()
        try export(editor, "conflict")
        setup.replace(.askScreen)
        try check(KeyboardShortcuts.isEnabled(for: .askScreen), "alternate shortcut")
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
        var screenID: UInt32?
        for id: UInt32 in 1...16 {
          try dispatchPress(id)
          if setup.tested == .askScreen {
            screenID = id
            break
          }
        }
        try check(screenID != nil, "Carbon key-down reaches screen handler")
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
          prefs == nil && KeyboardShortcuts.isEnabled(for: .askScreen),
          "registration survives saving")

        try dispatchPress(screenID!)
        try check(prefs?.isVisible == true && !busy, "missing access opens setup without capture")
        prefs?.close()
        voice()
        try check(prefs?.isVisible == true && !busy, "missing access blocks recording")
        // Exercise the permitted path without screen pixels, Keychain or a provider.
        setup.checkAccess = { true }
        capture = { _ in throw CocoaError(.userCancelled) }
        apply(Settings(api: true))
        try dispatchPress(screenID!)
        try check(
          panel.isVisible && busy && prefs == nil, "screen shortcut immediately shows the panel")
        await job?.value
        try check(panel.isVisible && problem != nil, "capture errors stay visible")
        cancel()
        panel.setFrameOrigin(NSPoint(x: -100000, y: -100000))
        handleShortcut(.toggleAnswer)
        try check(
          panel.isVisible
            && NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }),
          "recover off-screen panel")
        handleShortcut(.toggleAnswer)
        try check(!panel.isVisible, "hide panel")
        recording = true
        preferences()
        try check(
          prefs?.isVisible != true && panel.isVisible,
          "recording stays in control of the stop shortcut")
        recording = false
        cancel()
        let center = NotificationCenter.default
        center.post(name: NSMenu.didBeginTrackingNotification, object: item?.menu)
        var collision: EventHotKeyRef?
        let collisionStatus = RegisterEventHotKey(
          UInt32(kVK_ANSI_A), UInt32(optionKey), EventHotKeyID(signature: 0x4c55_4d41, id: 2),
          GetEventDispatcherTarget(), 0, &collision)
        center.post(name: NSMenu.didEndTrackingNotification, object: item?.menu)
        try check(collisionStatus == noErr, "shortcut taken during menu tracking")
        await Task.yield()
        try check(
          setup.unavailable.contains(.askScreen)
            && item?.menu?.items.first?.title.contains("недоступно") == true,
          "menu reports lost registration")
        if let collision { UnregisterEventHotKey(collision) }
        setup.retry()
        try check(setup.unavailable.isEmpty, "recover after menu registration loss")
        report += "PASS complete\n"
      } catch { report += "FAIL suite\n" }
    }
  }
}
