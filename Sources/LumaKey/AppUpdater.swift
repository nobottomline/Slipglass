import AppKit
#if canImport(Sparkle) && !SETUP_CHECK
  import Sparkle
#endif

@MainActor
final class AppUpdater: NSObject {
  var shouldDeferBackgroundCheck: () -> Bool = { false }
  var onChange: (() -> Void)?

  #if canImport(Sparkle) && !SETUP_CHECK
    private var controller: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?
    private var started = false
  #else
    var onCheckForUpdates: (() -> Void)?
  #endif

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
    #if canImport(Sparkle) && !SETUP_CHECK
      if !started { startIfEligible() }
      guard let controller, controller.updater.canCheckForUpdates else { return }
      NSApp.activate(ignoringOtherApps: true)
      controller.checkForUpdates(nil)
    #else
      onCheckForUpdates?()
    #endif
  }
}

#if canImport(Sparkle) && !SETUP_CHECK
  extension AppUpdater: SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
      if updateCheck == .updatesInBackground && shouldDeferBackgroundCheck() {
        throw NSError(
          domain: "com.greatlove.slipglass.updater", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey: "Deferred while busy, screen sharing, or during setup."
          ])
      }
    }

    nonisolated func standardUserDriverWillShowModalAlert() {
      Task { @MainActor in
        NSApp.activate(ignoringOtherApps: true)
      }
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
      _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
      if handleShowingUpdate {
        Task { @MainActor in
          NSApp.activate(ignoringOtherApps: true)
        }
      }
    }
  }
#endif
