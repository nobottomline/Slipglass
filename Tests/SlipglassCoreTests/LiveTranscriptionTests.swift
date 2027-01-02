import Foundation
import Testing
@testable import SlipglassCore

@Test func manifestResolutionPrefersHigherVersionAndMoreVariants() {
  let entries = [
    TinyASRManifestEntry(languages: ["en", "ru", "uk"], model: "https://example.com/en-ru-uk.tzf.gz", version: 10),
    TinyASRManifestEntry(languages: ["en-US", "en-CA", "en-GB", "en-AU"], model: "https://example.com/en.tzf.gz", version: 11),
    TinyASRManifestEntry(languages: ["en-US"], model: "https://example.com/en-future.tzf.gz", version: 99),
    TinyASRManifestEntry(languages: ["silero-vad"], model: "https://example.com/silero_vad.onnx.gz", version: 10),
    TinyASRManifestEntry(languages: ["tinylid"], model: "https://example.com/tinylid.bin.gz", version: 10),
  ]

  let v11 = TinyASRModelManifest.resolve(entries: entries, libVersion: 11)
  #expect(v11["en-us"]?.model == "https://example.com/en.tzf.gz")
  #expect(v11["ru"]?.model == "https://example.com/en-ru-uk.tzf.gz")
  #expect(v11["uk"]?.model == "https://example.com/en-ru-uk.tzf.gz")
  #expect(v11["en"] == nil) // bare v10 "en" ignored in favor of v11 en-US..AU

  let v10 = TinyASRModelManifest.resolve(entries: entries, libVersion: 10)
  #expect(v10["en"]?.model == "https://example.com/en-ru-uk.tzf.gz")

  let autoFiles = TinyASRModelManifest.requiredFiles(for: .auto, entries: entries, libVersion: 11).map(\.id)
  #expect(autoFiles == ["silero_vad.onnx", "tinylid.bin", "en-ru-uk.tzf", "en.tzf"])

  let ukFiles = TinyASRModelManifest.requiredFiles(for: .ukrainian, entries: entries, libVersion: 11).map(\.id)
  #expect(ukFiles == ["silero_vad.onnx", "en-ru-uk.tzf"])

  let enFiles = TinyASRModelManifest.requiredFiles(for: .english, entries: entries, libVersion: 11).map(\.id)
  #expect(enFiles == ["silero_vad.onnx", "en.tzf"])
}

@Test func linearResamplerHandlesPassthroughAnd24kTo16kStreaming() {
  var resampler = LinearResampler()
  let direct: [Float] = [0.1, -0.2, 0.3, -0.4]
  #expect(resampler.process(direct, inputRate: 16_000) == direct)

  resampler.reset()
  // 24 kHz sine wave (440 Hz) split across 4 chunks -> 16 kHz output
  let totalFrames = 2400
  let full = (0..<totalFrames).map { i in Float(sin(2.0 * .pi * 440.0 * Double(i) / 24_000.0)) }
  var streamed = [Float]()
  for start in stride(from: 0, to: totalFrames, by: 600) {
    let chunk = Array(full[start..<min(totalFrames, start + 600)])
    streamed.append(contentsOf: resampler.process(chunk, inputRate: 24_000))
  }
  #expect(abs(streamed.count - 1600) <= 3)
  #expect(streamed.allSatisfy { $0.isFinite && abs($0) <= 1.001 })
}

