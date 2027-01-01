import AppKit
import Foundation
import Testing

@testable import SlipglassCore

@Test func waveEncoding() throws {
  var b = VoiceBuffer()
  try [Float](repeating: 0, count: 5).withUnsafeBytes { try b.append($0) }
  #expect(throws: AssistantError.self) { try b.wav() }
  try [Float(2), -2, 0.5].withUnsafeBytes { try b.append($0) }
  let wav = try b.wav()
  #expect(wav.count == 60)
  #expect(wav[24...27] == Data([192, 93, 0, 0]))
  #expect(wav.suffix(6) == Data([255, 127, 1, 128, 255, 63]))
  #expect(throws: AssistantError.self) { try [Float.nan].withUnsafeBytes { try b.append($0) } }
}

@Test func pagesWithoutCaption() async throws {
  let images = [Data([1]), Data([2])]
  let pages = Question.combined("", images: images)
  let turn = Exchange(question: pages, answer: "Done")
  #expect(turn.userText.isEmpty)
  let instruction = "Read the attached pages in order."
  #expect(pages.requestText == instruction)
  #expect(turn.question.transcriptText == instruction)
  #expect(Question.combined(instruction, images: images).caption == instruction)
  let api = try HTTPProvider(base: "https://example.org/v1", model: "example", key: "fixture")
  let request = try await api.makeRequest(pages, prompt: "Answer", history: [turn])
  let body = try #require(request.httpBody)
  let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
  let messages = try #require(json["messages"] as? [[String: Any]])
  let questions = messages.filter { $0["role"] as? String == "user" }
  #expect(questions.count == 2)
  for question in questions {
    let parts = try #require(question["content"] as? [[String: Any]])
    #expect(parts.first?["text"] as? String == instruction)
    let urls = parts.compactMap { ($0["image_url"] as? [String: String])?["url"] }
    #expect(urls == images.map { "data:image/png;base64," + $0.base64EncodedString() })
  }
}

@Test func requests() async throws {
  for url in [
    "http://example.org", "file:///tmp", "https://id@example.org", "https://example.org?a=b",
  ] {
    #expect(throws: AssistantError.self) { try HTTPProvider.baseURL(url) }
  }
  let provider = try HTTPProvider(base: "https://example.org/v1", model: "example", key: "fixture")
  for question in [Question.png(Data([1, 2])), .wav(Data([1, 2]))] {
    let req = try await provider.makeRequest(question, prompt: "answer")
    #expect(req.url?.path == "/v1/chat/completions")
    let data = try #require(req.httpBody)
    let obj = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let messages = try #require(obj["messages"] as? [[String: Any]])
    let content = try #require(messages.last?["content"] as? [[String: Any]])
    let kind = content.first?["type"] as? String
    switch question {
    case .text: Issue.record("Unexpected text")
    case .png, .pages: #expect(kind == "image_url")
    case .wav: #expect(kind == "input_audio")
    }
  }
}

@Test @MainActor func unsupportedAudioSource() async {
  #expect(!CallAudio.isValidBundleIdentifier(""))
  #expect(!CallAudio.isValidBundleIdentifier("invalid"))
  #expect(!CallAudio.isValidBundleIdentifier("com..app"))
  #expect(!CallAudio.isValidBundleIdentifier(".app"))
  #expect(!CallAudio.isValidBundleIdentifier("app."))
  #expect(!CallAudio.isValidBundleIdentifier("com.bad id"))
  #expect(!CallAudio.isValidBundleIdentifier("com.bad/path"))
  #expect(CallAudio.isValidBundleIdentifier("ru.keepcoder.Telegram"))
  #expect(CallAudio.isValidBundleIdentifier("com.microsoft.teams2"))
  #expect(CallAudio.isValidBundleIdentifier("com.google.Chrome"))
  #expect(CallAudio.isValidBundleIdentifier("us.zoom.xos"))
  await #expect(throws: AssistantError.self) { try await CallAudio().start(bundleID: "invalid") }
}

