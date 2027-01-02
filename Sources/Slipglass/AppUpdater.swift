import AppKit
#if canImport(Sparkle) && !SETUP_CHECK
  import Sparkle
#endif

@MainActor
final class AppUpdater: NSObject {
  var shouldDeferBackgroundCheck: () -> Bool = { false }
  var onChange: (() -> Void)?
  var onWillRelaunchForUpdate: (() -> Void)?
  private(set) var availableUpdateVersion: String?
  private(set) var deferredBackgroundCheck = false
  private var installOnQuitVersion: String?

  #if canImport(Sparkle) && !SETUP_CHECK
    private var controller: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?
    private var started = false
  #else
    var onCheckForUpdates: (() -> Void)?
    var onBackgroundRetry: (() -> Void)?
  #endif

  nonisolated static func normalizedVersion(displayVersion: String, version: String) -> String? {
    let primary = displayVersion.trimmingCharacters(in: .whitespacesAndNewlines)
    let raw = primary.isEmpty ? version.trimmingCharacters(in: .whitespacesAndNewlines) : primary
    guard !raw.isEmpty else { return nil }
    if (raw.hasPrefix("v") || raw.hasPrefix("V")),
      raw.dropFirst().first?.isNumber == true
    {
      return String(raw.dropFirst())
    }
    return raw
  }

  var menuItemTitle: String {
    if let version = availableUpdateVersion {
      return "Update Available (\(version))…"
    }
    return "Check for Updates…"
  }

  var isConfigured: Bool {
    #if canImport(Sparkle) && !SETUP_CHECK
      return controller != nil
    #else
      return true
    #endif
  }

  var canCheckForUpdates: Bool {
    #if canImport(Sparkle) && !SETUP_CHECK
      return controller?.updater.canCheckForUpdates ?? false
    #else
      return true
    #endif
  }

  var automaticallyChecksForUpdates: Bool {
    #if canImport(Sparkle) && !SETUP_CHECK
      return controller?.updater.automaticallyChecksForUpdates ?? false
    #else
      return true
    #endif
  }

  func startIfEligible() {
    #if canImport(Sparkle) && !SETUP_CHECK
      guard !started else { return }
      guard Bundle.main.bundleIdentifier == "com.greatlove.slipglass",
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
        !feed.isEmpty,
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
        !key.isEmpty
      else { return }
      let standard = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
      do {
        try standard.updater.start()
      } catch {
        return
      }
      started = true
      controller = standard
      observation = standard.updater.observe(\.canCheckForUpdates, options: [.new]) {
        [weak self] _, _ in
        Task { @MainActor [weak self] in
          self?.onChange?()
        }
      }
      onChange?()
    #endif
  }

  func checkForUpdates() {
    deferredBackgroundCheck = false
    #if canImport(Sparkle) && !SETUP_CHECK
      if !started { startIfEligible() }
      guard let controller, controller.updater.canCheckForUpdates else { return }
      NSApp.activate(ignoringOtherApps: true)
      controller.checkForUpdates(nil)
    #else
      onCheckForUpdates?()
    #endif
  }

  func shouldAllowBackgroundCheck() -> Bool {
    if shouldDeferBackgroundCheck() {
      deferredBackgroundCheck = true
      return false
    }
    deferredBackgroundCheck = false
    return true
  }

  func recordAvailableUpdate(_ version: String?) {
    let next = version.flatMap { Self.normalizedVersion(displayVersion: $0, version: "") }
    guard availableUpdateVersion != next else { return }
    availableUpdateVersion = next
    onChange?()
  }

  func clearAvailableUpdate() {
    guard availableUpdateVersion != nil else { return }
    availableUpdateVersion = nil
    onChange?()
  }

  func recordInstallOnQuitUpdate(_ version: String?) {
    let next = version.flatMap { Self.normalizedVersion(displayVersion: $0, version: "") }
    installOnQuitVersion = next
    deferredBackgroundCheck = false
    recordAvailableUpdate(next)
  }

  func finishUpdateSession() {
    installOnQuitVersion = nil
    clearAvailableUpdate()
  }

  func willRelaunchForUpdate() {
    onWillRelaunchForUpdate?()
  }

  func finishUpdateCycle(isBackground: Bool, hadError: Bool) {
    if let queued = installOnQuitVersion {
      if isBackground {
        recordAvailableUpdate(queued)
        return
      }
      installOnQuitVersion = nil
    }
    _ = hadError
    clearAvailableUpdate()
  }

  func retryDeferredBackgroundCheckIfNeeded() {
    guard deferredBackgroundCheck, !shouldDeferBackgroundCheck() else { return }
    #if canImport(Sparkle) && !SETUP_CHECK
      guard let updater = controller?.updater else { return }
      guard updater.automaticallyChecksForUpdates else {
        deferredBackgroundCheck = false
        return
      }
      guard !updater.sessionInProgress else { return }
      deferredBackgroundCheck = false
      updater.checkForUpdatesInBackground()
    #else
      guard automaticallyChecksForUpdates else {
        deferredBackgroundCheck = false
        return
      }
      deferredBackgroundCheck = false
      onBackgroundRetry?()
    #endif
  }

  private nonisolated func onMain(_ body: @escaping @MainActor @Sendable () -> Void) {
    if Thread.isMainThread {
      MainActor.assumeIsolated(body)
    } else {
      DispatchQueue.main.async {
        MainActor.assumeIsolated(body)
      }
    }
  }
}

#if canImport(Sparkle) && !SETUP_CHECK
  extension AppUpdater: SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
      _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
      // Never pop Sparkle's unprotected window unprompted; it would appear in screen shares.
      false
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
      if updateCheck == .updatesInBackground && !shouldAllowBackgroundCheck() {
        throw NSError(
          domain: "com.greatlove.slipglass.updater", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey: "Deferred while busy or during setup."
          ])
      }
    }

    nonisolated func standardUserDriverWillShowModalAlert() {
      onMain {
        NSApp.activate(ignoringOtherApps: true)
      }
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
      _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
      let version = Self.normalizedVersion(
        displayVersion: update.displayVersionString, version: update.versionString)
      onMain { [weak self] in
        self?.deferredBackgroundCheck = false
        self?.recordAvailableUpdate(version)
        if handleShowingUpdate {
          NSApp.activate(ignoringOtherApps: true)
        }
      }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
      onMain { [weak self] in
        self?.finishUpdateSession()
      }
    }

    nonisolated func updater(
      _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
      immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
      let version = Self.normalizedVersion(
        displayVersion: item.displayVersionString, version: item.versionString)
      onMain { [weak self] in
        self?.recordInstallOnQuitUpdate(version)
      }
      return false
    }

    nonisolated func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
      onMain { [weak self] in
        self?.willRelaunchForUpdate()
      }
    }

    nonisolated func updater(
      _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
      error: (any Error)?
    ) {
      let isBackground = updateCheck == .updatesInBackground
      let hadError = error != nil
      onMain { [weak self] in
        self?.finishUpdateCycle(isBackground: isBackground, hadError: hadError)
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            self?.retryDeferredBackgroundCheckIfNeeded()
          }
        }
      }
    }
  }
#endif
