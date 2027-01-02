import Foundation
import TinyASR
import zlib

public enum LiveLanguage: String, Codable, CaseIterable, Sendable {
  case auto = "auto"
  case english = "en"
  case russian = "ru"
  case ukrainian = "uk"

  public var label: String {
    switch self {
    case .auto: "Auto (EN, RU, UK)"
    case .english: "English"
    case .russian: "Russian"
    case .ukrainian: "Ukrainian"
    }
  }
}

public struct LiveModelDescriptor: Sendable, Equatable {
  public let id: String
  public let url: URL
  public let minLibVersion: UInt32
  public let approximateBytes: Int64

  public init(id: String, url: URL, minLibVersion: UInt32, approximateBytes: Int64) {
    self.id = id
    self.url = url
    self.minLibVersion = minLibVersion
    self.approximateBytes = approximateBytes
  }
}

public struct TinyASRManifestEntry: Decodable, Sendable, Equatable {
  public let languages: [String]
  public let model: String
  public let version: UInt32
}

public enum TinyASRModelManifest {
  public static let manifestURL = URL(
    string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models.json")!

  private static let helpers: Set<String> = ["tinylid", "tinypar", "silero-vad"]

  public static let fallbackEntries: [TinyASRManifestEntry] = [
    TinyASRManifestEntry(
      languages: ["silero-vad"],
      model: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/silero_vad.onnx.gz",
      version: 10),
    TinyASRManifestEntry(
      languages: ["tinylid"],
      model: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/tinylid.bin.gz",
      version: 10),
    TinyASRManifestEntry(
      languages: ["en-US", "en-CA", "en-GB", "en-AU"],
      model: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/en.tzf.gz",
      version: 11),
    TinyASRManifestEntry(
      languages: ["en", "ru", "uk"],
      model: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/en-ru-uk.tzf.gz",
      version: 10),
  ]

  public static func baseKey(_ code: String) -> String {
    let normalized = code.replacingOccurrences(of: "_", with: "-").lowercased()
    if helpers.contains(normalized) { return normalized }
    return normalized.split(separator: "-", maxSplits: 1).first.map(String.init) ?? normalized
  }

  /// Resolves per base language following TinyASR's official version/variant rule:
  /// highest version <= libVersion, then most variants for that base language.
  public static func resolve(
    entries: [TinyASRManifestEntry], libVersion: UInt32
  ) -> [String: TinyASRManifestEntry] {
    struct Winner {
      let version: UInt32
      let count: Int
      let codes: [String]
      let entry: TinyASRManifestEntry
    }
    var best = [String: Winner]()
    for entry in entries where entry.version <= libVersion {
      var byBase = [String: [String]]()
      for code in entry.languages {
        byBase[baseKey(code), default: []].append(code)
      }
      for (base, codes) in byBase {
        let candidate = Winner(version: entry.version, count: codes.count, codes: codes, entry: entry)
        if let current = best[base] {
          if (candidate.version, candidate.count) > (current.version, current.count) {
            best[base] = candidate
          }
        } else {
          best[base] = candidate
        }
      }
    }
    var resolved = [String: TinyASRManifestEntry]()
    for winner in best.values {
      for code in winner.codes {
        resolved[code.replacingOccurrences(of: "_", with: "-").lowercased()] = winner.entry
      }
    }
    return resolved
  }

  private static func approximateSize(for filename: String) -> Int64 {
    switch filename {
    case "silero_vad.onnx": 2_200_000
    case "tinylid.bin": 4_400_000
    case "en-ru-uk.tzf": 34_000_000
    case "en.tzf": 36_000_000
    default: 35_000_000
    }
  }

  private static func unpackedFilename(for modelURL: URL) -> String {
    let name = modelURL.lastPathComponent
    return name.hasSuffix(".gz") ? String(name.dropLast(3)) : name
  }

  public static func requiredFiles(
    for language: LiveLanguage, entries: [TinyASRManifestEntry] = fallbackEntries,
    libVersion: UInt32 = tinyasr_version()
  ) -> [LiveModelDescriptor] {
    let resolved = resolve(entries: entries, libVersion: libVersion)
    let keys: [String]
    switch language {
    case .english: keys = ["silero-vad", "en-us"]
    case .russian, .ukrainian: keys = ["silero-vad", "ru"]
    case .auto: keys = ["silero-vad", "tinylid", "ru", "en-us"]
    }
    var seen = Set<String>()
    var descriptors = [LiveModelDescriptor]()
    for key in keys {
      let entry = resolved[key] ?? resolved[baseKey(key)]
      guard let entry, let url = URL(string: entry.model) else { continue }
      let id = unpackedFilename(for: url)
      guard seen.insert(id).inserted else { continue }
      descriptors.append(
        LiveModelDescriptor(
          id: id, url: url, minLibVersion: entry.version,
          approximateBytes: approximateSize(for: id)))
    }
    return descriptors
  }
}

public final class TinyASRModelStore: Sendable {
  public let directory: URL

  public static var libraryVersion: UInt32 { tinyasr_version() }

  public static var defaultDirectory: URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      .first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
    return support
      .appendingPathComponent("Slipglass", isDirectory: true)
      .appendingPathComponent("models", isDirectory: true)
      .appendingPathComponent("tinyasr", isDirectory: true)
  }

