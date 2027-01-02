import AppKit
import AudioToolbox
@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit

@MainActor public enum ScreenInput {
  static let telegram = ["ru.keepcoder.Telegram", "org.telegram.desktop"]

  public static var telegramIsActive: Bool {
    telegram.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
  }

  // Telegram puts its photo viewer in a separate screen-sized popup. Capturing
  // layer zero in this state would send the conversation behind the photo.
  static func selectedWindow(
    _ windows: [[String: Any]], pid: pid_t, bundle: String, displays: [CGRect]
  ) -> (id: CGWindowID, gallery: Bool)? {
    var normal: CGWindowID?
    var ambiguous = false
    for window in windows {
      guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
        let id = window[kCGWindowNumber as String] as? CGWindowID,
        let layer = window[kCGWindowLayer as String] as? Int,
        (window[kCGWindowAlpha as String] as? Double ?? 1) > 0
      else { continue }
      if normal == nil && layer == 0 { normal = id }
      guard telegram.contains(bundle), layer == NSWindow.Level.popUpMenu.rawValue else { continue }
      guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
        let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
      else { ambiguous = true; continue }
      // Never guess that the underlying chat is the intended target while
      // a large popup is animating or the connected displays are changing.
      if displays.isEmpty
        || displays.contains(where: {
          frame.width >= $0.width * 0.6 && frame.height >= $0.height * 0.6
        })
      {
        ambiguous = true
      }
      if displays.contains(where: { screen in
        abs(frame.minX - screen.minX) <= 2 && abs(frame.minY - screen.minY) <= 2
          && abs(frame.width - screen.width) <= 2 && abs(frame.height - screen.height) <= 2
      }) {
        return (id, true)
      }
    }
    if ambiguous { return nil }
    return normal.map { ($0, false) }
  }