@Test func transcriptBufferRetainsRollingWindowAndMarksAnswered() {
  var buffer = LiveTranscriptBuffer(retentionSeconds: 60, maxCharacters: 200)
  #expect(!buffer.hasSpeech)
  #expect(buffer.buildPromptText() == nil)

  buffer.appendCommitted("First background point.", at: 10)
  buffer.appendCommitted("Second question about threads?", at: 20)
  #expect(buffer.hasSpeech)
  #expect(buffer.hasNewSpeechSinceAnswer)
  #expect(buffer.buildPromptText() == "First background point. Second question about threads?")

  buffer.markAnswered(at: 20)
  #expect(!buffer.hasNewSpeechSinceAnswer)

  buffer.updatePartial("What about deadlocks", at: 25)
  #expect(buffer.hasNewSpeechSinceAnswer)
  let promptWithContext = buffer.buildPromptText() ?? ""
  #expect(promptWithContext.contains("[Earlier in call]"))
  #expect(promptWithContext.contains("[Latest spoken]"))
  #expect(promptWithContext.contains("What about deadlocks"))

  // Prune drops segments older than retentionSeconds (100 - 60 = 40)
  buffer.appendCommitted("Fresh topic at 100s.", at: 100)
  #expect(buffer.segments.count == 1)
  #expect(buffer.segments[0].text == "Fresh topic at 100s.")
}

@Test func transcriptBufferExpiresPartialAndEnforcesCharacterLimitAcrossWholePrompt() {
  var buffer = LiveTranscriptBuffer(retentionSeconds: 90, maxCharacters: 4000)
  buffer.updatePartial("Stale unfinished phrase", at: 0)
  buffer.prune(now: 92)
  #expect(!buffer.hasSpeech)
  #expect(buffer.buildPromptText() == nil)

  // Committed segments + partial + [Earlier in call]/[Latest spoken] markers must never exceed maxCharacters.
  var capped = LiveTranscriptBuffer(retentionSeconds: 90, maxCharacters: 4000)
  for i in 0..<45 {
    capped.appendCommitted(String(repeating: "a", count: 100) + "-\(i)", at: Double(i))
  }
  capped.markAnswered(at: 44)
  capped.updatePartial(String(repeating: "b", count: 500), at: 45)
  let prompt = capped.buildPromptText() ?? ""
  #expect(!prompt.isEmpty)
  #expect(prompt.count <= 4000)

  // Drop recent segments by exact source-audio range on mid-call language switch without
  // deleting earlier turns, duplicating already-answered speech, or losing lastAnsweredAudioAt.
  var switched = LiveTranscriptBuffer(retentionSeconds: 90, maxCharacters: 4000)
  switched.appendCommitted("Earlier Russian sentence.", at: 9.5, audioStart: 1.0, audioEnd: 4.5)
  switched.appendCommitted("Garbled misdecoded words", at: 10.6, audioStart: 9.2, audioEnd: 10.6)
  switched.markAnswered(at: 10.8, audioAt: 10.8)
  switched.updatePartial("Garbled tail", at: 10.9, audioStart: 10.6, audioEnd: 10.9)
  switched.replaceAudioRange(from: 9.0, to: 11.0)
  #expect(switched.segments.map(\.text) == ["Earlier Russian sentence."])
  #expect(switched.partial.isEmpty)
  #expect(switched.lastAnsweredAudioAt == 10.8)
  // Replayed clean UK text at its original audio timestamps [9.2, 10.6] stays <= lastAnsweredAudioAt
  // so it replaces the answered segment without duplicating into [Latest spoken].
  switched.appendCommitted("Clean Ukrainian sentence.", at: 11.1, audioStart: 9.2, audioEnd: 10.6)
  #expect(!switched.hasNewSpeechSinceAnswer)
  switched.appendCommitted("New question after switch?", at: 12.5, audioStart: 11.2, audioEnd: 12.4)
  let switchedPrompt = switched.buildPromptText() ?? ""
  #expect(switchedPrompt.contains("[Earlier in call]"))
  #expect(switchedPrompt.contains("Clean Ukrainian sentence."))
  #expect(!switchedPrompt.contains("Garbled misdecoded words"))
  #expect(switchedPrompt.contains("[Latest spoken]\nNew question after switch?"))

  // Word-level timing splits a segment cleanly on partial replaceAudioRange AND on answer boundary.
  var wordSplit = LiveTranscriptBuffer(retentionSeconds: 90, maxCharacters: 4000)
  let mixedWords = [
    LiveTranscriptBuffer.TimedWord(text: "Keep", start: 7.0, end: 7.8),
    LiveTranscriptBuffer.TimedWord(text: "prefix.", start: 7.9, end: 8.6),
    LiveTranscriptBuffer.TimedWord(text: "Garbled", start: 9.2, end: 9.8),
    LiveTranscriptBuffer.TimedWord(text: "tail", start: 9.9, end: 10.5),
  ]
  wordSplit.appendCommitted("Keep prefix. Garbled tail", at: 10.6, words: mixedWords)
  wordSplit.replaceAudioRange(from: 9.0, to: 11.0)
  #expect(wordSplit.segments.map(\.text) == ["Keep prefix."])

  var answerSplit = LiveTranscriptBuffer(retentionSeconds: 90, maxCharacters: 4000)
  let straddlingWords = [
    LiveTranscriptBuffer.TimedWord(text: "Already", start: 1.0, end: 1.5),
    LiveTranscriptBuffer.TimedWord(text: "answered.", start: 1.6, end: 2.2),
    LiveTranscriptBuffer.TimedWord(text: "Fresh", start: 2.8, end: 3.2),
    LiveTranscriptBuffer.TimedWord(text: "question?", start: 3.3, end: 3.9),
  ]
  answerSplit.markAnswered(at: 2.5, audioAt: 2.5)
  answerSplit.appendCommitted("Already answered. Fresh question?", at: 4.0, words: straddlingWords)
  let splitPrompt = answerSplit.buildPromptText() ?? ""
  #expect(splitPrompt == "[Earlier in call]\nAlready answered.\n\n[Latest spoken]\nFresh question?")
}