  public init(directory: URL = TinyASRModelStore.defaultDirectory) {
    self.directory = directory
  }

  public func fileURL(for id: String) -> URL {
    directory.appendingPathComponent(id)
  }

  public func isFilePresent(_ id: String) -> Bool {
    let path = fileURL(for: id).path
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
      let size = attrs[.size] as? NSNumber
    else { return false }
    return size.int64Value > 1024
  }

  public func isReady(for language: LiveLanguage) -> Bool {
    TinyASRModelManifest.requiredFiles(for: language).allSatisfy { isFilePresent($0.id) }
  }

  public func installedBytes() -> Int64 {
    guard let urls = try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
    else { return 0 }
    var total: Int64 = 0
    for url in urls where !url.pathExtension.lowercased().hasSuffix("tmp") {
      if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
        total += Int64(size)
      }
    }
    return total
  }

  public func invalidateFile(_ id: String) {
    try? FileManager.default.removeItem(at: fileURL(for: id))
  }

  public func removeAllModels() throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: directory.path) else { return }
    let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    for url in urls {
      try fm.removeItem(at: url)
    }
  }

  public func ensureModels(
    for language: LiveLanguage,
    session: URLSession = .shared,
    onProgress: @escaping @Sendable (Double, String) -> Void = { _, _ in }
  ) async throws {
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    let required = TinyASRModelManifest.requiredFiles(for: language)
    let missing = required.filter { !isFilePresent($0.id) }
    guard !missing.isEmpty else {
      onProgress(1.0, "Ready")
      return
    }
    let totalApprox = max(1, missing.reduce(Int64(0)) { $0 + $1.approximateBytes })
    var completedApprox: Int64 = 0
    for (index, item) in missing.enumerated() {
      try Task.checkCancellation()
      let stepLabel = "Downloading speech models (\(index + 1)/\(missing.count))…"
      let baseCompleted = completedApprox
      onProgress(Double(baseCompleted) / Double(totalApprox), stepLabel)
      try await downloadAndUnpack(item, session: session) { fraction in
        let done = Double(baseCompleted) + Double(item.approximateBytes) * min(max(fraction, 0), 1)
        onProgress(min(0.99, done / Double(totalApprox)), stepLabel)
      }
      completedApprox += item.approximateBytes
    }
    onProgress(1.0, "Ready")
  }

  private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let expectedFallback: Int64
    private let onProgress: @Sendable (Double) -> Void
    private var lastReported: Int64 = 0

    init(expectedFallback: Int64, onProgress: @escaping @Sendable (Double) -> Void) {
      self.expectedFallback = expectedFallback
      self.onProgress = onProgress
    }

    func urlSession(
      _ session: URLSession, downloadTask: URLSessionDownloadTask,
      didFinishDownloadingTo location: URL
    ) {}

    func urlSession(
      _ session: URLSession, downloadTask: URLSessionDownloadTask,
      didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
      totalBytesExpectedToWrite: Int64
    ) {
      guard totalBytesWritten - lastReported >= 262_144 else { return }
      lastReported = totalBytesWritten
      let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedFallback
      let fraction = Double(totalBytesWritten) / Double(max(1, expected))
      onProgress(min(0.92, max(0, fraction) * 0.92))
    }
  }

  private func downloadAndUnpack(
    _ descriptor: LiveModelDescriptor,
    session: URLSession,
    onProgress: @escaping @Sendable (Double) -> Void
  ) async throws {
    guard descriptor.url.scheme?.lowercased() == "https" else {
      throw AssistantError("Speech model URL must use HTTPS.")
    }
    let fm = FileManager.default
    let gzTemp = directory.appendingPathComponent(".\(descriptor.id).\(UUID().uuidString).gz.tmp")
    let outTemp = directory.appendingPathComponent(".\(descriptor.id).\(UUID().uuidString).tmp")
    defer {
      try? fm.removeItem(at: gzTemp)
      try? fm.removeItem(at: outTemp)
    }

    var request = URLRequest(url: descriptor.url)
    request.timeoutInterval = 180
    let delegate = DownloadProgressDelegate(
      expectedFallback: descriptor.approximateBytes, onProgress: onProgress)
    let (downloadedURL, response) = try await session.download(for: request, delegate: delegate)
    defer { try? fm.removeItem(at: downloadedURL) }
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else {
      throw AssistantError("Could not download speech model (\(descriptor.id), HTTP \(status)).")
    }
    try Task.checkCancellation()
    try fm.moveItem(at: downloadedURL, to: gzTemp)
    onProgress(0.95)

    if descriptor.url.pathExtension.lowercased() == "gz" {
      try Self.gunzipFile(from: gzTemp, to: outTemp)
    } else {
      try fm.moveItem(at: gzTemp, to: outTemp)
    }

    let destination = fileURL(for: descriptor.id)
    if fm.fileExists(atPath: destination.path) {
      _ = try fm.replaceItemAt(destination, withItemAt: outTemp)
    } else {
      try fm.moveItem(at: outTemp, to: destination)
    }
    onProgress(1.0)
  }

  public static func gunzipFile(from source: URL, to destination: URL) throws {
    guard let gz = gzopen(source.path, "rb") else {
      throw AssistantError("Could not read downloaded speech model.")
    }
    defer { gzclose(gz) }
    FileManager.default.createFile(atPath: destination.path, contents: nil)
    let output = try FileHandle(forWritingTo: destination)
    defer { try? output.close() }

    var buffer = [UInt8](repeating: 0, count: 65_536)
    var written = 0
    while true {
      let readCount = buffer.withUnsafeMutableBytes { ptr -> Int32 in
        guard let base = ptr.baseAddress else { return -1 }
        return gzread(gz, base, UInt32(ptr.count))
      }
      if readCount < 0 {
        throw AssistantError("Speech model download was corrupted. Try again.")
      }
      if readCount == 0 { break }
      try output.write(contentsOf: Data(buffer[0..<Int(readCount)]))
      written += Int(readCount)
    }
    guard written > 0 else {
      throw AssistantError("Downloaded speech model was empty.")
    }
  }
}