  private static func foregroundWindow() -> (id: CGWindowID, gallery: Bool)? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
      let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
      ) as? [[String: Any]]
    else { return nil }
    let displays = NSScreen.screens.compactMap { screen -> CGRect? in
      guard
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
          as? CGDirectDisplayID
      else { return nil }
      return CGDisplayBounds(id)
    }
    return selectedWindow(
      list, pid: app.processIdentifier, bundle: app.bundleIdentifier ?? "", displays: displays)
  }

  public static var galleryVisible: Bool {
    telegramIsActive && foregroundWindow()?.gallery == true
  }

  private static func target() -> CGWindowID? { foregroundWindow()?.id }

  public static var pointerDisplay: NSScreen? {
    let point = NSEvent.mouseLocation
    let screens = NSScreen.screens
    return screens.first { NSMouseInRect(point, $0.frame, false) } ?? screens.first {
      let frame = $0.frame
      return (frame.minX...frame.maxX).contains(point.x) && (frame.minY...frame.maxY).contains(point.y)
    }
  }

  public struct Region: Sendable {
    public let displayID: CGDirectDisplayID
    public let screenFrame: CGRect
    public let rect: CGRect

    // The picker is flipped. Both it and ScreenCaptureKit use display-local
    // points measured from the top left, even for Retina and secondary displays.
    public init?(displayID: CGDirectDisplayID, screenFrame: CGRect, from: CGPoint, to: CGPoint) {
      guard [from.x, from.y, to.x, to.y, screenFrame.origin.x, screenFrame.origin.y,
        screenFrame.width, screenFrame.height].allSatisfy(\.isFinite),
        screenFrame.width > 0, screenFrame.height > 0 else { return nil }
      let bounds = CGRect(origin: .zero, size: screenFrame.size)
      let drag = CGRect(x: min(from.x, to.x), y: min(from.y, to.y),
        width: abs(to.x - from.x), height: abs(to.y - from.y))
      let clipped = drag.intersection(bounds)
      guard clipped.width >= 2, clipped.height >= 2 else { return nil }
      self.displayID = displayID
      self.screenFrame = screenFrame
      rect = clipped
    }

    @MainActor fileprivate var isCurrent: Bool {
      NSScreen.screens.contains {
        $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
          == displayID && $0.frame == screenFrame
      }
    }
  }

  public static let directCaptureDeclined = AssistantError(
    "Allow Slipglass to access your screen and system audio when prompted by macOS.")

  public static func isDirectCaptureDeclined(_ error: Error) -> Bool {
    if let streamError = error as? SCStreamError, streamError.code == .userDeclined {
      return true
    }
    if let assistantError = error as? AssistantError,
      assistantError.errorDescription == directCaptureDeclined.errorDescription
    {
      return true
    }
    return false
  }

  public static func png(display: Bool) async throws -> Data {
    try await capture(display: display, region: nil)
  }

  public static func png(region: Region) async throws -> Data {
    try await capture(display: true, region: region)
  }

  /// Triggers macOS 15's ScreenCaptureKit direct-access confirmation ("bypass the
  /// system private window picker") using a minimal 2x2 frame that is immediately
  /// discarded and never stored or transmitted.
  public static func probeCaptureAccess() async -> Bool {
    guard CGPreflightScreenCaptureAccess() else { return false }
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(
        true, onScreenWindowsOnly: true)
      try Task.checkCancellation()
      guard let display = content.displays.first else { return false }
      let own = content.applications.filter {
        $0.processID == getpid() || $0.bundleIdentifier == Bundle.main.bundleIdentifier
      }
      let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
      let width = min(2, max(1, Int(display.width)))
      let height = min(2, max(1, Int(display.height)))
      let config = SCStreamConfiguration()
      config.sourceRect = CGRect(x: 0, y: 0, width: width, height: height)
      config.width = width
      config.height = height
      config.showsCursor = false
      _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
      return true
    } catch {
      return false
    }
  }

  private static func capture(display: Bool, region: Region?) async throws -> Data {
    guard CGPreflightScreenCaptureAccess() else {
      throw AssistantError("Allow screen recording for Slipglass in System Settings.")
    }
    let unavailable = AssistantError(region == nil
      ? "Switch to the window you want to capture and try again."
      : "The display is unavailable. Select the area again.")
    let windowID = display ? nil : target()
    let screenID = region?.displayID ??
      (pointerDisplay?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
    guard display || windowID != nil else { throw unavailable }
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
    } catch let error as SCStreamError where error.code == .userDeclined {
      throw directCaptureDeclined
    }
    try Task.checkCancellation()
    let filter: SCContentFilter
    if let windowID {
      guard let window = content.windows.first(where: { $0.windowID == windowID }),
        window.owningApplication?.processID
          == NSWorkspace.shared.frontmostApplication?.processIdentifier,
        target() == windowID
      else { throw unavailable }
      filter = SCContentFilter(desktopIndependentWindow: window)
    } else {
      guard let screen = content.displays.first(where: { $0.displayID == screenID }) else {
        throw unavailable
      }
      let own = content.applications.filter {
        $0.processID == getpid() || $0.bundleIdentifier == Bundle.main.bundleIdentifier
      }
      guard !own.isEmpty else { throw unavailable }
      filter = SCContentFilter(display: screen, excludingApplications: own, exceptingWindows: [])
    }
    if let region, !region.isCurrent { throw unavailable }
    let config = try configuration(size: filter.contentRect.size,
      pixelScale: CGFloat(filter.pointPixelScale), region: region)
    let image: CGImage
    do {
      image = try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: config)
    } catch let error as SCStreamError where error.code == .userDeclined {
      throw directCaptureDeclined
    }
    try Task.checkCancellation()
    if let region, !region.isCurrent { throw unavailable }
    if let windowID, target() != windowID { throw unavailable }
    return try await encode(image)
  }

  static func configuration(size: CGSize, pixelScale: CGFloat, region: Region?) throws
    -> SCStreamConfiguration
  {
    if let region, region.screenFrame.size != size {
      throw AssistantError("The display changed. Select the area again.")
    }
    let output = region?.rect.size ?? size
    let scale = min(pixelScale, 2560 / max(output.width, output.height))
    guard scale.isFinite, scale > 0, output.width > 0, output.height > 0 else {
      throw AssistantError("The capture size is unavailable. Try again.")
    }
    let config = SCStreamConfiguration()
    if let region { config.sourceRect = region.rect }
    config.width = max(1, Int((output.width * scale).rounded()))
    config.height = max(1, Int((output.height * scale).rounded()))
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    return config
  }

  nonisolated private static func encode(_ image: CGImage) async throws -> Data {
    let data = NSMutableData()
    guard let dst = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
      throw AssistantError("PNG encoding failed.")
    }
    CGImageDestinationAddImage(dst, image, nil)
    guard CGImageDestinationFinalize(dst) else { throw AssistantError("PNG encoding failed.") }
    return data as Data
  }
}

