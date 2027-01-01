import AppKit
import SlipglassCore

/// A single display owns the drag. No screenshot is taken until mouse-up.
@MainActor final class RegionPicker: NSPanel {
  private var completion: ((ScreenInput.Region?) -> Void)?

  init?(screen: NSScreen, completion: @escaping (ScreenInput.Region?) -> Void) {
    guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
      as? CGDirectDisplayID else { return nil }
    self.completion = completion
    let frame = screen.frame
    super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    sharingType = .none
    acceptsMouseMovedEvents = true
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isMovable = false
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    let view = SelectionView(frame: NSRect(origin: .zero, size: frame.size))
    view.finish = { [weak self] start, end in
      self?.complete(ScreenInput.Region(displayID: id, screenFrame: frame, from: start, to: end))
    }
    contentView = view
    NotificationCenter.default.addObserver(self, selector: #selector(cancelSelection),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(cancelSelection),
      name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
  }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
  override func cancelOperation(_ sender: Any?) { cancelSelection() }
  @objc func cancelSelection() { complete(nil) }

  private func complete(_ region: ScreenInput.Region?) {
    guard let done = completion else { return }
    completion = nil
    NotificationCenter.default.removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    orderOut(nil)
    done(region)
  }
}

private final class SelectionView: NSView {
  var finish: ((CGPoint, CGPoint) -> Void)?
  private var start: CGPoint?
  private var end = CGPoint.zero

  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window != nil && trackingAreas.isEmpty {
      addTrackingArea(NSTrackingArea(rect: .zero,
        options: [.activeAlways, .inVisibleRect, .cursorUpdate, .mouseEnteredAndExited],
        owner: self, userInfo: nil))
    }
  }

  override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
  override func mouseEntered(with event: NSEvent) { NSCursor.crosshair.set() }
  override func rightMouseDown(with event: NSEvent) { window?.cancelOperation(nil) }

  override func mouseDown(with event: NSEvent) {
    end = convert(event.locationInWindow, from: nil)
    start = end
    needsDisplay = true
  }

  override func mouseDragged(with event: NSEvent) {
    end = convert(event.locationInWindow, from: nil)
    needsDisplay = true
  }

  override func mouseUp(with event: NSEvent) {
    guard let start else { return }
    self.start = nil
    finish?(start, convert(event.locationInWindow, from: nil))
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.black.withAlphaComponent(0.28).setFill()
    bounds.fill(using: .copy)
    guard let start else { return }
    let selection = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
      width: abs(end.x - start.x), height: abs(end.y - start.y)).intersection(bounds)
    guard !selection.isEmpty else { return }
    NSColor.clear.setFill()
    selection.fill(using: .copy)
    NSColor.white.setStroke()
    NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5)).stroke()
  }
}
