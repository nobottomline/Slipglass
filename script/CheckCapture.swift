import AppKit
@preconcurrency import ScreenCaptureKit

// Only two windows owned by this QA process enter the stream. The negative
// control prevents a hidden, offscreen or incorrectly selected panel passing.
@MainActor final class CaptureCheck: NSObject, @preconcurrency SCStreamOutput {
  private enum Picture { case waiting, panel, green, blue }
  private var picture = Picture.waiting
  private let invalid = CocoaError(.coderInvalidValue)

  func verify(_ window: NSWindow) async throws {
    guard window.isVisible, let content = window.contentView as? CaptureShield,
      let screen = window.screen,
      let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
    else { throw invalid }
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while !content.ready && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(25))
    }
    guard content.ready, let mask = content.layer?.mask else { throw invalid }
    let base = NSWindow(
      contentRect: window.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    base.backgroundColor = .green
    base.hasShadow = false
    base.ignoresMouseEvents = true
    base.isReleasedWhenClosed = false
    base.order(.below, relativeTo: window.windowNumber)
    base.display()
    let old = window.sharingType
    window.sharingType = .readOnly
    defer {
      content.layer?.mask = mask
      window.sharingType = old
      base.close()
    }
    let available = try await SCShareableContent.currentProcess
    func owned(_ target: NSWindow) -> SCWindow? {
      available.windows.first {
        $0.windowID == target.windowNumber && $0.owningApplication?.processID == getpid()
      }
    }
    guard let front = owned(window), let back = owned(base),
      let display = available.displays.first(where: { $0.displayID == id })
    else { throw invalid }
    let filter = SCContentFilter(display: display, including: [back, front])
    filter.includeMenuBar = false
    let config = SCStreamConfiguration()
    config.sourceRect = front.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    config.width = Int(front.frame.width)
    config.height = Int(front.frame.height)
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.showsCursor = false
    let stream = SCStream(filter: filter, configuration: config, delegate: nil)
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
    try await stream.startCapture()
    do {
      try await expect(.green)
      content.layer?.mask = nil
      try await expect(.panel)
      content.layer?.mask = mask
      base.backgroundColor = .blue
      base.display()
      try await expect(.blue)
      guard content.ready else { throw invalid }
    } catch {
      try? await stream.stopCapture()
      throw error
    }
    try await stream.stopCapture()
  }

  /// Verifies default NSWindow.sharingType = .none exclusion (no video mask) against live SCStream.
  func verifySharingNone(_ window: NSWindow) async throws {
    guard window.isVisible, window.sharingType == .none,
      let content = window.contentView as? CaptureShield,
      content.layer?.mask == nil,
      let screen = window.screen,
      let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
    else { throw invalid }
    let base = NSWindow(
      contentRect: window.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    base.backgroundColor = .green
    base.hasShadow = false
    base.ignoresMouseEvents = true
    base.isReleasedWhenClosed = false
    base.order(.below, relativeTo: window.windowNumber)
    base.display()
    defer {
      window.sharingType = .none
      base.close()
    }
    let available = try await {
      window.sharingType = .readOnly
      defer { window.sharingType = .none }
      return try await SCShareableContent.currentProcess
    }()
    func owned(_ target: NSWindow) -> SCWindow? {
      available.windows.first {
        $0.windowID == target.windowNumber && $0.owningApplication?.processID == getpid()
      }
    }
    guard let front = owned(window), let back = owned(base),
      let display = available.displays.first(where: { $0.displayID == id })
    else { throw invalid }
    let filter = SCContentFilter(display: display, including: [back, front])
    filter.includeMenuBar = false
    let config = SCStreamConfiguration()
    config.sourceRect = front.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    config.width = Int(front.frame.width)
    config.height = Int(front.frame.height)
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.showsCursor = false
    let stream = SCStream(filter: filter, configuration: config, delegate: nil)
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
    try await stream.startCapture()
    do {
      try await expect(.green)
      window.sharingType = .readOnly
      try await expect(.panel)
      window.sharingType = .none
      base.backgroundColor = .blue
      base.display()
      try await expect(.blue)
    } catch {
      try? await stream.stopCapture()
      throw error
    }
    try await stream.stopCapture()
  }

  private func expect(_ expected: Picture) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(4))
    while picture != expected && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(30))
    }
    guard picture == expected else { throw invalid }
  }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard let buffer = sample.imageBuffer,
      CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess
    else { return }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    var green = 0
    var blue = 0
    var total = 0
    for y in stride(from: 2, to: height - 2, by: 3) {
      let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(
        to: UInt8.self)
      for x in stride(from: 2, to: width - 2, by: 3) {
        let p = row.advanced(by: 4 * x)
        if p[1] > 200 && p[2] < 50 && p[0] < 50 { green += 1 }
        if p[0] > 200 && p[1] < 50 && p[2] < 50 { blue += 1 }
        total += 1
      }
    }
    if total > 0 && green == total {
      picture = .green
    } else if total > 0 && blue == total {
      picture = .blue
    } else if green + blue < total / 4 {
      picture = .panel
    }
  }
}