/// Pure streaming linear resampler from any input sample rate to 16 kHz mono Float.
public struct LinearResampler: Sendable {
  public static let targetRate: Double = 16_000
  private var previousSample: Float = 0
  private var hasPrevious = false
  private var phase: Double = 0

  public init() {}

  public mutating func reset() {
    previousSample = 0
    hasPrevious = false
    phase = 0
  }

  public mutating func process(_ input: [Float], inputRate: Double) -> [Float] {
    guard !input.isEmpty, inputRate > 0 else { return [] }
    if abs(inputRate - Self.targetRate) < 1.0 {
      previousSample = input[input.count - 1]
      hasPrevious = true
      return input
    }
    let step = inputRate / Self.targetRate
    var output = [Float]()
    output.reserveCapacity(Int(Double(input.count) / step) + 2)
    var pos = phase
    let count = Double(input.count)
    while pos < count {
      let index = Int(floor(pos))
      let frac = Float(pos - Double(index))
      let s0: Float = index < 0 ? (hasPrevious ? previousSample : input[0]) : input[index]
      let nextIndex = index + 1
      let s1: Float
      if nextIndex < input.count {
        s1 = input[max(0, nextIndex)]
      } else {
        break
      }
      output.append(s0 + (s1 - s0) * frac)
      pos += step
    }
    phase = pos - count
    previousSample = input[input.count - 1]
    hasPrevious = true
    return output
  }
}

/// Bounded in-memory rolling transcript for Live Call (default last 90 seconds).
public struct LiveTranscriptBuffer: Sendable, Equatable {
  public struct TimedWord: Sendable, Equatable {
    public let text: String
    public let join: Bool
    public let start: TimeInterval
    public let end: TimeInterval

    public init(text: String, join: Bool = false, start: TimeInterval, end: TimeInterval) {
      self.text = text
      self.join = join
      self.start = start
      self.end = end
    }
  }

  public struct Segment: Sendable, Equatable {
    public let at: TimeInterval
    public let audioStart: TimeInterval?
    public let audioEnd: TimeInterval?
    public let text: String
    public let words: [TimedWord]
    public init(
      at: TimeInterval, text: String, audioStart: TimeInterval? = nil,
      audioEnd: TimeInterval? = nil, words: [TimedWord] = []
    ) {
      self.at = at
      self.audioStart = audioStart
      self.audioEnd = audioEnd
      self.text = text
      self.words = words
    }
  }

