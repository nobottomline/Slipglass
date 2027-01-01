import Foundation

public enum Question: Sendable {
  case text(String)
  case png(Data)
  case pages([Data], String)
  case wav(Data, window: RecordingWindow = RecordingWindow())

  public var caption: String {
    switch self {
    case .text(let text), .pages(_, let text): return text
    default: return ""
    }
  }

  // Provider instructions are never part of the user's editable caption.
  public var requestText: String {
    if case .pages(_, let text) = self, text.isEmpty { return "Read the attached pages in order." }
    return caption
  }

  public var transcriptText: String {
    requestText.isEmpty ? "See attached page" : requestText
  }

  public static func validateImages(_ images: [Data]) throws {
    guard images.count <= 8, images.reduce(0, { $0 + $1.count }) <= 24 * 1024 * 1024 else {
      throw AssistantError(
        "Up to eight images (24 MB total) per chat. Start a new chat or use smaller images.")
    }
  }

  public var images: [Data] {
    switch self {
    case .png(let data): return [data]
    case .pages(let pages, _): return pages
    default: return []
    }
  }

  public static func combined(_ text: String, images: [Data]) -> Question {
    if images.isEmpty { return .text(text) }
    if text.isEmpty && images.count == 1 { return .png(images[0]) }
    return .pages(images, text)
  }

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
  public var userText: String { question.caption }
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
