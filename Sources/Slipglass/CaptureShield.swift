import AVFoundation
import AppKit

// Content host for Slipglass windows. By default, windows rely on
// NSWindow.sharingType = .none so they remain visible locally during screen
// sharing and hidden from standard pickers. When extraCaptureProtection is
// explicitly enabled, an opaque protected video sample supplies the alpha mask.
@MainActor final class CaptureShield: NSView {
  private var maskLayer: AVSampleBufferDisplayLayer?
  private var observingMask = false
  private let clipContainer: NSView
  private let protectedContent: NSView
  private var cover: CALayer?
  var isCovered: Bool { cover != nil }
  private var pinnedLayout: (width: CGFloat, anchorRight: Bool)?
  private(set) var extraCaptureProtection: Bool
  private var recovery: Task<Void, Never>?
  #if SETUP_CHECK
    var simulateFailure = false
  #endif
  var ready: Bool {
    guard extraCaptureProtection, let maskLayer else { return true }
    let renderer = maskLayer.sampleBufferRenderer
    return maskLayer.isReadyForDisplay && layer?.mask === maskLayer
      && renderer.status != .failed && !renderer.requiresFlushToResumeDecoding
  }

  init(
    content: NSView, size: NSSize, extraCaptureProtection: Bool = false, cornerRadius: CGFloat = 15
  ) {
    let initialBounds = NSRect(origin: .zero, size: size)
    let container = NSView(frame: initialBounds)
    container.autoresizingMask = []
    container.wantsLayer = true
    container.layer?.cornerRadius = cornerRadius
    container.layer?.cornerCurve = .continuous
    container.layer?.masksToBounds = true
    container.layer?.borderWidth = 1
    container.layer?.borderColor = NSColor.gray.withAlphaComponent(0.35).cgColor
    content.frame = initialBounds
    content.autoresizingMask = []
    container.addSubview(content)
    self.clipContainer = container
    self.protectedContent = content
    self.extraCaptureProtection = extraCaptureProtection

    super.init(frame: initialBounds)
    autoresizesSubviews = false
    wantsLayer = true
    if extraCaptureProtection {
      attachMaskLayer()
    }
    addSubview(container)
  }

  required init?(coder: NSCoder) { nil }

  private func attachMaskLayer() {
    let mask = maskLayer ?? {
      let layer = AVSampleBufferDisplayLayer()
      layer.preventsCapture = true
      layer.videoGravity = .resize
      maskLayer = layer
      return layer
    }()
    mask.frame = bounds
    layer?.mask = mask
    if !observingMask {
      observingMask = true
      NotificationCenter.default.addObserver(
        self, selector: #selector(scheduleRefresh),
        name: .AVSampleBufferDisplayLayerReadyForDisplayDidChange, object: mask)
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(scheduleRefresh), name: NSWorkspace.didWakeNotification,
        object: nil)
      NotificationCenter.default.addObserver(
        self, selector: #selector(scheduleRefresh),
        name: AVSampleBufferVideoRenderer.requiresFlushToResumeDecodingDidChangeNotification,
        object: mask.sampleBufferRenderer)
    }
  }

  func coverContent(with image: NSImage) {
    uncoverContent()
    let layer = CALayer()
    layer.frame = clipContainer.bounds
    layer.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    clipContainer.layer?.addSublayer(layer)
    cover = layer
  }

  func uncoverContent() {
    cover?.removeFromSuperlayer()
    cover = nil
  }

  /// Pins the embedded WebView to a fixed target width anchored to Quick's edge while the
  /// window frame smoothly expands or collapses, preventing mid-flight text reflow and layout flashes.
  func pinContentWidth(_ targetWidth: CGFloat, anchorRight: Bool) {
    pinnedLayout = (targetWidth, anchorRight)
    layoutContent()
  }

  /// Restores edge-to-edge layout after a panel transition completes or cancels.
  func unpinContent() {
    pinnedLayout = nil
    layoutContent()
  }

  private func layoutContent() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    maskLayer?.frame = bounds
    clipContainer.frame = bounds
    if let pin = pinnedLayout {
      let x = pin.anchorRight ? (bounds.width - pin.width) : 0
      protectedContent.frame = NSRect(x: x, y: 0, width: pin.width, height: bounds.height)
    } else {
      protectedContent.frame = clipContainer.bounds
    }
    CATransaction.commit()
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    layoutContent()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    recovery?.cancel()
    recovery = nil
    if window != nil && extraCaptureProtection { refresh() }
  }

  @objc nonisolated private func scheduleRefresh() {
    Task { @MainActor [weak self] in self?.refresh() }
  }

  // Change protection offscreen so no existing conversation flashes during a switch.
  func setExtraCaptureProtection(_ enabled: Bool) {
    guard enabled != extraCaptureProtection else { return }
    window?.orderOut(nil)
    recovery?.cancel()
    recovery = nil
    extraCaptureProtection = enabled
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if enabled {
      attachMaskLayer()
    } else {
      layer?.mask = nil
    }
    CATransaction.commit()
    window?.ignoresMouseEvents = enabled && !ready
    if enabled {
      refresh()
    }
  }

  // Core Animation can discard the queued frame after sleep. Keep the
  // protected mask attached even on failure. Never leave an invisible input
  // surface in front of other apps when the renderer cannot recover.
  func refresh() {
    guard extraCaptureProtection, let window else { return }
    if ready {
      recovery?.cancel()
      recovery = nil
      window.ignoresMouseEvents = false
      return
    }
    window.ignoresMouseEvents = true
    guard recovery == nil else { return }
    submitFrame()
    recovery = Task { [weak self] in
      for attempt in 0..<2 {
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        guard let self, let window = self.window else { return }
        if self.ready {
          self.recovery = nil
          window.ignoresMouseEvents = false
          return
        }
        if attempt == 0 {
          self.submitFrame()
        } else {
          self.recovery = nil
          window.orderOut(nil)
        }
      }
    }
  }

  private func submitFrame() {
    guard let maskLayer else { return }
    let renderer = maskLayer.sampleBufferRenderer
    if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
    #if SETUP_CHECK
      guard !simulateFailure else { return }
    #endif
    if let sample = Self.makeSample() { renderer.enqueue(sample) }
  }

  override func layout() {
    super.layout()
    layoutContent()
  }

  private static func makeSample() -> CMSampleBuffer? {
    var surface: CVPixelBuffer?
    let options = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
    guard
      CVPixelBufferCreate(nil, 32, 32, kCVPixelFormatType_32BGRA, options, &surface)
        == kCVReturnSuccess,
      let surface, CVPixelBufferLockBaseAddress(surface, []) == kCVReturnSuccess
    else { return nil }
    if let base = CVPixelBufferGetBaseAddress(surface) {
      memset(base, 255, CVPixelBufferGetBytesPerRow(surface) * CVPixelBufferGetHeight(surface))
    }
    CVPixelBufferUnlockBaseAddress(surface, [])
    guard let format = try? CMVideoFormatDescription(imageBuffer: surface) else { return nil }
    let timing = CMSampleTimingInfo(
      duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
    return try? CMSampleBuffer(
      imageBuffer: surface, formatDescription: format, sampleTiming: timing)
  }
}

extension NSWindow {
  func setProtectedContent(
    _ content: NSView, extraCaptureProtection: Bool = false, cornerRadius: CGFloat = 15
  ) {
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    sharingType = .none
    isMovableByWindowBackground = true
    contentView = CaptureShield(
      content: content, size: contentLayoutRect.size,
      extraCaptureProtection: extraCaptureProtection, cornerRadius: cornerRadius)
  }
}