  public static func joinTimedWords(_ words: [TimedWord]) -> String {
    var out = ""
    for word in words where !word.text.isEmpty {
      if !out.isEmpty && !word.join && !out.hasSuffix("\n") {
        out.append(" ")
      }
      out.append(word.text)
    }
    return out.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public let retentionSeconds: TimeInterval
  public let maxCharacters: Int
  public private(set) var segments: [Segment] = []
  public private(set) var partial: String = ""
  public private(set) var partialAt: TimeInterval?
  public private(set) var partialAudioStart: TimeInterval?
  public private(set) var partialAudioEnd: TimeInterval?
  public private(set) var partialWords: [TimedWord] = []
  public private(set) var lastAnsweredAt: TimeInterval?
  public private(set) var lastAnsweredAudioAt: TimeInterval?

  public init(retentionSeconds: TimeInterval = 90, maxCharacters: Int = 4000) {
    self.retentionSeconds = retentionSeconds
    self.maxCharacters = maxCharacters
  }

  public var latestAudioTime: TimeInterval? {
    var best: TimeInterval?
    for seg in segments {
      if let end = seg.words.map(\.end).max() ?? seg.audioEnd ?? seg.audioStart {
        best = max(best ?? end, end)
      }
    }
    if let pEnd = partialWords.map(\.end).max() ?? partialAudioEnd ?? partialAudioStart {
      best = max(best ?? pEnd, pEnd)
    }
    return best
  }

  public var combinedText: String {
    var parts = segments.map(\.text)
    let trimmedPartial = partial.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedPartial.isEmpty {
      parts.append(trimmedPartial)
    }
    return parts.joined(separator: " ")
  }

  public var hasSpeech: Bool {
    !combinedText.isEmpty
  }

  private func isNewerThanAnswer(at: TimeInterval?, audioEnd: TimeInterval?) -> Bool {
    if let lastAudio = lastAnsweredAudioAt, let audioEnd {
      return audioEnd > lastAudio + 1e-6
    }
    guard let lastAnsweredAt else { return true }
    guard let at else { return true }
    return at > lastAnsweredAt
  }

  public var hasNewSpeechSinceAnswer: Bool {
    let trimmedPartial = partial.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedPartial.isEmpty {
      if let lastAudio = lastAnsweredAudioAt, !partialWords.isEmpty {
        if partialWords.contains(where: { $0.end > lastAudio + 1e-6 }) { return true }
      } else if isNewerThanAnswer(at: partialAt, audioEnd: partialAudioEnd ?? partialAudioStart) {
        return true
      }
    }
    return segments.contains { seg in
      if let lastAudio = lastAnsweredAudioAt, !seg.words.isEmpty {
        return seg.words.contains { $0.end > lastAudio + 1e-6 }
      }
      return isNewerThanAnswer(at: seg.at, audioEnd: seg.audioEnd ?? seg.audioStart)
    }
  }

  public mutating func appendCommitted(
    _ text: String, at timestamp: TimeInterval, audioStart: TimeInterval? = nil,
    audioEnd: TimeInterval? = nil, words: [TimedWord] = []
  ) {
    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { return }
    let resolvedStart = words.map(\.start).min() ?? audioStart
    let resolvedEnd = words.map(\.end).max() ?? audioEnd
    let segment = Segment(
      at: timestamp, text: cleaned, audioStart: resolvedStart, audioEnd: resolvedEnd, words: words)
    if let newStart = segment.audioStart ?? segment.audioEnd {
      // Maintain chronological audio order when replaying a replaced audio range.
      if let insertAt = segments.firstIndex(where: {
        ($0.audioStart ?? $0.audioEnd ?? .greatestFiniteMagnitude) > newStart
      }) {
        segments.insert(segment, at: insertAt)
      } else {
        segments.append(segment)
      }
    } else {
      segments.append(segment)
    }
    partial = ""
    partialAt = nil
    partialAudioStart = nil
    partialAudioEnd = nil
    partialWords = []
    prune(now: timestamp)
  }

  public mutating func updatePartial(
    _ text: String, at timestamp: TimeInterval, audioStart: TimeInterval? = nil,
    audioEnd: TimeInterval? = nil, words: [TimedWord] = []
  ) {
    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if cleaned.isEmpty {
      partial = ""
      partialAt = nil
      partialAudioStart = nil
      partialAudioEnd = nil
      partialWords = []
    } else {
      partial = cleaned
      partialAt = timestamp
      partialAudioStart = words.map(\.start).min() ?? audioStart
      partialAudioEnd = words.map(\.end).max() ?? audioEnd
      partialWords = words
    }
    prune(now: timestamp)
  }

  /// Drops any words/segments/partial overlapping the given source-audio range `[from, to]` while
  /// preserving earlier words of partially-overlapping segments and the answered watermark.
  public mutating func replaceAudioRange(from start: TimeInterval, to end: TimeInterval) {
    guard end >= start else { return }
    if !partialWords.isEmpty {
      let kept = partialWords.filter { !($0.end >= start - 1e-6 && $0.start <= end + 1e-6) }
      let joined = Self.joinTimedWords(kept)
      if joined.isEmpty {
        partial = ""
        partialAt = nil
        partialAudioStart = nil
        partialAudioEnd = nil
        partialWords = []
      } else {
        partial = joined
        partialWords = kept
        partialAudioStart = kept.map(\.start).min()
        partialAudioEnd = kept.map(\.end).max()
      }
    } else if let pEnd = partialAudioEnd ?? partialAudioStart {
      let pStart = partialAudioStart ?? pEnd
      if pEnd >= start - 1e-6 && pStart <= end + 1e-6 {
        partial = ""
        partialAt = nil
        partialAudioStart = nil
        partialAudioEnd = nil
      }
    } else {
      partial = ""
      partialAt = nil
      partialAudioStart = nil
      partialAudioEnd = nil
    }

    var updated = [Segment]()
    updated.reserveCapacity(segments.count)
    for seg in segments {
      if !seg.words.isEmpty {
        let kept = seg.words.filter { !($0.end >= start - 1e-6 && $0.start <= end + 1e-6) }
        let joined = Self.joinTimedWords(kept)
        if !joined.isEmpty {
          updated.append(
            Segment(
              at: seg.at, text: joined, audioStart: kept.map(\.start).min(),
              audioEnd: kept.map(\.end).max(), words: kept))
        }
      } else if let sEnd = seg.audioEnd ?? seg.audioStart {
        let sStart = seg.audioStart ?? sEnd
        if !(sEnd >= start - 1e-6 && sStart <= end + 1e-6) {
          updated.append(seg)
        }
      } else {
        updated.append(seg)
      }
    }
    segments = updated
  }

  public mutating func markAnswered(at timestamp: TimeInterval, audioAt: TimeInterval? = nil) {
    lastAnsweredAt = timestamp
    if let watermark = audioAt ?? latestAudioTime {
      lastAnsweredAudioAt = max(lastAnsweredAudioAt ?? watermark, watermark)
    }
  }

  public mutating func clear() {
    segments.removeAll()
    partial = ""
    partialAt = nil
    partialAudioStart = nil
    partialAudioEnd = nil
    partialWords = []
    lastAnsweredAt = nil
    lastAnsweredAudioAt = nil
  }

  private static func tailClipped(_ text: String, limit: Int) -> String {
    guard limit > 0 else { return "" }
    guard text.count > limit else { return text }
    return String(text.suffix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public mutating func prune(now: TimeInterval) {
    let cutoff = now - retentionSeconds
    if let pAt = partialAt, pAt < cutoff {
      partial = ""
      partialAt = nil
      partialAudioStart = nil
      partialAudioEnd = nil
      partialWords = []
    }
    segments.removeAll { $0.at < cutoff }

    let limit = max(1, maxCharacters)
    if partial.count > limit {
      partial = Self.tailClipped(partial, limit: limit)
      partialWords = []
    }

    let partialCost = partial.isEmpty ? 0 : partial.count
    while !segments.isEmpty {
      let segmentsChars = segments.reduce(0) { $0 + $1.text.count } + max(0, segments.count - 1)
      let separatorCost = partialCost > 0 ? 1 : 0
      if segmentsChars + separatorCost + partialCost <= limit { break }
      if segments.count > 1 || partialCost > 0 {
        segments.removeFirst()
      } else {
        let only = segments[0]
        segments[0] = Segment(
          at: only.at, text: Self.tailClipped(only.text, limit: limit),
          audioStart: only.audioStart, audioEnd: only.audioEnd)
        break
      }
    }
  }

  /// Builds a concise prompt payload focusing the model on the newest speech since the last answer
  /// while retaining short earlier call context, strictly bounded by `maxCharacters`.
  public func buildPromptText() -> String? {
    let limit = max(1, maxCharacters)
    let trimmedPartial = partial.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !segments.isEmpty || !trimmedPartial.isEmpty else { return nil }
    if lastAnsweredAt != nil || lastAnsweredAudioAt != nil {
      var earlier = [String]()
      var newer = [String]()
      for seg in segments {
        if let lastAudio = lastAnsweredAudioAt, !seg.words.isEmpty {
          let beforeWords = seg.words.filter { $0.end <= lastAudio + 1e-6 }
          let afterWords = seg.words.filter { $0.end > lastAudio + 1e-6 }
          let beforeText = Self.joinTimedWords(beforeWords)
          let afterText = Self.joinTimedWords(afterWords)
          if !beforeText.isEmpty { earlier.append(beforeText) }
          if !afterText.isEmpty { newer.append(afterText) }
        } else if isNewerThanAnswer(at: seg.at, audioEnd: seg.audioEnd ?? seg.audioStart) {
          newer.append(seg.text)
        } else {
          earlier.append(seg.text)
        }
      }
      if !trimmedPartial.isEmpty {
        if let lastAudio = lastAnsweredAudioAt, !partialWords.isEmpty {
          let beforeWords = partialWords.filter { $0.end <= lastAudio + 1e-6 }
          let afterWords = partialWords.filter { $0.end > lastAudio + 1e-6 }
          let beforeText = Self.joinTimedWords(beforeWords)
          let afterText = Self.joinTimedWords(afterWords)
          if !beforeText.isEmpty { earlier.append(beforeText) }
          if !afterText.isEmpty { newer.append(afterText) }
        } else if isNewerThanAnswer(at: partialAt, audioEnd: partialAudioEnd ?? partialAudioStart) {
          newer.append(trimmedPartial)
        } else {
          earlier.append(trimmedPartial)
        }
      }
      if !earlier.isEmpty && !newer.isEmpty {
        let newerText = Self.tailClipped(newer.joined(separator: " "), limit: limit)
        let prefix = "[Earlier in call]\n"
        let middle = "\n\n[Latest spoken]\n"
        let overhead = prefix.count + middle.count + newerText.count
        if overhead < limit {
          let budget = limit - overhead
          earlier = Array(earlier.suffix(6))
          var earlierText = earlier.joined(separator: " ")
          while earlier.count > 1 && earlierText.count > budget {
            earlier.removeFirst()
            earlierText = earlier.joined(separator: " ")
          }
          if earlierText.count > budget {
            earlierText = Self.tailClipped(earlierText, limit: budget)
          }
          if !earlierText.isEmpty {
            return "\(prefix)\(earlierText)\(middle)\(newerText)"
          }
        }
        return newerText
      }
      if !newer.isEmpty {
        return Self.tailClipped(newer.joined(separator: " "), limit: limit)
      }
    }
    return Self.tailClipped(combinedText, limit: limit)
  }
}

public enum LiveTranscriptEvent: Sendable, Equatable {
  case committed(String, audioStart: Double?, audioEnd: Double?, words: [LiveTranscriptBuffer.TimedWord] = [])
  case partial(String, audioStart: Double?, audioEnd: Double?, words: [LiveTranscriptBuffer.TimedWord] = [])
  case replaceAudioRange(from: Double, to: Double)
  case endOfTurn(probability: Double)
  case detectedLanguage(String)
  case error(String)
}

public protocol LiveTranscribing: Sendable {
  func start(
    language: LiveLanguage,
    contextTitle: String?,
    onEvent: @escaping @Sendable (LiveTranscriptEvent) -> Void
  ) throws
  func push(samples: [Float], sampleRate: Double)
  func setPaused(_ paused: Bool)
  func stop()
}

/// Real-time on-device speech recognition engine backed by Telegram's TinyASR + tinylid + Silero VAD.
public final class TinyASREngine: LiveTranscribing, @unchecked Sendable {
  struct WordToken: Decodable {
    let text: String
    let join: Bool?
    let start: Double?
    let end: Double?
  }

  private struct StreamEvent: Decodable {
    let type: String
    let words: [WordToken]?
    let open: [WordToken]?
    let tail: [WordToken]?
    let p: Double?
  }

  private static let queueKey = DispatchSpecificKey<UInt8>()
  private let store: TinyASRModelStore
  private let queue: DispatchQueue
  private var modelsRU: OpaquePointer?
  private var modelsEN: OpaquePointer?
  private var lidModel: OpaquePointer?
  private var session: OpaquePointer?
  private var activeLangCode: String?
  private var configuredLanguage: LiveLanguage = .auto
  private var contextTitle: String?
  private var eventHandler: (@Sendable (LiveTranscriptEvent) -> Void)?
  private var resampler = LinearResampler()
  private var paused = false
  private var running = false
  private var pendingAutoPCM: [Float] = []
  private var turnPCM: [Float] = []
  private var samplesSinceAutoCheck = 0
  private var samplesSinceTurnCheck = 0
  private var totalAudioSamples: Int64 = 0
  private var sessionOriginSamples: Int64 = 0
  private var currentAudioCursorSamples: Int64 = 0
  internal var onDeinitForTesting: (@Sendable (Bool) -> Void)?

  public init(store: TinyASRModelStore = TinyASRModelStore()) {
    self.store = store
    let q = DispatchQueue(label: "com.greatlove.slipglass.tinyasr", qos: .userInitiated)
    q.setSpecific(key: Self.queueKey, value: 1)
    self.queue = q
  }

  internal func enqueueForTesting(_ work: @escaping @Sendable () -> Void) {
    queue.async(execute: work)
  }

  deinit {
    let onQueue = DispatchQueue.getSpecific(key: Self.queueKey) == 1
    if onQueue {
      teardownLocked()
    } else {
      queue.sync {
        teardownLocked()
      }
    }
    onDeinitForTesting?(onQueue)
  }

  static func joinWords(_ words: [WordToken]) -> String {
    var out = ""
    for word in words where !word.text.isEmpty {
      if !out.isEmpty && word.join != true && !out.hasSuffix("\n") {
        out.append(" ")
      }
      out.append(word.text)
    }
    return out.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func optimalThreadCount() -> UInt32 {
    var perfCores: Int32 = 0
    var size = MemoryLayout<Int32>.size
    if sysctlbyname("hw.perflevel0.physicalcpu", &perfCores, &size, nil, 0) == 0, perfCores > 0 {
      return UInt32(min(4, max(1, Int(perfCores))))
    }
    return UInt32(min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2)))
  }

  public func start(
    language: LiveLanguage,
    contextTitle: String? = nil,
    onEvent: @escaping @Sendable (LiveTranscriptEvent) -> Void
  ) throws {
    try queue.sync {
      teardownLocked()
      configuredLanguage = language
      self.contextTitle = contextTitle
      eventHandler = onEvent
      resampler.reset()
      paused = false
      pendingAutoPCM.removeAll()
      turnPCM.removeAll()
      samplesSinceAutoCheck = 0
      samplesSinceTurnCheck = 0
      totalAudioSamples = 0
      sessionOriginSamples = 0
      currentAudioCursorSamples = 0

      let vadURL = store.fileURL(for: "silero_vad.onnx")
      guard store.isFilePresent("silero_vad.onnx") else {
        throw AssistantError("Speech models are not downloaded yet.")
      }
      let threads = Self.optimalThreadCount()

      if language == .russian || language == .ukrainian || language == .auto {
        modelsRU = try loadASRModel(filename: "en-ru-uk.tzf", vadPath: vadURL.path, threads: threads)
      }
      if language == .english || language == .auto {
        modelsEN = try loadASRModel(filename: "en.tzf", vadPath: vadURL.path, threads: threads)
      }
      if language == .auto {
        let lidURL = store.fileURL(for: "tinylid.bin")
        let lidData = try Data(contentsOf: lidURL)
        let lid: OpaquePointer? = lidData.withUnsafeBytes { raw in
          guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
          return tinylid_load(base, raw.count)
        }
        guard let lid else {
          store.invalidateFile("tinylid.bin")
          teardownLocked()
          throw AssistantError("Language detector model was corrupted. Try starting Live Call again.")
        }
        let vadData = try Data(contentsOf: vadURL)
        vadData.withUnsafeBytes { raw in
          if let base = raw.bindMemory(to: UInt8.self).baseAddress {
            _ = tinylid_set_vad(lid, base, raw.count)
          }
        }
        tinylid_set_threads(lid, threads)
        lidModel = lid
      }

      if language == .english {
        try openSessionLocked(lang: "en-US")
        onEvent(.detectedLanguage("en"))
      } else if language == .russian {
        try openSessionLocked(lang: "ru")
        onEvent(.detectedLanguage("ru"))
      } else if language == .ukrainian {
        try openSessionLocked(lang: "uk")
        onEvent(.detectedLanguage("uk"))
      }
      running = true
    }
  }

  public func push(samples: [Float], sampleRate: Double) {
    guard !samples.isEmpty else { return }
    queue.async { [weak self] in
      guard let self, self.running, !self.paused else { return }
      let pcm = self.resampler.process(samples, inputRate: sampleRate)
      guard !pcm.isEmpty else { return }
      self.ingest16kLocked(pcm)
    }
  }

  public func setPaused(_ paused: Bool) {
    queue.async { [weak self] in
      guard let self, self.running else { return }
      self.paused = paused
      if paused {
        self.turnPCM.removeAll(keepingCapacity: true)
        self.samplesSinceTurnCheck = 0
      }
    }
  }

  public func stop() {
    queue.sync {
      if running, let s = session, let raw = tinyasr_session_finish(s) {
        handleEventsJSONLocked(String(cString: raw))
      }
      teardownLocked()
    }
  }

  private static func decodeCString(_ buffer: [CChar]) -> String {
    let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    return String(decoding: bytes, as: UTF8.self)
  }

  private func loadASRModel(filename: String, vadPath: String, threads: UInt32) throws -> OpaquePointer {
    let url = store.fileURL(for: filename)
    var errBuf = [CChar](repeating: 0, count: 512)
    guard let model = tinyasr_load_file(url.path, vadPath, &errBuf, errBuf.count) else {
      store.invalidateFile(filename)
      let reason = Self.decodeCString(errBuf)
      teardownLocked()
      throw AssistantError("Could not load speech model (\(filename)): \(reason)")
    }
    tinyasr_set_threads(model, threads)
    return model
  }

  private func openSessionLocked(
    lang: String, flushOld: Bool = true, originSamples: Int64? = nil
  ) throws {
    if let old = session {
      if flushOld, let raw = tinyasr_session_finish(old) {
        handleEventsJSONLocked(String(cString: raw))
      }
      tinyasr_session_free(old)
      session = nil
    }
    let lower = lang.lowercased()
    let isEnglish = lower.hasPrefix("en")
    let isUkrainian = lower.hasPrefix("uk")
    guard let model = isEnglish ? (modelsEN ?? modelsRU) : (modelsRU ?? modelsEN) else {
      throw AssistantError("Speech model for \(lang) is unavailable.")
    }
    let sessionLang: String
    if isEnglish {
      sessionLang = modelsEN != nil ? "en-US" : "en"
    } else if isUkrainian {
      sessionLang = "uk"
    } else {
      sessionLang = "ru"
    }
    var errBuf = [CChar](repeating: 0, count: 512)
    guard let created = tinyasr_session_new(model, sessionLang, nil, 4, 0, &errBuf, errBuf.count)
    else {
      throw AssistantError("Could not start live transcription: \(Self.decodeCString(errBuf))")
    }
    if let contextTitle, !contextTitle.isEmpty {
      tinyasr_session_set_context(created, contextTitle, nil, nil, 1.2)
    }
    session = created
    sessionOriginSamples = originSamples ?? totalAudioSamples
    activeLangCode = isEnglish ? "en" : (isUkrainian ? "uk" : "ru")
  }

  private func detectLanguageLocked(_ pcm: [Float]) -> (code: String, prob: Float)? {
    guard let lid = lidModel, !pcm.isEmpty else { return nil }
    var langBuf = [CChar](repeating: 0, count: 32)
    var prob: Float = 0
    let ok = pcm.withUnsafeBufferPointer { ptr -> Int32 in
      guard let base = ptr.baseAddress else { return -1 }
      return tinylid_detect(lid, base, ptr.count, "en,ru,uk", &langBuf, langBuf.count, &prob)
    }
    guard ok == 1 else { return nil }
    let detected = Self.decodeCString(langBuf).lowercased()
    guard !detected.isEmpty else { return nil }
    return (detected, prob)
  }

  private func ingest16kLocked(_ pcm: [Float]) {
    totalAudioSamples += Int64(pcm.count)

    // In Auto mode before first language lock: buffer opening speech (~1.5-2.5s), detect language,
    // open matching TinyASR session, and replay every buffered sample so no opening words are lost.
    if session == nil && configuredLanguage == .auto {
      pendingAutoPCM.append(contentsOf: pcm)
      samplesSinceAutoCheck += pcm.count
      // Cap pre-detection buffer at 4 seconds so silence never grows unbounded.
      let maxBuffer = 16_000 * 4
      if pendingAutoPCM.count > maxBuffer {
        pendingAutoPCM.removeFirst(pendingAutoPCM.count - maxBuffer)
      }
      guard pendingAutoPCM.count >= 16_000, samplesSinceAutoCheck >= 8_000 else { return }
      samplesSinceAutoCheck = 0
      if let (code, prob) = detectLanguageLocked(pendingAutoPCM),
        prob >= 0.62 || pendingAutoPCM.count >= 16_000 * 3
      {
        do {
          let replay = pendingAutoPCM
          let replayOrigin = totalAudioSamples - Int64(replay.count)
          try openSessionLocked(lang: code, originSamples: replayOrigin)
          eventHandler?(.detectedLanguage(code))
          pendingAutoPCM.removeAll()
          currentAudioCursorSamples = totalAudioSamples
          pushToActiveSessionLocked(replay)
        } catch {
          eventHandler?(.error(error.localizedDescription))
        }
      }
      return
    }

    currentAudioCursorSamples = totalAudioSamples
    pushToActiveSessionLocked(pcm)

    // In Auto mode after lock: keep a short 3s buffer of the current turn so if a speaker
    // cleanly switches between English, Russian, and Ukrainian across turns, we adapt automatically.
    if configuredLanguage == .auto, lidModel != nil {
      turnPCM.append(contentsOf: pcm)
      let maxTurn = 16_000 * 3
      if turnPCM.count > maxTurn {
        turnPCM.removeFirst(turnPCM.count - maxTurn)
      }
      samplesSinceTurnCheck += pcm.count
      if turnPCM.count >= 16_000 * 2, samplesSinceTurnCheck >= 16_000 {
        samplesSinceTurnCheck = 0
        if let (code, prob) = detectLanguageLocked(turnPCM),
          let active = activeLangCode, code != active, prob >= 0.82
        {
          do {
            // Discard unfinalized wrong-language tail and replace the exact source-audio range
            // so the same utterance never duplicates across languages or deletes earlier turns.
            let replay = turnPCM
            let replayOrigin = totalAudioSamples - Int64(replay.count)
            let replayStart = Double(replayOrigin) / LinearResampler.targetRate
            let replayEnd = Double(totalAudioSamples) / LinearResampler.targetRate
            try openSessionLocked(lang: code, flushOld: false, originSamples: replayOrigin)
            eventHandler?(.detectedLanguage(code))
            eventHandler?(.replaceAudioRange(from: replayStart, to: replayEnd))
            turnPCM.removeAll(keepingCapacity: true)
            currentAudioCursorSamples = totalAudioSamples
            pushToActiveSessionLocked(replay)
          } catch {
            eventHandler?(.error(error.localizedDescription))
          }
        }
      }
    }
  }

  private func pushToActiveSessionLocked(_ pcm: [Float]) {
    guard let s = session, !pcm.isEmpty else { return }
    let json: String? = pcm.withUnsafeBufferPointer { ptr in
      guard let base = ptr.baseAddress else { return nil }
      guard let raw = tinyasr_session_push(s, base, ptr.count) else { return nil }
      return String(cString: raw)
    }
    if let json, json.count > 2 {
      handleEventsJSONLocked(json)
    }
  }

  private func audioSpan(for words: [WordToken]) -> (start: Double, end: Double) {
    let origin = Double(sessionOriginSamples) / LinearResampler.targetRate
    let cursor = Double(currentAudioCursorSamples) / LinearResampler.targetRate
    let starts = words.compactMap(\.start)
    let ends = words.compactMap(\.end)
    let start = starts.min().map { origin + $0 } ?? cursor
    let end = ends.max().map { origin + $0 } ?? max(start, cursor)
    return (start, max(start, end))
  }

  private func timedWords(for words: [WordToken]) -> [LiveTranscriptBuffer.TimedWord] {
    let origin = Double(sessionOriginSamples) / LinearResampler.targetRate
    let cursor = Double(currentAudioCursorSamples) / LinearResampler.targetRate
    return words.compactMap { word -> LiveTranscriptBuffer.TimedWord? in
      guard !word.text.isEmpty else { return nil }
      let start = word.start.map { origin + $0 } ?? cursor
      let end = word.end.map { origin + $0 } ?? max(start, cursor)
      return LiveTranscriptBuffer.TimedWord(
        text: word.text, join: word.join == true, start: start, end: max(start, end))
    }
  }

  private func handleEventsJSONLocked(_ json: String) {
    guard let data = json.data(using: .utf8),
      let events = try? JSONDecoder().decode([StreamEvent].self, from: data)
    else { return }
    for event in events {
      switch event.type {
      case "commit":
        let words = event.words ?? []
        let text = Self.joinWords(words)
        if !text.isEmpty {
          let timed = timedWords(for: words)
          let span = audioSpan(for: words)
          eventHandler?(.committed(text, audioStart: span.start, audioEnd: span.end, words: timed))
        }
      case "partial":
        let words = (event.open ?? []) + (event.tail ?? [])
        let text = Self.joinWords(words)
        if text.isEmpty {
          eventHandler?(.partial("", audioStart: nil, audioEnd: nil, words: []))
        } else {
          let timed = timedWords(for: words)
          let span = audioSpan(for: words)
          eventHandler?(.partial(text, audioStart: span.start, audioEnd: span.end, words: timed))
        }
      case "eou":
        let prob = event.p ?? 0
        if prob > 0.5 {
          turnPCM.removeAll(keepingCapacity: true)
          samplesSinceTurnCheck = 0
        }
        eventHandler?(.endOfTurn(probability: prob))
      default:
        break
      }
    }
  }

  private func teardownLocked() {
    running = false
    paused = false
    if let s = session {
      tinyasr_session_free(s)
      session = nil
    }
    if let m = modelsRU {
      tinyasr_free(m)
      modelsRU = nil
    }
    if let m = modelsEN {
      tinyasr_free(m)
      modelsEN = nil
    }
    if let lid = lidModel {
      tinylid_free(lid)
      lidModel = nil
    }
    activeLangCode = nil
    eventHandler = nil
    pendingAutoPCM.removeAll()
    turnPCM.removeAll()
  }
}
