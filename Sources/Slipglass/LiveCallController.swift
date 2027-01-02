import Foundation
import SlipglassCore

@MainActor protocol LiveCallAudioSource: AnyObject {
  func start(
    bundleID: String,
    onSamples: @escaping @Sendable ([Float], Double) -> Void,
    onLevel: (@MainActor @Sendable (Double) -> Void)?,
    interrupted: @escaping @MainActor @Sendable () -> Void
  ) async throws
  func stop()
}

extension LiveCallAudio: LiveCallAudioSource {}

@MainActor final class LiveCallController {
  enum State: Equatable {
    case idle
    case downloading(progress: Double, detail: String)
    case starting
    case listening(seconds: Int, hasSpeech: Bool, hasNewSpeech: Bool, audioLevel: Double, detectedLang: String?)
    case paused(seconds: Int, hasSpeech: Bool, hasNewSpeech: Bool, detectedLang: String?)
    case error(String)

    var isActive: Bool {
      switch self {
      case .idle, .error: false
      case .downloading, .starting, .listening, .paused: true
      }
    }

    var isRunningAudio: Bool {
      switch self {
      case .listening, .paused: true
      default: false
      }
    }

    var isPaused: Bool {
      if case .paused = self { return true }
      return false
    }

    var hasSpeech: Bool {
      switch self {
      case .listening(_, let hasSpeech, _, _, _), .paused(_, let hasSpeech, _, _): hasSpeech
      default: false
      }
    }

    var timerText: String {
      switch self {
      case .listening(let seconds, _, _, _, _), .paused(let seconds, _, _, _):
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%02d:%02d", m, s)
      default:
        return "00:00"
      }
    }
  }

  let modelStore: TinyASRModelStore
  var makeTranscriber: () -> any LiveTranscribing
  var makeAudio: () -> any LiveCallAudioSource
  var ensureModelsOverride: ((LiveLanguage, @escaping @Sendable (Double, String) -> Void) async throws -> Void)?

  var onChange: (() -> Void)?
  var onDirectCaptureVerified: (() -> Void)?
  var onDirectCaptureDeclined: (() -> Void)?
  var onReadyForWarmup: (() -> Void)?

  private(set) var state: State = .idle {
    didSet {
      if state != oldValue { onChange?() }
    }
  }
  private(set) var transcript = LiveTranscriptBuffer()
  private(set) var hintMessage: String?
  private(set) var sessionToken = UUID()

  private var token = UUID()
  private var startupTask: Task<Void, Never>?
  private var timerTask: Task<Void, Never>?
  private var hintTask: Task<Void, Never>?
  private var audioSource: (any LiveCallAudioSource)?
  private var transcriber: (any LiveTranscribing)?
  private var activeBundleID = CallAudio.systemSource
  private var activeLanguage: LiveLanguage = .auto
  private var activeContextTitle: String?
  private var elapsedSeconds = 0
  private var paused = false
  private var detectedLanguage: String?
  private var currentAudioLevel = 0.0
  private var monotonicStart = ProcessInfo.processInfo.systemUptime
  private var audioTimelineOffset = 0.0
  private var highWaterAudioTime = 0.0

  init(
    modelStore: TinyASRModelStore = TinyASRModelStore(),
    makeTranscriber: (() -> any LiveTranscribing)? = nil,
    makeAudio: @escaping () -> any LiveCallAudioSource = { LiveCallAudio() }
  ) {
    self.modelStore = modelStore
    self.makeTranscriber = makeTranscriber ?? { TinyASREngine(store: modelStore) }
    self.makeAudio = makeAudio
  }

  var isActive: Bool { state.isActive }
  var isRunningAudio: Bool { state.isRunningAudio }

  func start(bundleID: String, language: LiveLanguage, contextTitle: String? = nil) {
    sessionToken = UUID()
    startSession(
      bundleID: bundleID, language: language, contextTitle: contextTitle,
      preserveSession: false, preservePaused: false)
  }