struct VoiceBuffer {
  private var pcm = Data()
  private var audible = false
  mutating func append(_ samples: UnsafeRawBufferPointer) throws {
    let count = min(24_000 * 60 - pcm.count / 2, samples.count / 4)
    for i in 0..<count {
      let x = samples.loadUnaligned(fromByteOffset: i * 4, as: Float.self)
      guard x.isFinite else { throw AssistantError("Invalid audio.") }
      let value = Int16(max(-1, min(1, x)) * 32767)
      if abs(value) > 8 { audible = true }
      pcm.append(UInt8(truncatingIfNeeded: value))
      pcm.append(UInt8(truncatingIfNeeded: value >> 8))
    }
  }
  func wav() throws -> Data {
    guard audible else { throw AssistantError("No audio detected. Check the selected source.") }
    var header = Data("RIFF".utf8)
    func put<T: FixedWidthInteger>(_ v: T) {
      withUnsafeBytes(of: v.littleEndian) { header.append(contentsOf: $0) }
    }
    put(UInt32(36 + pcm.count))
    header.append(contentsOf: "WAVEfmt ".utf8)
    put(UInt32(16))
    put(UInt16(1))
    put(UInt16(1))
    put(UInt32(24000))
    put(UInt32(48000))
    put(UInt16(2))
    put(UInt16(16))
    header.append(contentsOf: "data".utf8)
    put(UInt32(pcm.count))
    header.append(pcm)
    return header
  }
}