@Test func tinyASREngineDeinitOnOwnQueueDoesNotDeadlock() {
  final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set(_ newValue: Bool) {
      lock.lock()
      value = newValue
      lock.unlock()
    }
    func get() -> Bool {
      lock.lock()
      defer { lock.unlock() }
      return value
    }
  }
  let gate = DispatchSemaphore(value: 0)
  let done = DispatchSemaphore(value: 0)
  let ranOnQueue = FlagBox()

  var engine: TinyASREngine? = TinyASREngine()
  engine?.onDeinitForTesting = { onQueue in
    ranOnQueue.set(onQueue)
    done.signal()
  }
  // Hold the last strong reference inside a block executing on the engine's own queue.
  engine?.enqueueForTesting { [strongEngine = engine] in
    gate.wait()
    _ = strongEngine
  }
  engine = nil
  gate.signal()

  let result = done.wait(timeout: .now() + 5)
  #expect(result == .success)
  #expect(ranOnQueue.get())
}

@Test func modelStoreUnpacksGzipAndTracksInstalledBytes() throws {
  let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("slipglass-live-test-\(UUID().uuidString)", isDirectory: true)
  defer { try? FileManager.default.removeItem(at: root) }
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

  let raw = Data(repeating: 0x42, count: 4096)
  let plain = root.appendingPathComponent("sample.bin")
  try raw.write(to: plain)
  let gzProc = Process()
  gzProc.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
  gzProc.arguments = ["-k", "-f", plain.path]
  try gzProc.run()
  gzProc.waitUntilExit()
  #expect(gzProc.terminationStatus == 0)

  let store = TinyASRModelStore(directory: root.appendingPathComponent("store", isDirectory: true))
  try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
  let dst = store.fileURL(for: "sample.bin")
  try TinyASRModelStore.gunzipFile(from: root.appendingPathComponent("sample.bin.gz"), to: dst)
  #expect(try Data(contentsOf: dst) == raw)
  #expect(store.isFilePresent("sample.bin"))
  #expect(store.installedBytes() == 4096)

  store.invalidateFile("sample.bin")
  #expect(!store.isFilePresent("sample.bin"))
  try store.removeAllModels()
  #expect(store.installedBytes() == 0)
}

@Test func tinyASRLibraryVersionIsLinkedAndSupported() {
  #expect(TinyASRModelStore.libraryVersion >= 11)
}
