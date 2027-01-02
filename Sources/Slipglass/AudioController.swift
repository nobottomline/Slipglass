import AppKit
import SlipglassCore

@MainActor protocol AudioRecording: AnyObject {
  func stop() async throws -> Data
  func cancel()
}

@MainActor protocol CallRecording: AudioRecording {
  func start(bundleID: String) async throws
}

@MainActor protocol MicrophoneRecording: AudioRecording {
  func start() async throws
  func setLevelHandler(_ handler: (@MainActor @Sendable (Double) -> Void)?)
}

extension MicrophoneRecording {
  func setLevelHandler(_ handler: (@MainActor @Sendable (Double) -> Void)?) {}
}

extension CallAudio: CallRecording {}
extension MicrophoneAudio: MicrophoneRecording {}

/// Reusable microphone dictation session shared by Quick and Research.
/// Owns its recorder, 60-second deadline timer, Escape reservation, and transcription lifecycle.
@MainActor final class DictationSession {
  enum Phase: Equatable {
    case idle
    case connecting
    case recording(seconds: Int)
    case transcribing

    var active: Bool { self != .idle }
    var ready: Bool {
      if case .recording = self { return true }
      return false
    }
    var label: String {
      switch self {
      case .idle: ""
      case .connecting: "Connecting…"
      case .recording(let seconds): String(format: "0:%02d", seconds)
      case .transcribing: "Transcribing…"
      }
    }
    var wirePhase: String {
      switch self {
      case .idle: "idle"
      case .connecting: "connecting"
      case .recording: "recording"
      case .transcribing: "transcribing"
      }
    }
  }

  private(set) var phase: Phase = .idle
  private var recorder: (any MicrophoneRecording)?
  private var task: Task<Void, Never>?
  private var window: RecordingWindow?
  private var token = UUID()
  private let shortcuts: GlobalShortcuts

  init(shortcuts: GlobalShortcuts) {
    self.shortcuts = shortcuts
  }

  var isActive: Bool { phase.active }

  func start(
    makeMicrophone: (@escaping @MainActor @Sendable () -> Void) -> any MicrophoneRecording,
    onLevel: (@MainActor @Sendable (Double) -> Void)? = nil,
    onChange: @escaping @MainActor () -> Void,
    onFail: @escaping @MainActor (Error) -> Void
  ) {
    guard !isActive else { return }
    guard shortcuts.reserveEscape(forCall: false) else {
      onFail(AssistantError("Finish the other recording or free the Escape shortcut first."))
      return
    }
    let id = UUID()
    token = id
    phase = .connecting
    onChange()

    let mic = makeMicrophone { [weak self] in
      guard let self, self.token == id else { return }
      self.cancel()
      onFail(AssistantError("Microphone disconnected."))
    }
    if let onLevel {
      mic.setLevelHandler { [weak self] level in
        guard let self, self.token == id, self.phase.ready else { return }
        onLevel(level)
      }
    }
    recorder = mic
    task = Task { [weak self] in
      do {
        try await mic.start()
        guard let self, self.token == id else {
          mic.cancel()
          return
        }
        let clock = RecordingWindow()
        self.window = clock
        while clock.canSend() {
          self.phase = .recording(seconds: clock.elapsed())
          onChange()
          try await Task.sleep(for: .milliseconds(250))
        }
        throw AssistantError("Recording discarded after one minute.")
      } catch {
        guard let self, self.token == id, !Task.isCancelled else { return }
        self.cancel()
        onFail(error)
      }
    }
  }

  func finish(
    transcribe: @escaping @MainActor (Question) async throws -> String,
    onChange: @escaping @MainActor () -> Void,
    onComplete: @escaping @MainActor (String) -> Void,
    onFail: @escaping @MainActor (Error) -> Void
  ) {
    guard let mic = recorder, let clock = window, phase.ready else { return }
    let id = token
    mic.setLevelHandler(nil)
    task?.cancel()
    phase = .transcribing
    onChange()
    task = Task { [weak self] in
      do {
        let data = try await mic.stop()
        try Task.checkCancellation()
        guard let self, self.token == id else { return }
        self.shortcuts.releaseEscape()
        let text = try await transcribe(.wav(data, window: clock))
        guard self.token == id else { return }
        self.cancel()
        onComplete(text)
      } catch {
        guard let self, self.token == id else { return }
        self.cancel()
        onFail(error)
      }
    }
  }

  func cancel() {
    guard isActive || recorder != nil || task != nil else { return }
    token = UUID()
    task?.cancel()
    task = nil
    recorder?.setLevelHandler(nil)
    recorder?.cancel()
    recorder = nil
    window = nil
    shortcuts.releaseEscape()
    phase = .idle
  }
}
