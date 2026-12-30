import AVFoundation
import AppKit
@preconcurrency import ScreenCaptureKit

// Zoom owns its display filter. Offer a separate window with our own video-only
// stream instead. No frames from this stream enter the assistant's input path.
@MainActor
final class Presentation: NSObject, NSWindowDelegate, @preconcurrency SCStreamOutput,
  SCStreamDelegate
{
  private(set) var window: NSWindow?
  private var stream: SCStream?
  private var video: AVSampleBufferDisplayLayer?
  private var startup: Task<Void, Never>?
  private var session: UUID?
  var active: Bool { session != nil }
  var changed: () -> Void = {}
  var failed: () -> Void = {}

  #if PRESENTATION_CHECK
    var fixtureID: CGWindowID?
    var fixtureProcess: pid_t?
    private var fixtureRect: CGRect?
  #endif

  func start(on screen: NSScreen) {
    guard !active,
      let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
        as? CGDirectDisplayID
    else { return }
    let token = UUID()
    session = token
    changed()
    let center = NSWorkspace.shared.notificationCenter
    for notification in [
      NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ] {
      center.addObserver(self, selector: #selector(stop), name: notification, object: nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(stop), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    startup = Task {
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        guard session == token else { return }
        guard let display = content.displays.first(where: { $0.displayID == id }),
          content.applications.contains(where: { $0.processID == getpid() })
        else {
          throw CocoaError(.fileReadNoPermission)
        }
        let own = content.applications.filter {
          $0.processID == getpid() || $0.bundleIdentifier == Bundle.main.bundleIdentifier
        }
        let filter = SCContentFilter(
          display: display, excludingApplications: own, exceptingWindows: [])
        filter.includeMenuBar = false
        #if PRESENTATION_CHECK
          // Exercise the display filter only over the opaque test pattern.
          guard let fixtureProcess,
            let fixture = content.windows.first(where: {
              $0.windowID == fixtureID && $0.owningApplication?.processID == fixtureProcess
            }), fixture.isOnScreen, fixture.frame.width >= 200, fixture.frame.height >= 120,
            display.frame.contains(fixture.frame)
          else { throw CocoaError(.fileReadNoPermission) }
          fixtureRect = fixture.frame.insetBy(dx: 40, dy: 40).offsetBy(
            dx: -display.frame.minX, dy: -display.frame.minY)
        #endif
        try await present(filter, on: screen, token: token)
        if session == token { startup = nil }
      } catch {
        guard session == token else { return }
        stop()
        failed()
      }
    }
  }

  private func present(_ filter: SCContentFilter, on screen: NSScreen, token: UUID) async throws {
    #if PRESENTATION_CHECK
      guard let fixtureRect else { throw CocoaError(.fileReadNoPermission) }
      let size = fixtureRect.size
    #else
      let size = filter.contentRect.size
    #endif
    guard size.width > 0, size.height > 0 else { throw CocoaError(.coderInvalidValue) }
    let scale = min(CGFloat(filter.pointPixelScale), 2560 / max(size.width, size.height))
    let config = SCStreamConfiguration()
    // Keep the presentation and the receiving window in the same color space.
    config.colorSpaceName = CGColorSpace.sRGB
    config.width = Int(size.width * scale) / 2 * 2
    config.height = Int(size.height * scale) / 2 * 2
    config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    config.queueDepth = 3
    #if PRESENTATION_CHECK
      config.sourceRect = fixtureRect
      config.showsCursor = false
    #else
      config.showsCursor = true
    #endif
    config.capturesAudio = false
    config.captureMicrophone = false
    let source = SCStream(filter: filter, configuration: config, delegate: self)
    try source.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
    stream = source

    let area = screen.visibleFrame
    let zoom = min(2.0, 0.85 * area.width / size.width, 0.85 * area.height / size.height)
    let frame = NSRect(
      x: area.midX - size.width * zoom / 2, y: area.midY - size.height * zoom / 2,
      width: size.width * zoom, height: size.height * zoom
    ).integral
    let output = NSWindow(
      contentRect: frame, styleMask: [.titled, .closable, .resizable], backing: .buffered,
      defer: false)
    output.isReleasedWhenClosed = false
    output.isRestorable = false
    output.title = "Экран для показа"
    output.backgroundColor = .black
    output.contentAspectRatio = size
    output.delegate = self
    let layer = AVSampleBufferDisplayLayer()
    layer.videoGravity = .resizeAspect
    let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
    view.layer = layer
    view.wantsLayer = true
    output.contentView = view
    window = output
    video = layer
    try await source.startCapture()
    guard session == token else {
      try? await source.stopCapture()
      return
    }
    output.orderBack(nil)
  }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard self.stream === stream, type == .screen, sample.isValid,
      let renderer = video?.sampleBufferRenderer,
      let info =
        (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]])?.first,
      let status = info[.status] as? Int
    else { return }
    guard status == SCFrameStatus.complete.rawValue else {
      if status != SCFrameStatus.idle.rawValue { renderer.flush(removingDisplayedImage: true) }
      return
    }
    if renderer.status == .failed {
      stop()
      failed()
      return
    }
    if renderer.isReadyForMoreMediaData { renderer.enqueue(sample) }
  }

  nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
    Task { @MainActor [weak self] in
      guard let self, self.stream === stream else { return }
      self.stop()
      self.failed()
    }
  }

  func windowWillClose(_ notification: Notification) { stop() }

  @objc func stop() {
    guard active else { return }
    session = nil
    startup?.cancel()
    startup = nil
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
    if let source = stream {
      stream = nil
      try? source.removeStreamOutput(self, type: .screen)
      Task { try? await source.stopCapture() }
    }
    video?.sampleBufferRenderer.flush(removingDisplayedImage: true)
    video = nil
    window?.delegate = nil
    window?.orderOut(nil)
    window = nil
    changed()
  }
}
