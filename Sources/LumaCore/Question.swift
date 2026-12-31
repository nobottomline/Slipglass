import Foundation

public enum Question: Sendable {
  case text(String)
  case png(Data)
  case wav(Data, window: RecordingWindow = RecordingWindow())

  func checkSubmission() throws {
    try Task.checkCancellation()
    if case .wav(_, let window) = self, !window.canSend() {
      throw AssistantError("This recording expired and was discarded.")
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
  private struct Version: Sendable {
    let text: String
    var continuation: [Exchange] = []
  }
  private var versions: [Version]
  public private(set) var selected = 0
  public var count: Int { versions.count }
  public var answer: String { versions[selected].text }
  public var originalAnswer: String { versions[0].text }
  public init(question: Question, answer: String) {
    self.question = question
    self.versions = [Version(text: answer)]
  }
  public var userText: String {
    if case .text(let value) = question { return value }
    return ""
  }
}

extension Exchange {
  // Only inactive versions own their suffix. The selected path lives in history.
  @discardableResult public static func select(
    in history: inout [Exchange], at index: Int, offset: Int = 0, newAnswer: String? = nil
  ) -> Bool {
    guard history.indices.contains(index) else { return false }
    var item = history[index]
    let next = newAnswer == nil ? item.selected + offset : item.count
    if let newAnswer { item.versions.append(Version(text: newAnswer)) }
    guard item.versions.indices.contains(next), next != item.selected else { return false }
    item.versions[item.selected].continuation = Array(history.dropFirst(index + 1))
    let suffix = item.versions[next].continuation
    item.versions[next].continuation = []
    item.selected = next
    history.replaceSubrange(index..., with: [item] + suffix)
    return true
  }
}