private final class AudioOutput: NSObject, SCStreamOutput, SCStreamDelegate,
  AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable
{
  let queue = DispatchQueue(label: "com.greatlove.slipglass.callAudio")
  // State is accessed only on the sample handler queue.
  private var buffer = VoiceBuffer()
  private var failed = false
  private var onLevel: (@MainActor @Sendable (Double) -> Void)?
  private var lastLevelAt: ContinuousClock.Instant?
  private let interrupted: @MainActor @Sendable () -> Void
  init(interrupted: @escaping @MainActor @Sendable () -> Void) {
    self.interrupted = interrupted
  }
  func setLevelHandler(_ handler: (@MainActor @Sendable (Double) -> Void)?) {
    queue.async {
      self.onLevel = handler
      if handler == nil { self.lastLevelAt = nil }
    }
  }
  private func fail() {
    guard !failed else { return }
    failed = true
    onLevel = nil
    Task { @MainActor [interrupted] in interrupted() }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    interrupt()
  }
  func interrupt() {
    queue.async { self.fail() }
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    if type == .audio { append(sample) }
  }
  func captureOutput(
    _ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    append(sample)
  }
  private func append(_ sample: CMSampleBuffer) {
    guard sample.isValid, sample.dataReadiness == .ready, !failed else { return }
    guard let f = sample.formatDescription?.audioStreamBasicDescription,
      f.mFormatID == kAudioFormatLinearPCM, f.mSampleRate == 24_000,
      f.mChannelsPerFrame == 1, f.mBitsPerChannel == 32, f.mBytesPerFrame == 4,
      f.mFormatFlags & kAudioFormatFlagIsFloat != 0,
      f.mFormatFlags & kAudioFormatFlagIsBigEndian == 0
    else {
      fail()
      return
    }
    do {
      try sample.withAudioBufferList { list, _ in
        guard list.count == 1, let raw = list[0].mData else {
          throw AssistantError("Audio unavailable.")
        }
        let byteCount = min(sample.numSamples * 4, Int(list[0].mDataByteSize))
        let bytes = UnsafeRawBufferPointer(start: raw, count: byteCount)
        try buffer.append(bytes)
        if let onLevel {
          let now = ContinuousClock.now
          if lastLevelAt == nil || lastLevelAt!.duration(to: now) >= .milliseconds(50) {
            lastLevelAt = now
            let samples = byteCount / 4
            if samples > 0 {
              var sumSq = 0.0
              for i in 0..<samples {
                let s = Double(bytes.loadUnaligned(fromByteOffset: i * 4, as: Float.self))
                if s.isFinite { sumSq += s * s }
              }
              let rms = sqrt(sumSq / Double(samples))
              let db = 20.0 * log10(max(rms, 1e-5))
              let level = min(max((db + 52.0) / 40.0, 0.0), 1.0)
              Task { @MainActor in onLevel(level) }
            }
          }
        }
      }
    } catch { fail() }
  }
  func result() throws -> Data {
    try queue.sync {
      guard !failed else { throw AssistantError("Audio stream interrupted or unsupported.") }
      return try buffer.wav()
    }
  }
}

@MainActor public final class CallAudio {
  public nonisolated static let systemSource = "system"

  public nonisolated static func isValidBundleIdentifier(_ id: String) -> Bool {
    let parts = id.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count >= 2 else { return false }
    return parts.allSatisfy { segment in
      !segment.isEmpty
        && segment.allSatisfy { ch in
          ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_")
        }
    }
  }

  fileprivate static func makeAudioFilter(bundleID: String) async throws -> SCContentFilter {
    let isSystem = bundleID == Self.systemSource
    guard isSystem || Self.isValidBundleIdentifier(bundleID) else {
      throw AssistantError("Choose a valid audio source in Settings.")
    }
    guard CGPreflightScreenCaptureAccess() else {
      throw AssistantError("Allow Screen & System Audio Recording for Slipglass in System Settings.")
    }
    let unavailable = AssistantError(
      isSystem
        ? "Could not capture system audio. Allow Screen & System Audio Recording in System Settings."
        : "Open the selected app or switch Call audio to All system audio in Settings.")
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(
        true, onScreenWindowsOnly: false)
    } catch let error as SCStreamError where error.code == .userDeclined {
      throw ScreenInput.directCaptureDeclined
    }
    try Task.checkCancellation()
    guard let display = content.displays.first else { throw unavailable }
    if isSystem {
      let own = content.applications.filter {
        $0.processID == getpid() || $0.bundleIdentifier == Bundle.main.bundleIdentifier
      }
      return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
    }
    let roots = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
      .compactMap { $0.bundleURL?.resolvingSymlinksInPath().path }
    let apps = content.applications.filter { app in
      if app.bundleIdentifier == bundleID { return true }
      guard
        let path = NSRunningApplication(processIdentifier: app.processID)?.executableURL?
          .resolvingSymlinksInPath().path
      else { return false }
      return roots.contains { path.hasPrefix($0 + "/Contents/") }
    }
    guard apps.contains(where: { $0.bundleIdentifier == bundleID }) else { throw unavailable }
    return SCContentFilter(display: display, including: apps, exceptingWindows: [])
  }

  private let sink: AudioOutput
  private var stream: SCStream?
  private var cancelled = false
  public init(interrupted: @escaping @MainActor @Sendable () -> Void = {}) {
    sink = AudioOutput(interrupted: interrupted)
  }
  public func start(bundleID: String) async throws {
    let filter = try await Self.makeAudioFilter(bundleID: bundleID)
    guard !cancelled, !Task.isCancelled else { throw CancellationError() }
    let cfg = SCStreamConfiguration()
    cfg.capturesAudio = true
    cfg.captureMicrophone = false
    cfg.excludesCurrentProcessAudio = true
    cfg.sampleRate = 24000
    cfg.channelCount = 1
    cfg.width = 2
    cfg.height = 2
    let source = SCStream(filter: filter, configuration: cfg, delegate: sink)
    try source.addStreamOutput(sink, type: .audio, sampleHandlerQueue: sink.queue)
    do {
      try await source.startCapture()
      guard !cancelled, !Task.isCancelled else { throw CancellationError() }
      stream = source
    } catch let error as SCStreamError where error.code == .userDeclined {
      try? await source.stopCapture()
      throw ScreenInput.directCaptureDeclined
    } catch {
      try? await source.stopCapture()
      throw error
    }
  }
  public func stop() async throws -> Data {
    guard let source = stream else { throw AssistantError("Recording unavailable.") }
    stream = nil
    try await source.stopCapture()
    try Task.checkCancellation()
    return try sink.result()
  }
  public func cancel() {
    cancelled = true
    guard let source = stream else { return }
    stream = nil
    Task { try? await source.stopCapture() }
  }
}

