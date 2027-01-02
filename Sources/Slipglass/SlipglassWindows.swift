import AppKit
import ImageIO
import SlipglassCore
import QuartzCore
import WebKit

struct DragRectPayload: Decodable {
  let x: Double
  let y: Double
  let width: Double
  let height: Double

  var cgRect: CGRect {
    CGRect(x: x, y: y, width: width, height: height)
  }
}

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

/// WKWebView subclass that supports synchronous 0ms native window dragging on reported
/// HTML drag regions (avoiding WebKit IPC races and scroll/selection conflicts), plus
/// fallback `performWindowDrag()` for early clicks or previews.
@MainActor final class SlipglassWebView: WKWebView {
  private(set) var lastMouseDownEvent: NSEvent?
  private var dragRegions = [CGRect]()
  private var excludedDragRects = [CGRect]()
  private var overlayOpen = false

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  func recordMouseDown(_ event: NSEvent) {
    lastMouseDownEvent = event
  }

  func updateDragRegions(regions: [CGRect], excluded: [CGRect], overlayOpen: Bool) {
    self.dragRegions = regions
    self.excludedDragRects = excluded
    self.overlayOpen = overlayOpen
  }

  func clearDragRegions() {
    dragRegions.removeAll()
    excludedDragRects.removeAll()
    overlayOpen = false
  }

  func isPointInNativeDragRegion(_ windowPoint: NSPoint) -> Bool {
    guard !overlayOpen, !dragRegions.isEmpty else { return false }
    let local = convert(windowPoint, from: nil)
    guard bounds.contains(local) else { return false }
    let cssY = isFlipped ? local.y : (bounds.height - local.y)
    let cssPoint = CGPoint(x: local.x, y: cssY)
    guard dragRegions.contains(where: { $0.contains(cssPoint) }) else { return false }
    return !excludedDragRects.contains(where: { $0.contains(cssPoint) })
  }