  private func startSession(
    bundleID: String, language: LiveLanguage, contextTitle: String?,
    preserveSession: Bool, preservePaused: Bool
  ) {
    let savedTranscript = preserveSession ? transcript : LiveTranscriptBuffer()
    let savedSeconds = preserveSession ? elapsedSeconds : 0
    let savedPaused = (preserveSession || preservePaused) ? paused : false
    let savedStart = preserveSession ? monotonicStart : ProcessInfo.processInfo.systemUptime
    let savedHighWater =
      preserveSession
      ? max(highWaterAudioTime, transcript.latestAudioTime ?? 0, transcript.lastAnsweredAudioAt ?? 0)
      : 0.0
    let savedAudioOffset = preserveSession ? (savedHighWater + 0.001) : 0.0
    let preservedSessionToken = sessionToken

    stop(resetSessionToken: false)
    sessionToken = preservedSessionToken
    let id = UUID()
    token = id
    activeBundleID = bundleID
    activeLanguage = language
    activeContextTitle = contextTitle
    elapsedSeconds = savedSeconds
    paused = savedPaused
    detectedLanguage = nil
    currentAudioLevel = 0
    monotonicStart = savedStart
    audioTimelineOffset = savedAudioOffset
    highWaterAudioTime = savedHighWater
    transcript = savedTranscript
    clearHint()

    let needsDownload = ensureModelsOverride != nil ? true : !modelStore.isReady(for: language)
    if needsDownload {
      state = .downloading(progress: 0, detail: "Preparing speech models…")
    } else {
      state = .starting
    }

    startupTask = Task { [weak self] in
      guard let self else { return }
      do {
        if let override = self.ensureModelsOverride {
          try await override(language) { [weak self] progress, detail in
            Task { @MainActor [weak self] in
              guard let self, self.token == id else { return }
              if progress < 1.0 {
                self.state = .downloading(progress: progress, detail: detail)
              }
            }
          }
        } else if !self.modelStore.isReady(for: language) {
          try await self.modelStore.ensureModels(for: language) { [weak self] progress, detail in
            Task { @MainActor [weak self] in
              guard let self, self.token == id else { return }
              if progress < 1.0 {
                self.state = .downloading(progress: progress, detail: detail)
              }
            }
          }
        }
        try Task.checkCancellation()
        guard self.token == id else { return }

        self.state = .starting
        let engine = self.makeTranscriber()
        try engine.start(language: language, contextTitle: contextTitle) { [weak self] event in
          Task { @MainActor [weak self] in
            guard let self, self.token == id else { return }
            self.handleTranscriptEvent(event)
          }
        }
        guard self.token == id else {
          engine.stop()
          return
        }
        if self.paused {
          engine.setPaused(true)
        }
        self.transcriber = engine

        let audio = self.makeAudio()
        self.audioSource = audio
        do {
          try await audio.start(
            bundleID: bundleID,
            onSamples: { samples, rate in
              engine.push(samples: samples, sampleRate: rate)
            },
            onLevel: { [weak self] level in
              guard let self, self.token == id, !self.paused, self.state.isRunningAudio else { return }
              self.currentAudioLevel = level
              self.publishRunningState()
            },
            interrupted: { [weak self] in
              guard let self, self.token == id else { return }
              self.stopAudioAndEngine()
              self.state = .error("Audio stream interrupted. Check call source and try again.")
            }
          )
        } catch {
          if ScreenInput.isDirectCaptureDeclined(error) {
            self.onDirectCaptureDeclined?()
          }
          throw error
        }

        try Task.checkCancellation()
        guard self.token == id else {
          audio.stop()
          engine.stop()
          return
        }
        self.onDirectCaptureVerified?()
        self.publishRunningState()
        self.startTimer(for: id)
        self.onReadyForWarmup?()
      } catch is CancellationError {
        // Cancelled cleanly via stop().
      } catch {
        guard self.token == id else { return }
        self.stopAudioAndEngine()
        self.state = .error(error.localizedDescription)
      }
    }
  }

  func togglePause() {
    guard state.isRunningAudio else { return }
    paused.toggle()
    transcriber?.setPaused(paused)
    if paused { currentAudioLevel = 0 }
    publishRunningState()
  }

  func pauseIfListening() {
    guard isActive else { return }
    paused = true
    transcriber?.setPaused(true)
    currentAudioLevel = 0
    if state.isRunningAudio {
      publishRunningState()
    }
  }

  func switchLanguage(_ language: LiveLanguage) {
    guard activeLanguage != language else { return }
    activeLanguage = language
    guard isActive else { return }
    startSession(
      bundleID: activeBundleID, language: language, contextTitle: activeContextTitle,
      preserveSession: isRunningAudio, preservePaused: true)
  }

  func switchSource(bundleID: String, language: LiveLanguage, contextTitle: String? = nil) {
    guard isActive else { return }
    startSession(
      bundleID: bundleID, language: language, contextTitle: contextTitle,
      preserveSession: false, preservePaused: true)
  }

  func consumePromptForAnswer() -> String? {
    guard state.isRunningAudio else { return nil }
    let now = ProcessInfo.processInfo.systemUptime - monotonicStart
    transcript.prune(now: now)
    guard let prompt = transcript.buildPromptText() else {
      flashHint("Listening… no speech yet")
      return nil
    }
    transcript.markAnswered(at: now)
    publishRunningState()
    return prompt
  }

