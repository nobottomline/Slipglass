import Foundation

public enum Question: Sendable {
  case text(String)
  case png(Data)
  case wav(Data, window: RecordingWindow = RecordingWindow())

  func checkSubmission() throws {
    try Task.checkCancellation()
    if case .wav(_, let window) = self, !window.canSend() {
      throw AssistantError("Запись устарела и не была отправлена.")
    }
  }
}

public struct RecordingWindow: Sendable {
  public let start: ContinuousClock.Instant
  public init(start: ContinuousClock.Instant = .now) { self.start = start }
  public func elapsed(at now: ContinuousClock.Instant = .now) -> Int {
    max(0, Int(start.duration(to: now).components.seconds))
  }
  public func canSend(at now: ContinuousClock.Instant = .now) -> Bool {
    now < start.advanced(by: .seconds(60))
  }
}

public struct Exchange: Sendable {
  public let question: Question
  public let answer: String
  public init(question: Question, answer: String) {
    self.question = question
    self.answer = answer
  }
  public var userText: String {
    if case .text(let value) = question { return value }
    return ""
  }
}