  override func mouseDown(with event: NSEvent) {
    lastMouseDownEvent = event
    if event.clickCount == 1,
      !event.modifierFlags.contains(.control),
      isPointInNativeDragRegion(event.locationInWindow),
      let window
    {
      window.performDrag(with: event)
      return
    }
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
  var willLiveResize: (() -> Void)?
  private let webView: SlipglassWebView
  private var compactSize: NSSize?
  private(set) var researchOnLeft = false
  private var galleryWatch: Task<Void, Never>?
  private var transitionToken = UUID()
  private var frameDisplayLink: CADisplayLink?
  private var frameDeadline: Task<Void, Never>?
  private var frameAnimation: FrameAnimation?

  private struct FrameAnimation {
    let token: UUID
    let start: NSRect
    let target: NSRect
    let startTime: CFTimeInterval
    let duration: TimeInterval
    let completion: @MainActor () -> Void
  }

  private var animatingFrame: Bool { frameAnimation != nil }

  /// Exact cubic-bezier(0.23, 1, 0.32, 1) matching CSS `--ease-snap`.
  private static func easeSnap(_ x: Double) -> Double {
    if x <= 0 { return 0 }
    if x >= 1 { return 1 }
    let x1 = 0.23, y1 = 1.0, x2 = 0.32, y2 = 1.0
    var t = x
    for _ in 0..<5 {
      let mt = 1 - t
      let bx = 3 * mt * mt * t * x1 + 3 * mt * t * t * x2 + t * t * t
      let dx = 3 * mt * mt * x1 + 6 * mt * t * (x2 - x1) + 3 * t * t * (1 - x2)
      if abs(dx) < 1e-6 { break }
      t = min(1, max(0, t - (bx - x) / dx))
    }
    let mt = 1 - t
    return 3 * mt * mt * t * y1 + 3 * mt * t * t * y2 + t * t * t
  }

  struct ExpansionPlan {
    let targetFrame: NSRect
    let compactWidth: CGFloat
    let willWiden: Bool
  }

  init(webView: SlipglassWebView, extraCaptureProtection: Bool = false) {
    self.webView = webView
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
    NotificationCenter.default.addObserver(
      self, selector: #selector(handleLiveResizeStart),
      name: NSWindow.willStartLiveResizeNotification, object: self)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
    hidesOnDeactivate = false
    minSize = NSSize(width: 330, height: 270)
    setProtectedContent(webView, extraCaptureProtection: extraCaptureProtection)
    if let frame = NSScreen.main?.visibleFrame {
      setFrameTopLeftPoint(NSPoint(x: frame.maxX - self.frame.width - 22, y: frame.maxY - 24))
    }
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown {
      webView.recordMouseDown(event)
    }
    super.sendEvent(event)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let key = event.editingKey, routeEditingKey(key, in: self, pasteImages: pasteImages) {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  /// Computes the target expanded frame and side for Research without resizing yet,
  /// so WebKit can render the final split layout once at the target width before the glide.
  func prepareExpand() -> ExpansionPlan? {
    guard let area = (screen ?? NSScreen.main)?.visibleFrame else { return nil }
    let baseSize = compactSize ?? frame.size
    if compactSize == nil {
      compactSize = baseSize
      researchOnLeft = frame.minX - area.minX > area.maxX - frame.maxX
    }
    let desired = NSSize(width: max(840, baseSize.width * 2), height: frame.height)
    let rect = clampedRect(for: desired, in: area)
    let willWiden = rect.width >= 674 && rect.width > frame.width + 2
    return ExpansionPlan(targetFrame: rect, compactWidth: baseSize.width, willWiden: willWiden)
  }

  // When Quick is on the right the old WebKit surface moves out of the clip
  // before its replacement arrives. Keep the last visible pixels in the same
  // protected container across this change of coordinate systems.
  func coverQuickIfNeeded() async {
    guard researchOnLeft, isVisible, let shield = contentView as? CaptureShield, !shield.isCovered else { return }
    let config = WKSnapshotConfiguration()
    config.rect = webView.convert(shield.bounds, from: shield).intersection(webView.bounds)
    guard !config.rect.isEmpty, let image = try? await webView.takeSnapshot(configuration: config),
      !Task.isCancelled else { return }
    shield.coverContent(with: image)
  }

  func uncoverQuick() {
    (contentView as? CaptureShield)?.uncoverContent()
  }

  /// Pins WebKit to `plan.targetFrame.width` anchored to Quick's edge so WebKit renders
  /// the split layout once with zero reflow while the window frame animates smoothly.
  func pinForTransition(targetWidth: CGFloat) {
    (contentView as? CaptureShield)?.pinContentWidth(targetWidth, anchorRight: researchOnLeft)
  }

  func unpinContent() {
    (contentView as? CaptureShield)?.unpinContent()
  }

  /// Smoothly animates the panel frame to `rect` on the display refresh cycle using
  /// cubic-bezier(0.23, 1, 0.32, 1). Cancels immediately and deterministically on interruption.
  func animateFrame(
    to rect: NSRect, duration: TimeInterval, animated: Bool, completion: @escaping @MainActor () -> Void
  ) {
    stopFrameAnimation()
    let token = UUID()
    transitionToken = token
    let shouldAnimate =
      animated && isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      && duration > 0
      && (abs(frame.width - rect.width) > 1 || abs(frame.height - rect.height) > 1
        || abs(frame.origin.x - rect.origin.x) > 1 || abs(frame.origin.y - rect.origin.y) > 1)
    guard shouldAnimate else {
      setFrame(rect, display: true)
      completion()
      return
    }
    let anim = FrameAnimation(
      token: token, start: frame, target: rect, startTime: CACurrentMediaTime(),
      duration: duration, completion: completion)
    frameAnimation = anim
    let link = displayLink(target: self, selector: #selector(stepFrameAnimation(_:)))
    link.add(to: .main, forMode: .common)
    frameDisplayLink = link
    // Safety fallback if the display sleeps or pauses CADisplayLink mid-transition.
    frameDeadline = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(Int((duration + 0.12) * 1000))) } catch { return }
      guard let self, self.frameAnimation?.token == token else { return }
      self.finishFrameAnimation()
    }
  }

  @objc private func stepFrameAnimation(_ link: CADisplayLink) {
    guard let anim = frameAnimation else {
      stopFrameAnimation()
      return
    }
    let progress = min(1.0, max(0.0, (CACurrentMediaTime() - anim.startTime) / anim.duration))
    if progress >= 1.0 {
      finishFrameAnimation()
      return
    }
    let e = Self.easeSnap(progress)
    let w = (anim.start.width + (anim.target.width - anim.start.width) * e).rounded()
    let h = (anim.start.height + (anim.target.height - anim.start.height) * e).rounded()
    let x: CGFloat =
      researchOnLeft
      ? ((anim.start.maxX + (anim.target.maxX - anim.start.maxX) * e) - w).rounded()
      : (anim.start.origin.x + (anim.target.origin.x - anim.start.origin.x) * e).rounded()
    let y = ((anim.start.maxY + (anim.target.maxY - anim.start.maxY) * e) - h).rounded()
    setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
  }

  private func finishFrameAnimation() {
    guard let anim = frameAnimation else { return }
    stopFrameAnimation()
    setFrame(anim.target, display: true)
    if transitionToken == anim.token {
      anim.completion()
    }
  }

  private func stopFrameAnimation() {
    frameDisplayLink?.invalidate()
    frameDisplayLink = nil
    frameDeadline?.cancel()
    frameDeadline = nil
    frameAnimation = nil
  }

  func cancelTransition(keepLayout: Bool = false) {
    transitionToken = UUID()
    stopFrameAnimation()
    if keepLayout { return }
    uncoverQuick()
    unpinContent()
  }

  @objc private func handleLiveResizeStart() {
    cancelTransition()
    willLiveResize?()
  }

  func prepareCollapse() -> (targetFrame: NSRect, pinnedWidth: CGFloat, willShrink: Bool)? {
    guard let size = compactSize else { return nil }
    guard let area = (screen ?? NSScreen.main)?.visibleFrame else {
      compactSize = nil
      return nil
    }
    let rect = clampedRect(for: NSSize(width: size.width, height: frame.height), in: area)
    let pinnedWidth = max(frame.width, webView.frame.width)
    let willShrink = pinnedWidth >= 674 && pinnedWidth > rect.width + 2
    return (rect, pinnedWidth, willShrink)
  }

  func clearCompactSize() {
    compactSize = nil
  }

  func expand() {
    guard let plan = prepareExpand() else { return }
    cancelTransition()
    setFrame(plan.targetFrame, display: true)
  }

  func collapse() {
    guard let info = prepareCollapse() else { return }
    compactSize = nil
    cancelTransition()
    setFrame(info.targetFrame, display: true)
  }

  private func clampedRect(for size: NSSize, in area: NSRect) -> NSRect {
    let w = min(size.width, area.width)
    let h = min(size.height, area.height)
    let x = researchOnLeft ? frame.maxX - w : frame.minX
    return NSRect(
      x: max(area.minX, min(x, area.maxX - w)),
      y: max(area.minY, min(frame.maxY - h, area.maxY - h)),
      width: w, height: h)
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
    if animatingFrame { finishFrameAnimation() }
    galleryWatch?.cancel()
    galleryWatch = nil
    super.orderOut(sender)
    didHide?()
  }

  func present() {
    (contentView as? CaptureShield)?.refresh()
    if isMiniaturized { deminiaturize(nil) }
    if !animatingFrame, let screen = NSScreen.screens.first(where: {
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
  weak var trackedWebView: SlipglassWebView?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown {
      trackedWebView?.recordMouseDown(event)
    }
    super.sendEvent(event)
  }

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
