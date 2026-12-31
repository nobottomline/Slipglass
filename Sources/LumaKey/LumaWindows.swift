import AppKit
import ImageIO
import LumaCore
import WebKit

enum PastedImages: Sendable {
  case files([URL])
  case bytes([Data])

  func load() async throws -> [Data] {
    switch self {
    case .files(let files): return try await LectureLibrary.importImages(files)
    case .bytes(let items): return try await LectureLibrary.pastedImages(items)
    }
  }
}

extension NSPasteboard {
  // Read only after the user invokes Paste. Finder's TIFF may be a file icon.
  @MainActor func imagePayload() throws -> PastedImages? {
    let items = pasteboardItems ?? []
    if items.contains(where: { $0.types.contains(.fileURL) }) {
      let files = items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:)) }
      guard !files.isEmpty, files.count == items.count,
        files.allSatisfy({
          $0.isFileURL
            && ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff"].contains(
              $0.pathExtension.lowercased())
        })
      else { return nil }
      guard files.count <= 8 else { throw AssistantError("Paste up to eight images.") }
      return .files(files)
    }
    let types: [PasteboardType] = [.png, .init("public.jpeg"), .tiff, .init("public.heic")]
    var bytes = [Data]()
    var remaining = 64 * 1024 * 1024
    for item in items {
      guard let type = item.availableType(from: types) else { continue }
      guard bytes.count < 8, let data = item.data(forType: type), data.count <= remaining else {
        throw AssistantError("Paste up to eight images, 64 MB total before conversion.")
      }
      remaining -= data.count
      bytes.append(data)
    }
    return bytes.isEmpty ? nil : .bytes(bytes)
  }

  @MainActor func copyQuestion(_ text: String, images: [Data]) -> Bool {
    var items = images.map { bytes in
      let item = NSPasteboardItem()
      item.setData(bytes, forType: .png)
      return item
    }
    if !text.isEmpty {
      if items.isEmpty { items.append(NSPasteboardItem()) }
      items[0].setString(text, forType: .string)
    }
    guard !items.isEmpty else { return false }
    clearContents()
    return writeObjects(items)
  }
}

// Only small, re-encoded previews enter WebKit. Original PNGs remain native.
enum ScreenshotPreview {
  static func jpeg(_ data: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 300,
          kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary)
    else { return nil }
    return NSBitmapImageRep(cgImage: thumbnail).representation(
      using: .jpeg, properties: [.compressionFactor: 0.82])
  }
}

// Accessory windows have no main Edit menu. Fall back to physical shortcut
// positions for layouts whose Command characters are not Latin.
extension NSEvent {
  var editingKey: String? {
    let flags = modifierFlags.intersection([.command, .control, .option, .shift])
    guard flags == .command || flags == [.command, .shift] else { return nil }
    let keys: [UInt16: String] = [0: "a", 6: "z", 7: "x", 8: "c", 9: "v"]
    let character = charactersIgnoringModifiers?.lowercased() ?? ""
    let key = character.utf8.count == 1 ? character : keys[keyCode]
    if flags.contains(.shift) { return key == "z" ? "redo" : nil }
    return key
  }
}

extension NSTextView {
  func handleEdit(_ key: String) -> Bool {
    switch key {
    case "a": selectAll(nil)
    case "c": copy(nil)
    case "v": pasteAsPlainText(nil)
    case "x": cut(nil)
    case "z": undoManager?.undo()
    case "redo": undoManager?.redo()
    default: return false
    }
    return true
  }
}

@MainActor private func routeEditingKey(
  _ key: String, in window: NSWindow, pasteImages: (() -> Bool)? = nil
) -> Bool {
  guard let editor = window.firstResponder as? NSView else { return false }
  if let field = editor as? NSTextView {
    if key == "v", pasteImages?() == true { return true }
    return field.handleEdit(key)
  }
  var view: NSView? = editor
  while let candidate = view {
    if candidate is WKWebView {
      if key == "v", pasteImages?() == true { return true }
      if let undo = editor.undoManager, key == "z" || key == "redo" {
        if key == "redo" { undo.redo() } else { undo.undo() }
        return true
      }
      let actions = ["a": "selectAll:", "x": "cut:", "c": "copy:", "v": "paste:"]
      if let action = actions[key], editor.tryToPerform(NSSelectorFromString(action), with: nil) {
        return true
      }
      break
    }
    view = candidate.superview
  }
  return false
}

/// WKWebView subclass that tracks the latest mouseDown event so borderless windows
/// can trigger native `NSWindow.performDrag(with:)` from HTML drag regions.
@MainActor final class LumaWebView: WKWebView {
  private(set) var lastMouseDownEvent: NSEvent?

