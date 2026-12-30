import AppKit
@preconcurrency import ScreenCaptureKit

// Build with -D PRESENTATION_CHECK. The other process paints a solid test
// pattern. Capture only its inset, with the normal application exclusion filter.
@main
struct CheckPresentation {
  @MainActor static func main() async {
    do { try await run() } catch {
      print("FAIL presentation check")
      exit(1)
    }
  }

  @MainActor static func run() async throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let pattern = CommandLine.arguments.contains("--pattern")
    guard pattern || CGPreflightScreenCaptureAccess(), let screen = NSScreen.main else {
      print("Screen capture permission and a display are required.")
      exit(2)
    }
    let area = screen.visibleFrame
    let bounds = NSRect(x: area.midX - 120, y: area.midY - 80, width: 240, height: 160)
    func sample(_ color: NSColor) -> NSWindow {
      let w = NSWindow(
        contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
      w.backgroundColor = color
      w.isReleasedWhenClosed = false
      w.hasShadow = false
      w.ignoresMouseEvents = true
      w.orderFrontRegardless()
      w.display()
      return w
    }
    if pattern {
      let target = sample(.green)
      target.level = .floating
      print(target.windowNumber)
      fflush(nil)
      for try await command in FileHandle.standardInput.bytes.lines {
        if command == "blue" {
          target.backgroundColor = .blue
          target.display()
        } else {
          break
        }
      }
      target.close()
      return
    }
    let child = Process()
    child.executableURL = Bundle.main.executableURL
    child.arguments = ["--pattern"]
    let sent = Pipe()
    let received = Pipe()
    child.standardOutput = received
    child.standardInput = sent
    try child.run()
    defer {
      try? sent.fileHandleForWriting.close()
      child.waitUntilExit()
    }
    guard
      let line = String(data: received.fileHandleForReading.availableData, encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
      let number = UInt32(line)
    else { throw CocoaError(.coderInvalidValue) }

    let panel = sample(.red)
    panel.setFrame(bounds.insetBy(dx: -110, dy: -90), display: true)
    panel.level = .modalPanel
    let presentation = Presentation()
    defer {
      presentation.stop()
      panel.close()
    }
    var failed = false
    presentation.failed = { failed = true }
    presentation.fixtureID = number
    presentation.fixtureProcess = child.processIdentifier
    presentation.start(on: screen)
    presentation.stop()
    precondition(!presentation.active && presentation.window == nil)
    print("PASS cancel during startup")
    presentation.start(on: screen)
    func startViewer() async throws -> Viewer {
      let deadline = ContinuousClock.now.advanced(by: .seconds(5))
      while ContinuousClock.now < deadline && !failed {
        if let output = presentation.window, output.isVisible, panel.frame.contains(output.frame) {
          let content = try await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: true)
          if let w = content.windows.first(where: {
            $0.windowID == output.windowNumber && $0.owningApplication?.processID == getpid()
          }) {
            let viewer = Viewer()
            try await viewer.start(w)
            return viewer
          }
        }
        try await Task.sleep(for: .milliseconds(40))
      }
      print("FAIL no presentation window")
      throw CocoaError(.coderInvalidValue)
    }
    let viewer = try await startViewer()
    try await viewer.expect("green")
    sent.fileHandleForWriting.write(Data("blue\n".utf8))
    try await viewer.expect("blue")
    try await viewer.stop()
    presentation.window?.close()
    guard !presentation.active && presentation.window == nil else {
      throw CocoaError(.coderInvalidValue)
    }
    print("PASS close releases output")
    presentation.start(on: screen)
    let next = try await startViewer()
    try await next.expect("blue")
    try await next.stop()
    NSWorkspace.shared.notificationCenter.post(
      name: NSWorkspace.screensDidSleepNotification, object: nil)
    guard !presentation.active && presentation.window == nil else {
      throw CocoaError(.coderInvalidValue)
    }
    print("PASS restart and stop on sleep")
  }
}

@MainActor private final class Viewer: NSObject, @preconcurrency SCStreamOutput {
  private let context = CIContext()
  private var stream: SCStream?
  private var color = "none"

  func start(_ window: SCWindow) async throws {
    let config = SCStreamConfiguration()
    // Keep the presentation and the receiving window in the same color space.
    config.colorSpaceName = CGColorSpace.sRGB
    config.width = 320
    config.height = 188
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    config.capturesAudio = false
    let source = SCStream(
      filter: SCContentFilter(desktopIndependentWindow: window),
      configuration: config, delegate: nil)
    try source.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
    stream = source
    try await source.startCapture()
  }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
    of type: SCStreamOutputType
  ) {
    guard stream === self.stream, let image = sampleBuffer.imageBuffer else { return }
    let ci = CIImage(cvPixelBuffer: image)
    guard
      let pixel = context.createCGImage(
        ci, from: CGRect(x: ci.extent.midX, y: ci.extent.midY, width: 1, height: 1)),
      let c = NSBitmapImageRep(cgImage: pixel).colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB)
    else { return }
    if c.greenComponent > 0.7 && max(c.redComponent, c.blueComponent) < 0.3 {
      color = "green"
    } else if c.blueComponent > 0.7 && max(c.redComponent, c.greenComponent) < 0.3 {
      color = "blue"
    } else if c.redComponent > 0.7 && max(c.greenComponent, c.blueComponent) < 0.3 {
      color = "red"
    } else {
      color = "other"
    }
  }

  func expect(_ expected: String) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while color != expected && ContinuousClock.now < deadline {
      if color == "red" { break }
      try await Task.sleep(for: .milliseconds(40))
    }
    guard color == expected else {
      print("FAIL expected", expected, "got", color)
      throw CocoaError(.coderInvalidValue)
    }
    print("PASS participant stream received", expected)
  }

  func stop() async throws {
    if let stream {
      self.stream = nil
      try await stream.stopCapture()
    }
  }
}
