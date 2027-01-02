import AppKit
import KeyboardShortcuts

extension Assistant {
  var runningZoom: NSRunningApplication? {
    #if SETUP_CHECK
      return testZoom
    #else
      return NSRunningApplication.runningApplications(withBundleIdentifier: "us.zoom.xos")
        .first { !$0.isTerminated && $0.isFinishedLaunching }
    #endif
  }

  var compatible: Bool { settings.sharingMode == .always || zoomSession != nil }

  func observeZoom() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(zoomLaunched(_:)),
      name: NSWorkspace.didLaunchApplicationNotification, object: nil)
    center.addObserver(
      self, selector: #selector(zoomExited(_:)),
      name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    if settings.sharingMode == .always {
      setZoomSession(nil)
    } else if settings.sharingMode == .zoom, let app = runningZoom {
      setZoomSession(app)
    }
  }

  @objc private func zoomLaunched(_ event: Notification) {
    guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app == runningZoom, !app.isTerminated
    else { return }
    if settings.sharingMode == .zoom { setZoomSession(app) } else { menu() }
  }

  @objc private func zoomExited(_ event: Notification) {
    guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app == zoomSession || app.bundleIdentifier == "us.zoom.xos" || isTestZoom(app)
    else { return }
    if app == zoomSession { setZoomSession(nil) } else { menu() }
  }

  private func isTestZoom(_ app: NSRunningApplication) -> Bool {
    #if SETUP_CHECK
      return app == .current
    #else
      return false
    #endif
  }

  @objc func toggleZoom() {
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
    research != nil || hasChat || !draftImages.isEmpty || !draft.isEmpty || problem != nil || busy
      || recording || audio != nil
  }

  func confirmZoomSession(
    _ zoom: NSRunningApplication, ask: (NSAlert) -> NSApplication.ModalResponse
  ) {
    let alert = NSAlert()
    let existing = hasZoomContent
    let canClear = existing && !busy && !recording && audio == nil
    alert.messageText = "Enable Zoom mode?"
    alert.informativeText = """
      In Zoom, turn on “Use Mac System Picker for screen sharing”.

      Until you quit Zoom, the extra window mask is off. Other apps may capture your answers and settings.
      """
    if existing {
      alert.informativeText += "\n\nOpening the panel will show your current chat and draft."
    }
    alert.addButton(withTitle: existing ? "Enable with Current Chat" : "Enable")
    alert.addButton(withTitle: "Cancel")
    if canClear {
      alert.addButton(withTitle: "Clear Chat and Enable").hasDestructiveAction = true
    }
    let before = generation
    let previousDraft = draft
    let response = ask(alert)
    guard !zoom.isTerminated, existing == hasZoomContent,
      before == generation, previousDraft == draft
    else { return }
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
    if audio != nil || recording { cancelRecording() }
    panel.orderOut(nil)
    zoomSession = app
    (panel.contentView as? CaptureShield)?.setZoomCompatibility(compatible)
    settingsController?.setZoomCompatibility(compatible)
    menu()
    publishPanel()
  }

  func menu() {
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
        if !panel.isVisible && (audio != nil || recording) { cancelRecording() }
      }
      return
    }
    if item == nil { item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength) }
    item?.button?.image = NSImage(
      systemSymbolName: recording ? "record.circle.fill" : "square.stack.3d.up.fill",
      accessibilityDescription: "Slipglass")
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
        entry.title += setup.unavailable.contains(key) ? "    · unavailable" : "    " + combo
      }
    }
    if audio == nil && !recording {
      let capture = settings.display ? "Capture Display" : "Capture Active Window"
      add(collecting ? "Send Pages" : capture, #selector(screen), .askScreen)
      add("Add a Page", #selector(collectPage), .collectPage)
      add("Select an Area…", #selector(selectRegion), .askRegion)
      if collecting { add("Cancel Collection", #selector(cancelPages)) }
    }
    if recording {
      add(dictating ? "Transcribe" : "Stop and Send", #selector(stopRecording))
    } else if !collecting && audio == nil && !dictating && window == nil {
      add("Record Question · " + settings.call, #selector(voice), .askCall)
    }
    if !setup.unavailable.isEmpty && audio == nil && !recording {
      add("Check Shortcuts…", #selector(preferences))
    }
    if busy && !collecting { add(audio != nil ? "Cancel Recording" : "Cancel", #selector(cancel)) }
    add(panel.isVisible ? "Hide Answer" : "Show Answer", #selector(toggle), .toggleAnswer)
    menu.addItem(.separator())
    if settings.sharingMode != .always && (zoomSession != nil || runningZoom != nil) {
      add("Zoom Mode" + (zoomSession == nil ? "…" : ""), #selector(toggleZoom))
      menu.items.last?.state = zoomSession == nil ? .off : .on
      menu.addItem(.separator())
    }
    let last = setup.lastPress.map { "Received " + $0 } ?? "No shortcuts pressed yet"
    menu.addItem(withTitle: last, action: nil, keyEquivalent: "")
    add("Reconnect Shortcuts", #selector(refreshShortcuts))
    menu.addItem(.separator())
    if audio == nil && !recording {
      add("Settings…", #selector(preferences))
      if updater.isConfigured {
        let updateItem = menu.addItem(
          withTitle: updater.menuItemTitle, action: #selector(checkForUpdates), keyEquivalent: "")
        updateItem.target = self
        updateItem.isEnabled = updater.canCheckForUpdates
      }
    } else {
      add("Show Recording", #selector(preferences))
    }
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.2"
    menu.addItem(withTitle: "Slipglass \(version)", action: nil, keyEquivalent: "")
    menu.addItem(
      withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
  }
}