  override func mouseDown(with event: NSEvent) {
    lastMouseDownEvent = event
    super.mouseDown(with: event)
  }

  func performWindowDrag() {
    guard NSEvent.pressedMouseButtons & 1 != 0,
      let event = lastMouseDownEvent ?? NSApp.currentEvent
    else { return }
    window?.performDrag(with: event)
  }
}

@MainActor final class AnswerPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  var pasteImages: (() -> Bool)?
  var escape: (() -> Void)?
  var didHide: (() -> Void)?
  private var compactSize: NSSize?
  private(set) var researchOnLeft = false
  private var galleryWatch: Task<Void, Never>?

  init(webView: LumaWebView) {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 500),
      styleMask: [.borderless, .nonactivatingPanel, .resizable],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    acceptsMouseMovedEvents = true
    level = .floating
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(foregroundChanged),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
    hidesOnDeactivate = false
    minSize = NSSize(width: 330, height: 270)
    setProtectedContent(webView)
    if let frame = NSScreen.main?.visibleFrame {
      setFrameTopLeftPoint(NSPoint(x: frame.maxX - self.frame.width - 22, y: frame.maxY - 24))
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let key = event.editingKey, routeEditingKey(key, in: self, pasteImages: pasteImages) {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  func expand() {
    guard compactSize == nil, let area = screen?.visibleFrame else { return }
    compactSize = frame.size
    researchOnLeft = frame.minX - area.minX > area.maxX - frame.maxX
    resize(to: NSSize(width: max(840, frame.width * 2), height: max(540, frame.height)), in: area)
  }

  func collapse() {
    guard let size = compactSize else { return }
    compactSize = nil
    if let area = screen?.visibleFrame { resize(to: size, in: area) }
  }

  private func resize(to size: NSSize, in area: NSRect) {
    let w = min(size.width, area.width)
    let h = min(size.height, area.height)
    let x = researchOnLeft ? frame.maxX - w : frame.minX
    let rect = NSRect(
      x: max(area.minX, min(x, area.maxX - w)),
      y: max(area.minY, min(frame.maxY - h, area.maxY - h)),
      width: w, height: h)
    setFrame(rect, display: true)
  }

  override func cancelOperation(_ sender: Any?) { escape?() }

  func updateGalleryLevel(_ visible: Bool) {
    let desired =
      visible ? NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1) : .floating
    if level != desired { level = desired }
  }

  // Opening or closing a photo does not change the frontmost application.
  // Check window metadata only while Telegram and this panel are both visible.
  @objc private func foregroundChanged() {
    galleryWatch?.cancel()
    galleryWatch = nil
    guard isVisible, ScreenInput.telegramIsActive else {
      updateGalleryLevel(false)
      return
    }
    updateGalleryLevel(ScreenInput.galleryVisible)
    galleryWatch = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
        guard let self, self.isVisible else { return }
        self.updateGalleryLevel(ScreenInput.galleryVisible)
      }
    }
  }

  override func orderOut(_ sender: Any?) {
    galleryWatch?.cancel()
    galleryWatch = nil
    super.orderOut(sender)
    didHide?()
  }

  func present() {
    (contentView as? CaptureShield)?.refresh()
    if isMiniaturized { deminiaturize(nil) }
    if let screen = NSScreen.screens.first(where: {
      NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
    }) {
      let area = screen.visibleFrame
      if !area.contains(frame) {
        let size = NSSize(
          width: min(frame.width, area.width), height: min(frame.height, area.height))
        let target = NSRect(
          x: max(area.minX, area.maxX - size.width - 22),
          y: max(area.minY, area.maxY - size.height - 24),
          width: size.width, height: size.height)
        setFrame(target, display: false)
      }
    }
    updateGalleryLevel(ScreenInput.galleryVisible)
    orderFrontRegardless()
    foregroundChanged()
  }
}

@MainActor final class SettingsWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
  var isRecordingShortcut: (() -> Bool)?
  var cancelShortcutRecord: (() -> Void)?

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if isRecordingShortcut?() == true { return false }
    if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
      event.charactersIgnoringModifiers?.lowercased() == "w"
    {
      close()
      return true
    }
    if let key = event.editingKey, routeEditingKey(key, in: self) {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func cancelOperation(_ sender: Any?) {
    if isRecordingShortcut?() == true {
      cancelShortcutRecord?()
      return
    }
    close()
  }

  override func performClose(_ sender: Any?) { close() }
}