@Test @MainActor func cancelledCodex() async {
  let client = CodexSession(prompt: "Test", model: "fixture", executable: nil)
  client.cancel()
  await #expect(throws: (any Error).self) { try await client.answer(.png(Data())) { _ in } }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SLIPGLASS_CHECK_CODEX"] == "1"))
@MainActor func syntheticVoice() async throws {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let file = dir.appendingPathComponent("math.wav")
  let voice = Process()
  voice.executableURL = URL(fileURLWithPath: "/usr/bin/say")
  voice.arguments = [
    "-o", file.path, "--file-format=WAVE", "--data-format=LEI16@24000",
    "What is forty three times seven?",
  ]
  try voice.run()
  voice.waitUntilExit()
  try #require(voice.terminationStatus == 0)
  let client = CodexSession(
    prompt: "Answer only with digits. Do not use tools.", model: "gpt-6.3-astra")
  var answer = ""
  try await client.answer(.wav(try Data(contentsOf: file))) { answer += $0 }
  #expect(answer.trimmingCharacters(in: .whitespacesAndNewlines) == "301")
  answer = ""
  try await client.answer(.text("Subtract one from that result.")) { answer += $0 }
  #expect(answer.trimmingCharacters(in: .whitespacesAndNewlines) == "300")
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SLIPGLASS_CHECK_CODEX"] == "1"))
@MainActor func syntheticScreen() async throws {
  let image = NSImage(size: NSSize(width: 480, height: 150), flipped: false) { rect in
    NSColor.white.setFill()
    rect.fill()
    ("17 + 25 = ?" as NSString).draw(
      at: NSPoint(x: 35, y: 45),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 52), .foregroundColor: NSColor.black,
      ])
    return true
  }
  let tiff = try #require(image.tiffRepresentation)
  let data = try #require(
    NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
  let client = CodexSession(
    prompt: "Only output the result in digits. Never use tools.", model: "gpt-6.3-astra")
  var text = ""
  try await client.answer(.png(data)) { text += $0 }
  #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == "42")
  text = ""
  try await client.answer(.text("Multiply the FIRST number from the original image by 3.")) {
    text += $0
  }
  try #require(text.trimmingCharacters(in: .whitespacesAndNewlines) == "51")
  text = ""
  try await client.answer(.text("Add 2 to the previous result.")) { text += $0 }
  try #require(text.trimmingCharacters(in: .whitespacesAndNewlines) == "53")
  client.cancel()
  let retry = CodexSession(
    prompt: "Only output the result in digits. Never use tools.", model: "gpt-6.3-astra")
  text = ""
  try await retry.answer(
    .png(data), imageInstruction: "Multiply the FIRST number in the image by 3."
  ) { text += $0 }
  #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == "51")
  retry.cancel()
}

@Test func recordingExpiresDuringSleep() {
  let start = ContinuousClock.now
  let window = RecordingWindow(start: start)
  #expect(window.canSend(at: start.advanced(by: .milliseconds(59999))))
  #expect(!window.canSend(at: start.advanced(by: .seconds(60))))
  #expect(!window.canSend(at: start.advanced(by: .seconds(300))))
}

@Test func expiredAudioNeverSubmitted() {
  let stale = RecordingWindow(start: .now.advanced(by: .seconds(-80)))
  let audio = Question.wav(Data([1]), window: stale)
  #expect(throws: AssistantError.self) { try audio.checkSubmission() }
}

@Test func answerBranches() throws {
  var history = [
    Exchange(question: .text("first"), answer: "original"),
    Exchange(question: .text("second"), answer: "follow-up"),
  ]
  try #require(Exchange.select(in: &history, at: 1, newAnswer: "another follow-up"))
  try #require(Exchange.select(in: &history, at: 0, newAnswer: "replacement"))
  #expect(history.map(\.answer) == ["replacement"])
  history.append(Exchange(question: .text("other"), answer: "third"))
  try #require(Exchange.select(in: &history, at: 0, offset: -1))
  #expect(history.map(\.answer) == ["original", "another follow-up"])
  try #require(Exchange.select(in: &history, at: 1, offset: -1))
  #expect(history.map(\.answer) == ["original", "follow-up"])
  #expect(!Exchange.select(in: &history, at: 0, offset: -1))
  try #require(Exchange.select(in: &history, at: 0, offset: 1))
  #expect(history.map(\.answer) == ["replacement", "third"])
  #expect(!Exchange.select(in: &history, at: 2, newAnswer: "ignored"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SLIPGLASS_CHECK_SEARCH"] == "1"))
@MainActor func liveSearchAndEffort() async throws {
  let model = "gpt-6.3-astra"
  let choices = try await CodexSession.supportedEfforts(for: model)
  try #require(choices.contains(.low) && choices.contains(.high))
  let session = CodexSession(prompt: "Answer in English.", model: model, webSearch: true)
  defer { session.cancel() }
  var searched = false
  var text = ""
  try await session.answer(
    .text("Search the web for RFC 9110 at rfc-editor.org. Give its title and a Markdown link to the RFC."),
    effort: .low, onSearch: { searched = true }
  ) { text += $0 }
  #expect(searched)
  #expect(text.contains("HTTP Semantics"))
  #expect(text.contains("https://www.rfc-editor.org/"))
  text = ""
  searched = false
  try await session.answer(
    .text("Add one to that RFC number. Only output the integer. Do not search."),
    effort: .high, onSearch: { searched = true }
  ) { text += $0 }
  #expect(!searched)
  #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == "9111")
}

@Test func pageLimits() throws {
  let small = Data([5])
  try Question.validateImages(Array(repeating: small, count: 8))
  #expect(throws: AssistantError.self) {
    try Question.validateImages(Array(repeating: small, count: 9))
  }
  let chunk = Data(repeating: 1, count: 4 * 1024 * 1024)
  #expect(throws: AssistantError.self) {
    try Question.validateImages(Array(repeating: chunk, count: 7))
  }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SLIPGLASS_CHECK_CODEX"] == "1"))