private final class LiveAudioOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
  let queue = DispatchQueue(label: "com.greatlove.slipglass.live-audio")
  private let onSamples: @Sendable ([Float], Double) -> Void
  private let onLevel: (@MainActor @Sendable (Double) -> Void)?
  private let interrupted: @MainActor @Sendable () -> Void
  private var failed = false
  private var lastLevelTime: UInt64 = 0

  init(
    onSamples: @escaping @Sendable ([Float], Double) -> Void,
    onLevel: (@MainActor @Sendable (Double) -> Void)?,
    interrupted: @escaping @MainActor @Sendable () -> Void
  ) {
    self.onSamples = onSamples
    self.onLevel = onLevel
    self.interrupted = interrupted
  }

  private func fail() {
    guard !failed else { return }
    failed = true
    Task { @MainActor [interrupted] in interrupted() }
  }

  func stream(_ stream: SCStream, didStopWithError error: any Error) {
    queue.async { self.fail() }
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .audio, !failed, CMSampleBufferIsValid(sample),
      let format = CMSampleBufferGetFormatDescription(sample),
      let desc = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
      desc.mFormatID == kAudioFormatLinearPCM,
      desc.mChannelsPerFrame >= 1,
      desc.mSampleRate >= 8000
    else { return }
    let isFloat = (desc.mFormatFlags & kAudioFormatFlagIsFloat) != 0
    let isInt = (desc.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0
    let isBigEndian = (desc.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0
    let isNonInterleaved = (desc.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
    guard !isBigEndian, (isFloat && desc.mBitsPerChannel == 32) || (isInt && desc.mBitsPerChannel == 16)
    else { return }

    let bufferCount = isNonInterleaved ? Int(desc.mChannelsPerFrame) : 1
    let listSize =
      MemoryLayout<AudioBufferList>.size + max(0, bufferCount - 1) * MemoryLayout<AudioBuffer>.size
    let rawList = UnsafeMutableRawPointer.allocate(
      byteCount: listSize, alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { rawList.deallocate() }
    let listPtr = rawList.bindMemory(to: AudioBufferList.self, capacity: 1)
    var block: CMBlockBuffer?
    let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
      sample, bufferListSizeNeededOut: nil, bufferListOut: listPtr, bufferListSize: listSize,
      blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
      flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block)
    guard status == noErr else { return }

    let buffers = UnsafeMutableAudioBufferListPointer(listPtr)
    guard let first = buffers.first, let dataPtr = first.mData, first.mDataByteSize > 0 else { return }
    let channels = Int(desc.mChannelsPerFrame)
    let samples: [Float]

    if isFloat {
      let totalFloats = Int(first.mDataByteSize) / 4
      if isNonInterleaved || channels == 1 {
        let count = totalFloats
        var mono = [Float](repeating: 0, count: count)
        if isNonInterleaved && buffers.count > 1 {
          let scale = 1.0 / Float(buffers.count)
          for ch in buffers {
            guard let ptr = ch.mData else { continue }
            let n = min(count, Int(ch.mDataByteSize) / 4)
            let src = ptr.bindMemory(to: Float.self, capacity: n)
            for i in 0..<n {
              let v = src[i]
              if v.isFinite { mono[i] += v * scale }
            }
          }
        } else {
          let src = dataPtr.bindMemory(to: Float.self, capacity: count)
          for i in 0..<count {
            let v = src[i]
            mono[i] = v.isFinite ? v : 0
          }
        }
        samples = mono
      } else {
        let frameCount = totalFloats / channels
        var mono = [Float](repeating: 0, count: frameCount)
        let src = dataPtr.bindMemory(to: Float.self, capacity: totalFloats)
        let scale = 1.0 / Float(channels)
        for i in 0..<frameCount {
          var sum: Float = 0
          for c in 0..<channels {
            let v = src[i * channels + c]
            if v.isFinite { sum += v }
          }
          mono[i] = sum * scale
        }
        samples = mono
      }
    } else {
      let totalInt16 = Int(first.mDataByteSize) / 2
      let frameCount = (isNonInterleaved || channels == 1) ? totalInt16 : (totalInt16 / channels)
      var mono = [Float](repeating: 0, count: frameCount)
      let src = dataPtr.bindMemory(to: Int16.self, capacity: totalInt16)
      if isNonInterleaved || channels == 1 {
        for i in 0..<frameCount { mono[i] = Float(src[i]) / 32768.0 }
      } else {
        let scale = 1.0 / Float(channels) / 32768.0
        for i in 0..<frameCount {
          var sum: Float = 0
          for c in 0..<channels { sum += Float(src[i * channels + c]) }
          mono[i] = sum * scale
        }
      }
      samples = mono
    }

    guard !samples.isEmpty else { return }
    onSamples(samples, desc.mSampleRate)

    if let onLevel {
      let now = DispatchTime.now().uptimeNanoseconds
      if now - lastLevelTime >= 60_000_000 {
        lastLevelTime = now
        var sumSq = 0.0
        for s in samples { sumSq += Double(s) * Double(s) }
        let rms = sqrt(sumSq / Double(samples.count))
        let db = 20.0 * log10(max(rms, 1e-5))
        let level = min(max((db + 52.0) / 40.0, 0.0), 1.0)
        Task { @MainActor in onLevel(level) }
      }
    }
  }
}

/// Continuous streaming ScreenCaptureKit audio source for Live Call (unbounded duration, 16 kHz mono).
@MainActor public final class LiveCallAudio {
  private var stream: SCStream?
  private var sink: LiveAudioOutput?
  private var cancelled = false

  public init() {}

  public func start(
    bundleID: String,
    onSamples: @escaping @Sendable ([Float], Double) -> Void,
    onLevel: (@MainActor @Sendable (Double) -> Void)? = nil,
    interrupted: @escaping @MainActor @Sendable () -> Void
  ) async throws {
    cancelled = false
    let filter = try await CallAudio.makeAudioFilter(bundleID: bundleID)
    guard !cancelled, !Task.isCancelled else { throw CancellationError() }
    let cfg = SCStreamConfiguration()
    cfg.capturesAudio = true
    cfg.captureMicrophone = false
    cfg.excludesCurrentProcessAudio = true
    cfg.sampleRate = 16000
    cfg.channelCount = 1
    cfg.width = 2
    cfg.height = 2
    let output = LiveAudioOutput(onSamples: onSamples, onLevel: onLevel, interrupted: interrupted)
    let source = SCStream(filter: filter, configuration: cfg, delegate: output)
    try source.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
    do {
      try await source.startCapture()
      guard !cancelled, !Task.isCancelled else {
        try? await source.stopCapture()
        throw CancellationError()
      }
      sink = output
      stream = source
    } catch let error as SCStreamError where error.code == .userDeclined {
      try? await source.stopCapture()
      throw ScreenInput.directCaptureDeclined
    } catch {
      try? await source.stopCapture()
      throw error
    }
  }

  public func stop() {
    cancelled = true
    sink = nil
    guard let source = stream else { return }
    stream = nil
    Task { try? await source.stopCapture() }
  }
}

// Serialize device configuration and the blocking start/stop operations away
// from the main actor. Samples use the same bounded PCM buffer as call audio.
private actor MicrophoneDevice {
  private let session = AVCaptureSession()
  private var observers: [NSObjectProtocol] = []
  private var cancelled = false

  func start(_ sink: AudioOutput) throws {
    try Task.checkCancellation()
    guard !cancelled else { throw CancellationError() }
    guard let device = AVCaptureDevice.default(for: .audio) else {
      throw AssistantError("No microphone found.")
    }
    let input = try AVCaptureDeviceInput(device: device)
    let output = AVCaptureAudioDataOutput()
    output.audioSettings = [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24_000,
      AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32,
      AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false,
    ]
    output.setSampleBufferDelegate(sink, queue: sink.queue)
    let unavailable = AssistantError("Could not connect to the microphone.")
    guard session.canAddInput(input) else { throw unavailable }
    session.addInput(input)
    guard session.canAddOutput(output) else { throw unavailable }
    session.addOutput(output)
    let events: [(Notification.Name, AnyObject)] = [
      (AVCaptureSession.runtimeErrorNotification, session),
      (AVCaptureSession.wasInterruptedNotification, session),
      (AVCaptureDevice.wasDisconnectedNotification, device),
    ]
    observers = events.map { name, source in
      NotificationCenter.default.addObserver(forName: name, object: source, queue: nil) {
        [weak sink] _ in sink?.interrupt()
      }
    }
    session.startRunning()
    guard session.isRunning && device.isConnected else {
      stop()
      throw unavailable
    }
  }

  @discardableResult func stop() -> Bool {
    guard !cancelled else { return false }
    cancelled = true
    let healthy = session.isRunning
      && (session.inputs.first as? AVCaptureDeviceInput)?.device.isConnected == true
    session.stopRunning()
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
    observers.removeAll()
    return healthy
  }
}

@MainActor public final class MicrophoneAudio {
  private let device = MicrophoneDevice()
  private let sink: AudioOutput
  public init(interrupted: @escaping @MainActor @Sendable () -> Void) {
    sink = AudioOutput(interrupted: interrupted)
  }

  public func setLevelHandler(_ handler: (@MainActor @Sendable (Double) -> Void)?) {
    sink.setLevelHandler(handler)
  }

  public func start() async throws {
    try Task.checkCancellation()
    guard await AVCaptureDevice.requestAccess(for: .audio) else {
      throw AssistantError("Allow microphone access for Slipglass in System Settings.")
    }
    try Task.checkCancellation()
    try await device.start(sink)
    if Task.isCancelled {
      sink.setLevelHandler(nil)
      await device.stop()
      throw CancellationError()
    }
  }

  public func stop() async throws -> Data {
    sink.setLevelHandler(nil)
    guard await device.stop() else { throw AssistantError("Microphone disconnected.") }
    try Task.checkCancellation()
    return try sink.result()
  }

  public func cancel() {
    sink.setLevelHandler(nil)
    Task { [device] in await device.stop() }
  }
}
