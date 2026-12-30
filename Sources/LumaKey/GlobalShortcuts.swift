import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts

/// Own registrations for the app lifetime. Menu tracking must not release them.
/// The recorder and persisted shortcut format still come from KeyboardShortcuts.
@MainActor
final class GlobalShortcuts {
  typealias Name = KeyboardShortcuts.Name
  private struct Binding {
    let id: UInt32
    let key: KeyboardShortcuts.Shortcut
    let reference: EventHotKeyRef
  }
  nonisolated static let signature: UInt32 = 0x4c75_4b79  // LuKy
  private var handler: EventHandlerRef?
  private var bindings: [Name: Binding] = [:]
  private var serial: UInt32 = 0
  var pressed: ((Name) -> Void)?

  private func install() -> Bool {
    if handler != nil { return true }
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let status = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        var key = EventHotKeyID()
        guard let event, let context,
          GetEventParameter(
            event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
          key.signature == GlobalShortcuts.signature
        else { return OSStatus(eventNotHandledErr) }
        let router = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
        let id = key.id
        return MainActor.assumeIsolated { router.receive(id) }
      }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    return status == noErr && handler != nil
  }

  private func receive(_ id: UInt32) -> OSStatus {
    guard let match = bindings.first(where: { $0.value.id == id }),
      match.value.key == match.key.shortcut
    else { return OSStatus(eventNotHandledErr) }
    pressed?(match.key)
    return noErr
  }

  func eventID(for name: Name) -> UInt32? {
    guard let binding = bindings[name] else { return nil }
    return binding.id
  }

  func register(_ names: [Name]) {
    guard install() else { return }
    for (name, binding) in bindings where !names.contains(name) || name.shortcut != binding.key {
      UnregisterEventHotKey(binding.reference)
      bindings[name] = nil
    }
    for name in names where bindings[name] == nil {
      guard let key = name.shortcut, !key.isTakenBySystem,
        let code = UInt32(exactly: key.carbonKeyCode),
        let modifiers = UInt32(exactly: key.carbonModifiers)
      else { continue }
      serial &+= 1
      var reference: EventHotKeyRef?
      let status = RegisterEventHotKey(
        code, modifiers,
        EventHotKeyID(signature: Self.signature, id: serial), GetApplicationEventTarget(),
        UInt32(kEventHotKeyExclusive), &reference)
      if status == noErr, let reference {
        bindings[name] = Binding(id: serial, key: key, reference: reference)
      }
    }
  }

  func releaseKeys() {
    for binding in bindings.values { UnregisterEventHotKey(binding.reference) }
    bindings.removeAll()
  }

  func stop() {
    releaseKeys()
    if let handler { RemoveEventHandler(handler) }
    handler = nil
  }
}
