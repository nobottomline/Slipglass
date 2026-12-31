import AVFoundation
import AppKit

// An opaque video frame supplies alpha for the whole view, including WebKit.
// The display compositor sees that alpha. Capture paths honoring video
// protection omit the frame, so the windows underneath can show through.
// Keep every visible surface inside this view, including the background.
@MainActor final class CaptureShield: NSView {
  private let maskLayer = AVSampleBufferDisplayLayer()
  private var zoomCompatibility = false
  private var recovery: Task<Void, Never>?
  #if SETUP_CHECK
    var simulateFailure = false
  #endif
  var ready: Bool {
    let renderer = maskLayer.sampleBufferRenderer
    return maskLayer.isReadyForDisplay && layer?.mask === maskLayer
      && renderer.status != .failed && !renderer.requiresFlushToResumeDecoding
  }

  init(content: NSView, size: NSSize) {
    super.init(frame: NSRect(origin: .zero, size: size))
    wantsLayer = true
    maskLayer.preventsCapture = true
    maskLayer.videoGravity = .resize
    maskLayer.frame = bounds
    layer?.mask = maskLayer
    content.frame = bounds
    content.autoresizingMask = [.width, .height]
    content.wantsLayer = true
    content.layer?.cornerRadius = 15
    content.layer?.cornerCurve = .continuous
    content.layer?.masksToBounds = true
    content.layer?.borderWidth = 1
    content.layer?.borderColor = NSColor.gray.withAlphaComponent(0.35).cgColor
    addSubview(content)
    NotificationCenter.default.addObserver(
      self, selector: #selector(scheduleRefresh),
      name: .AVSampleBufferDisplayLayerReadyForDisplayDidChange, object: maskLayer)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(scheduleRefresh), name: NSWorkspace.didWakeNotification, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(scheduleRefresh),
      name: AVSampleBufferVideoRenderer.requiresFlushToResumeDecodingDidChangeNotification,
      object: maskLayer.sampleBufferRenderer)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    recovery?.cancel()
    recovery = nil
    if window != nil { refresh() }
  }

  @objc nonisolated private func scheduleRefresh() {
    Task { @MainActor [weak self] in self?.refresh() }
  }

  // Only explicit presentation settings can remove the mask.
  // Change it offscreen so no existing conversation appears on opt-in.
  func setZoomCompatibility(_ enabled: Bool) {
    guard enabled != zoomCompatibility else { return }
    window?.orderOut(nil)
    recovery?.cancel()
    recovery = nil
    zoomCompatibility = enabled
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer?.mask = enabled ? nil : maskLayer
    CATransaction.commit()
    window?.ignoresMouseEvents = !enabled
  }

  // Core Animation can discard the queued frame after sleep. Keep the
  // protected mask attached even on failure. Never leave an invisible input
  // surface in front of other apps when the renderer cannot recover.
  func refresh() {
    guard !zoomCompatibility, let window else { return }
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
    let renderer = maskLayer.sampleBufferRenderer
    if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
    #if SETUP_CHECK
      guard !simulateFailure else { return }
    #endif
    if let sample = Self.makeSample() { renderer.enqueue(sample) }
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    maskLayer.frame = bounds
    CATransaction.commit()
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
  func setProtectedContent(_ content: NSView) {
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    sharingType = .none
    isMovableByWindowBackground = true
    contentView = CaptureShield(content: content, size: contentLayoutRect.size)
  }
}

@MainActor final class SettingsWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let key = event.editingKey, let editor = firstResponder as? NSTextView,
      editor.handleEdit(key)
    {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func cancelOperation(_ sender: Any?) { close() }
  override func performClose(_ sender: Any?) { close() }
}
