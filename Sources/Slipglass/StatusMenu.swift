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

  func observeZoom() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(zoomVisibilityChanged(_:)),
      name: NSWorkspace.didLaunchApplicationNotification, object: nil)
    center.addObserver(
      self, selector: #selector(zoomVisibilityChanged(_:)),
      name: NSWorkspace.didTerminateApplicationNotification, object: nil)
  }

  @objc private func zoomVisibilityChanged(_ event: Notification) {
    guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app.bundleIdentifier == "us.zoom.xos" || isTestZoom(app)
    else { return }
    menu()
  }

  private func isTestZoom(_ app: NSRunningApplication) -> Bool {
    #if SETUP_CHECK
      return app == .current
    #else
      return false
    #endif
  }

  func menu() {
    let visible: Bool
    switch settings.menuIcon ?? .always {
    case .always: visible = true
    case .outsideZoom: visible = runningZoom == nil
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
    let activeRecord = recording || liveCall.isRunningAudio
    item?.button?.image = NSImage(
      systemSymbolName: activeRecord ? "record.circle.fill" : "square.stack.3d.up.fill",
      accessibilityDescription: "Slipglass")
    item?.button?.contentTintColor = recording ? .systemRed : (liveCall.isRunningAudio ? .systemTeal : nil)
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
    } else if liveCall.isActive {
      if liveCall.isRunningAudio {
        add("Answer Live Call", #selector(answerLiveCallAction), .askCall)
      }
      add("Stop Live Call", #selector(toggleLiveCallAction), .toggleLiveCall)
    } else if !collecting && audio == nil && !dictating && window == nil {
      add("Record Question · " + settings.call, #selector(voice), .askCall)
      add("Start Live Call", #selector(toggleLiveCallAction), .toggleLiveCall)
    }
    if !setup.unavailable.isEmpty && audio == nil && !recording {
      add("Check Shortcuts…", #selector(preferences))
    }
    if busy && !collecting { add(audio != nil ? "Cancel Recording" : "Cancel", #selector(cancel)) }
    add(panel.isVisible ? "Hide Answer" : "Show Answer", #selector(toggle), .toggleAnswer)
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
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
  }
}