  func flashHint(_ message: String) {
    hintTask?.cancel()
    hintMessage = message
    onChange?()
    hintTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      guard let self, !Task.isCancelled else { return }
      self.hintMessage = nil
      self.onChange?()
    }
  }

  func clearHint() {
    hintTask?.cancel()
    hintTask = nil
    if hintMessage != nil {
      hintMessage = nil
    }
  }

  func stop() {
    stop(resetSessionToken: true)
  }

  private func stop(resetSessionToken: Bool) {
    if resetSessionToken { sessionToken = UUID() }
    token = UUID()
    startupTask?.cancel()
    startupTask = nil
    timerTask?.cancel()
    timerTask = nil
    clearHint()
    stopAudioAndEngine()
    transcript.clear()
    elapsedSeconds = 0
    paused = false
    detectedLanguage = nil
    currentAudioLevel = 0
    audioTimelineOffset = 0
    highWaterAudioTime = 0
    state = .idle
  }

  private func stopAudioAndEngine() {
    timerTask?.cancel()
    timerTask = nil
    audioSource?.stop()
    audioSource = nil
    transcriber?.stop()
    transcriber = nil
  }

  private func startTimer(for id: UUID) {
    timerTask?.cancel()
    timerTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard let self, !Task.isCancelled, self.token == id else { return }
        if !self.paused {
          self.elapsedSeconds += 1
        }
        let now = ProcessInfo.processInfo.systemUptime - self.monotonicStart
        let hadSpeech = self.transcript.hasSpeech
        let hadNew = self.transcript.hasNewSpeechSinceAnswer
        self.transcript.prune(now: now)
        if !self.paused || self.transcript.hasSpeech != hadSpeech
          || self.transcript.hasNewSpeechSinceAnswer != hadNew
        {
          self.publishRunningState()
        }
      }
    }
  }

  private func handleTranscriptEvent(_ event: LiveTranscriptEvent) {
    let now = ProcessInfo.processInfo.systemUptime - monotonicStart
    switch event {
    case .committed(let text, let audioStart, let audioEnd, let words):
      let shiftedStart = audioStart.map { audioTimelineOffset + $0 }
      let shiftedEnd = audioEnd.map { audioTimelineOffset + $0 }
      let shiftedWords = words.map {
        LiveTranscriptBuffer.TimedWord(
          text: $0.text, join: $0.join, start: audioTimelineOffset + $0.start,
          end: audioTimelineOffset + $0.end)
      }
      if let end = shiftedWords.map(\.end).max() ?? shiftedEnd ?? shiftedStart {
        highWaterAudioTime = max(highWaterAudioTime, end)
      }
      transcript.appendCommitted(
        text, at: now, audioStart: shiftedStart, audioEnd: shiftedEnd, words: shiftedWords)
      if hintMessage != nil { clearHint() }
      publishRunningState()
    case .partial(let text, let audioStart, let audioEnd, let words):
      let shiftedStart = audioStart.map { audioTimelineOffset + $0 }
      let shiftedEnd = audioEnd.map { audioTimelineOffset + $0 }
      let shiftedWords = words.map {
        LiveTranscriptBuffer.TimedWord(
          text: $0.text, join: $0.join, start: audioTimelineOffset + $0.start,
          end: audioTimelineOffset + $0.end)
      }
      if let end = shiftedWords.map(\.end).max() ?? shiftedEnd ?? shiftedStart {
        highWaterAudioTime = max(highWaterAudioTime, end)
      }
      transcript.updatePartial(
        text, at: now, audioStart: shiftedStart, audioEnd: shiftedEnd, words: shiftedWords)
      if !text.isEmpty && hintMessage != nil { clearHint() }
      publishRunningState()
    case .replaceAudioRange(let from, let to):
      highWaterAudioTime = max(highWaterAudioTime, audioTimelineOffset + to)
      transcript.replaceAudioRange(from: audioTimelineOffset + from, to: audioTimelineOffset + to)
      publishRunningState()
    case .endOfTurn:
      break
    case .detectedLanguage(let code):
      detectedLanguage = code.uppercased()
      publishRunningState()
    case .error(let message):
      flashHint(message)
    }
  }

  private func publishRunningState() {
    guard audioSource != nil else { return }
    if paused {
      state = .paused(
        seconds: elapsedSeconds,
        hasSpeech: transcript.hasSpeech,
        hasNewSpeech: transcript.hasNewSpeechSinceAnswer,
        detectedLang: detectedLanguage)
    } else {
      state = .listening(
        seconds: elapsedSeconds,
        hasSpeech: transcript.hasSpeech,
        hasNewSpeech: transcript.hasNewSpeechSinceAnswer,
        audioLevel: currentAudioLevel,
        detectedLang: detectedLanguage)
    }
  }

  #if SETUP_CHECK
    func injectTranscriptForTesting(_ text: String) {
      let now = ProcessInfo.processInfo.systemUptime - monotonicStart
      transcript.appendCommitted(text, at: now)
      publishRunningState()
    }

    func setTranscriptForTesting(_ buffer: LiveTranscriptBuffer) {
      transcript = buffer
      publishRunningState()
    }
  #endif
}
