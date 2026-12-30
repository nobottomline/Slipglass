import AppKit
import KeyboardShortcuts

@MainActor
final class SetupStatus: ObservableObject {
  typealias Name = KeyboardShortcuts.Name
  static let names: [Name] = [.askScreen, .askCall, .toggleAnswer]

  @Published var screenAllowed = false
  @Published var requested = false
  @Published var tested: Name?
  @Published private(set) var unavailable = Set<Name>()
  @Published private(set) var labels = [Name: String]()
  var checkAccess: () -> Bool = { CGPreflightScreenCaptureAccess() }
  var promptForAccess: () -> Void = { _ = CGRequestScreenCaptureAccess() }
  var changed: (() -> Void)?

  func refreshAccess() {
    screenAllowed = checkAccess()
  }

  func requestAccess() {
    refreshAccess()
    guard !screenAllowed else { return }
    if requested {
      if let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
      {
        NSWorkspace.shared.open(url)
      }
    } else {
      requested = true
      promptForAccess()
      refreshAccess()
    }
  }

  func refreshKeys() {
    var failed = Set<Name>()
    var keys = [Name: String]()
    for name in Self.names {
      guard let shortcut = name.shortcut else { continue }
      keys[name] = shortcut.description
      if !KeyboardShortcuts.isEnabled(for: name) || duplicate(shortcut, for: name) {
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
    KeyboardShortcuts.enable(Self.names)
    refreshKeys()
    changed?()
  }

  func replace(_ name: Name) {
    guard let key = name.initialShortcut?.key else { return }
    let candidate = KeyboardShortcuts.Shortcut(key, modifiers: [.control, .option])
    guard !duplicate(candidate, for: name) else { return }
    KeyboardShortcuts.setShortcut(candidate, for: name)
    retry()
  }
}