@MainActor func splitImageQuestion() async throws {
  func page(_ label: String) throws -> Data {
    let image = NSImage(size: NSSize(width: 540, height: 140), flipped: false) { rect in
      NSColor.white.setFill()
      rect.fill()
      (label as NSString).draw(
        at: NSPoint(x: 26, y: 36),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black,
        ])
      return true
    }
    let bytes = try #require(image.tiffRepresentation)
    return try #require(NSBitmapImageRep(data: bytes)?.representation(using: .png, properties: [:]))
  }
  let pages = try [page("Calculate 97 minus"), page("36 times 2.")]
  let agent = CodexSession(
    prompt: "Read in order. Output only digits. Never use tools.", model: "gpt-6.3-astra")
  defer { agent.cancel() }
  var answer = ""
  try await agent.answer(
    .combined("One expression split over two pages. Use standard precedence.", images: pages)
  ) { answer += $0 }
  #expect(answer.trimmingCharacters(in: .whitespacesAndNewlines) == "25")
}

@Test func codexLaunchRestrictsOnlyDesignatedFolders() throws {
  let fm = FileManager.default
  let home = fm.temporaryDirectory.appendingPathComponent("Fixture Home " + UUID().uuidString)
  defer { try? fm.removeItem(at: home) }
  let workspace = home.appendingPathComponent("Work")
  try fm.createDirectory(at: workspace, withIntermediateDirectories: true)
  let blocked = [
    "Documents", "Desktop", "Downloads", "Library/Mobile Documents/com~apple~CloudDocs/Documents",
    "Library/Mobile Documents/com~apple~CloudDocs/Desktop",
  ]
  for folder in blocked + ["Documents Sample"] {
    let root = home.appendingPathComponent(folder)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("fixture".utf8).write(to: root.appendingPathComponent("sample"))
  }
  let process = Process()
  let script = """
    test "$PWD" = "$1" && test -z "$OLDPWD" || exit 2
    shift
    cat "../Documents Sample/sample" >/dev/null || exit 3
    for folder in "$@"; do
      if cat "../$folder/sample" >/dev/null; then exit 4; fi
      if touch "../$folder/write"; then exit 5; fi
    done
    exit 0
    """
  try CodexSession.configureLaunch(
    process, executable: URL(fileURLWithPath: "/bin/sh"),
    directory: workspace, home: home, arguments: ["-c", script, "test", workspace.path] + blocked)
  process.standardError = FileHandle.nullDevice
  try process.run()
  process.waitUntilExit()
  #expect(process.terminationStatus == 0)
}

@Test @MainActor func telegramViewerWinsOverUnderlyingChat() throws {
  let display = CGRect(x: -1440, y: 0, width: 1440, height: 900)
  func row(_ id: CGWindowID, _ layer: NSWindow.Level, _ rect: CGRect, pid: pid_t = 123) -> [String:
    Any]
  {
    [
      kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid,
      kCGWindowBounds as String: rect.dictionaryRepresentation,
      kCGWindowLayer as String: layer.rawValue,
    ]
  }
  let chat = row(1, .normal, display)
  let viewer = row(2, .popUpMenu, display)
  let small = row(3, .popUpMenu, CGRect(x: 0, y: 0, width: 150, height: 75))
  let other = row(4, .popUpMenu, display, pid: 999)
  func select(_ windows: [[String: Any]], _ bundle: String = "ru.keepcoder.Telegram") -> CGWindowID?
  {
    ScreenInput.selectedWindow(windows, pid: 123, bundle: bundle, displays: [display])?.id
  }
  #expect(select([small, other, viewer, chat]) == 2)
  #expect(select([chat, viewer]) == 2)
  #expect(select([small, other, chat]) == 1)
  #expect(select([viewer, chat], "example.other") == 1)
  let transition = row(5, .popUpMenu, display.insetBy(dx: 0, dy: 12))
  #expect(select([transition, chat]) == nil)
  #expect(select([other, small]) == nil)
}
