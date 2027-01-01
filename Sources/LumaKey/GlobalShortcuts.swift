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
  var heldVoiceReleased: (() -> Void)?
  var cancelActiveAction: (() -> Void)?
  private var held = Set<UInt32>()
  private var voiceDown: TimeInterval?
  private var escapeKeys: [UInt32: EventHotKeyRef] = [:]
  static let holdDuration: TimeInterval = 0.35

  // Escape belongs to one temporary interaction. Push-to-talk also covers
  // the modifier still held when cancelling a recording.
  func releaseEscape() {
    for ref in escapeKeys.values { UnregisterEventHotKey(ref) }
    escapeKeys.removeAll()
  }

  func reserveEscape(forCall: Bool) -> Bool {
    guard escapeKeys.isEmpty, install() else { return false }
    var modifiers: Set<UInt32> = [0]
    if forCall, let flags = bindings[.askCall]?.key.carbonModifiers {
      modifiers.insert(UInt32(flags))
    }
    for flags in modifiers {
      serial &+= 1
      var ref: EventHotKeyRef?
      let result = RegisterEventHotKey(
        UInt32(kVK_Escape), flags, EventHotKeyID(signature: Self.signature, id: serial),
        GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
      guard result == noErr, let ref else {
        releaseEscape()
        return false
      }
      escapeKeys[serial] = ref
    }
    return true
  }

  #if SETUP_CHECK
    var escapeIDs: [UInt32] { Array(escapeKeys.keys) }
  #endif

  private func install() -> Bool {
    if handler != nil { return true }
    var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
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
        let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
        let time = GetEventTime(event)
        return MainActor.assumeIsolated { router.receive(id, down: down, time: time) }
      }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
    return status == noErr && handler != nil
  }

  private func receive(_ id: UInt32, down: Bool, time: TimeInterval) -> OSStatus {
    if escapeKeys[id] != nil {
      if down { cancelActiveAction?() }
      return noErr
    }
    guard let match = bindings.first(where: { $0.value.id == id }),
      match.value.key == match.key.shortcut
    else { return OSStatus(eventNotHandledErr) }
    if down {
      guard held.insert(id).inserted else { return noErr }
    } else {
      held.remove(id)
    }
    if match.key == .askCall {
      if down {
        guard voiceDown == nil else { return noErr }
        voiceDown = time
      } else {
        let start = voiceDown
        voiceDown = nil
        if let start, time - start >= Self.holdDuration { heldVoiceReleased?() }
      }
    }
    if down { pressed?(match.key) }
    return noErr
  }

  func eventID(for name: Name) -> UInt32? {
    guard let binding = bindings[name] else { return nil }
    return binding.id
  }

  func register(_ names: [Name]) {
    guard install() else { return }
    for (name, binding) in bindings where !names.contains(name) || name.shortcut != binding.key {
      if name == .askCall { voiceDown = nil }
      held.remove(binding.id)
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
    held.removeAll()
    voiceDown = nil
    for binding in bindings.values { UnregisterEventHotKey(binding.reference) }
    bindings.removeAll()
  }

  func stop() {
    releaseEscape()
    releaseKeys()
    if let handler { RemoveEventHandler(handler) }
    handler = nil
  }
}
