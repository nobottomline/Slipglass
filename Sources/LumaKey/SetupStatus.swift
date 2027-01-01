import AppKit
import AVFoundation
import KeyboardShortcuts

@MainActor
final class SetupStatus: ObservableObject {
  typealias Name = KeyboardShortcuts.Name
  static let names: [Name] = [.askScreen, .collectPage, .askRegion, .askCall, .toggleAnswer]

  enum MicAccess: String {
    case allowed
    case notDetermined
    case denied
  }

  let shortcuts = GlobalShortcuts()
  private var editing = false
  private(set) var lastPress: String?
  func received(_ name: Name) {
    guard let label = labels[name] else { return }
    lastPress = label + " · " + Date.now.formatted(.dateTime.hour().minute().second())
  }

  func editShortcut(_ active: Bool) {
    guard active != editing else { return }
    editing = active
    if active { shortcuts.releaseKeys() } else { retry() }
  }

  @Published var screenAllowed = false
  @Published var requested = false
  @Published var micStatus: MicAccess = .notDetermined
  @Published var tested: Name?
  @Published private(set) var unavailable = Set<Name>()
  @Published private(set) var labels = [Name: String]()
  var checkAccess: () -> Bool = { CGPreflightScreenCaptureAccess() }
  var promptForAccess: () -> Void = { _ = CGRequestScreenCaptureAccess() }
  var openScreenSettings: () -> Void = {
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    {
      NSWorkspace.shared.open(url)
    }
  }
  var checkMicStatus: () -> MicAccess = {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: .allowed
    case .notDetermined: .notDetermined
    case .denied, .restricted: .denied
    @unknown default: .denied
    }
  }
  var requestMicAccess: (@escaping @MainActor (Bool) -> Void) -> Void = { completion in
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      completion(true)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .audio) { granted in
        Task { @MainActor in completion(granted) }
      }
    case .denied, .restricted:
      if let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
      {
        NSWorkspace.shared.open(url)
      }
      completion(false)
    @unknown default:
      completion(false)
    }
  }
  var changed: (() -> Void)?

  func refreshAccess() {
    screenAllowed = checkAccess()
    micStatus = checkMicStatus()
  }

  func requestAccess() {
    refreshAccess()
    guard !screenAllowed else { return }
    if requested {
      openScreenSettings()
    } else {
      requested = true
      promptForAccess()
      refreshAccess()
    }
  }

  func requestMicPermission(completion: (@MainActor () -> Void)? = nil) {
    refreshAccess()
    guard micStatus != .allowed else {
      completion?()
      return
    }
    requestMicAccess { [weak self] _ in
      guard let self else { return }
      self.refreshAccess()
      self.changed?()
      completion?()
    }
  }

  func refreshKeys() {
    guard !editing else { return }
    // An existing assignment wins over a newly introduced default on upgrade.
    let assigned = Self.names.filter { $0.shortcut != $0.initialShortcut }
    let defaults = Self.names.filter { $0.shortcut == $0.initialShortcut }
    var taken = Set<KeyboardShortcuts.Shortcut>()
    shortcuts.register((assigned + defaults).filter { name in
      guard let shortcut = name.shortcut else { return false }
      return taken.insert(shortcut).inserted
    })
    var failed = Set<Name>()
    var keys = [Name: String]()
    for name in Self.names {
      guard let shortcut = name.shortcut else { continue }
      keys[name] = shortcut.description
      if shortcuts.eventID(for: name) == nil {
        failed.insert(name)
      }
    }
    if keys != labels || failed != unavailable {
      labels = keys
      unavailable = failed
      tested = nil
    }
  }

  func duplicate(_ shortcut: KeyboardShortcuts.Shortcut, for name: Name) -> Bool {
    Self.names.contains { $0 != name && $0.shortcut == shortcut }
  }

  func retry() {
    shortcuts.releaseKeys()
    refreshKeys()
    changed?()
  }

  func alternative(for name: Name) -> KeyboardShortcuts.Shortcut? {
    guard let initial = name.initialShortcut, let key = initial.key else { return nil }
    let candidate = KeyboardShortcuts.Shortcut(key, modifiers: initial.modifiers.union(.control))
    return candidate != name.shortcut && !duplicate(candidate, for: name) ? candidate : nil
  }

  func replace(_ name: Name) {
    guard let candidate = alternative(for: name) else { return }
    KeyboardShortcuts.setShortcut(candidate, for: name)
    retry()
  }
}
