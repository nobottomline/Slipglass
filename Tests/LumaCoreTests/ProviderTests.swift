import Foundation
import Testing

@testable import LumaCore

private final class FixtureTransport: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url, let client else { return }
    let response: String
    let code: Int
    switch url.path {
    case "/v1/tools/asr", "/dictation/tools/asr":
      code = 200
      response = #"{"text":"What is six times seven?"}"#
    case "/v1/chat/completions":
      code = 200
      response = """
        data: {"choices":[{"delta":{"content":"4"}}]}

        data: {"choices":[{"delta":{"content":"2"},"finish_reason":"stop"}]}

        data: [DONE]

        """
    case "/interrupted/chat/completions":
      code = 200
      response = "data: {\"choices\":[{\"delta\":{\"content\":\"partial\"}}]}\n\n"
    default:
      code = 429
      response = "Do not surface the response body."
    }
    let http = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
    client.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
    client.urlProtocol(self, didLoad: Data(response.utf8))
    client.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@MainActor @Test func httpAnswersAndErrors() async throws {
  let config = URLSessionConfiguration.ephemeral
  config.protocolClasses = [FixtureTransport.self]
  let session = URLSession(configuration: config)
  defer { session.invalidateAndCancel() }
  let deep = try HTTPProvider(
    base: "https://api.deepseek.com/v1", model: "fixture", key: "fixture", session: session)
  let request = try await deep.makeRequest(.wav(Data([1, 2])), prompt: "Test")
  let body = try #require(request.httpBody)
  #expect(String(decoding: body, as: UTF8.self).contains("What is six times seven?"))
  // The dictation endpoint rejects chat requests. Only ASR should be used.
  let dictation = try HTTPProvider(
    base: "https://api.deepseek.com/dictation", model: "fixture", key: "fixture", session: session)
  let transcript = try await dictation.dictate(.wav(Data([1, 2])), prompt: "Transcribe")
  #expect(transcript == "What is six times seven?")
  var parts: [String] = []
  try await deep.answer(.wav(Data([1, 2])), prompt: "Test") { parts.append($0) }
  #expect(parts == ["4", "2"])
  for path in ["interrupted", "limited"] {
    let provider = try HTTPProvider(
      base: "https://example.org/" + path, model: "fixture", key: "fixture", session: session)
    do {
      try await provider.answer(.png(Data([1])), prompt: "Test") { _ in }
      Issue.record("Unexpected success")
    } catch {
      #expect(!error.localizedDescription.contains("response body"))
      #expect(error.localizedDescription.contains(path == "limited" ? "429" : "unexpectedly"))
    }
  }
}

@Test func onlyAudioUploadExpires() async throws {
  let window = RecordingWindow(start: .now.advanced(by: .seconds(-65)))
  let question = Question.wav(Data([1, 2]), window: window)
  let config = URLSessionConfiguration.ephemeral
  config.protocolClasses = [FixtureTransport.self]
  let session = URLSession(configuration: config)
  defer { session.invalidateAndCancel() }
  let deep = try HTTPProvider(
    base: "https://api.deepseek.com/v1", model: "fixture", key: "fixture", session: session)
  let inline = try HTTPProvider(
    base: "https://example.org/v1", model: "fixture", key: "fixture", session: session)
  await #expect(throws: AssistantError.self) {
    try await deep.makeRequest(question, prompt: "Test")
  }
  #expect(throws: AssistantError.self) { try inline.checkChatSubmission(question) }
  try deep.checkChatSubmission(question)
}

@Test @MainActor func followUpMessages() async throws {
  let config = URLSessionConfiguration.ephemeral
  config.protocolClasses = [FixtureTransport.self]
  let session = URLSession(configuration: config)
  defer { session.invalidateAndCancel() }
  let client = try HTTPProvider(
    base: "https://example.org/v1", model: "fixture", key: "fixture", session: session)
  let image = Question.png(Data([1, 2]))
  let history = [
    Exchange(question: image, answer: "42"), Exchange(question: .text("Double it"), answer: "84"),
  ]
  let request = try await client.makeRequest(.text("Again"), prompt: "Test", history: history)
  let data = try #require(request.httpBody)
  let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
  let messages = try #require(json["messages"] as? [[String: Any]])
  #expect(
    messages.compactMap { $0["role"] as? String } == [
      "system", "user", "assistant", "user", "assistant", "user",
    ])
  let content = try #require(messages[1]["content"] as? [[String: Any]])
  #expect(content[0]["type"] as? String == "image_url")
  #expect(
    messages.compactMap { $0["content"] as? String } == ["Test", "42", "Double it", "84", "Again"])
  let deep = try HTTPProvider(
    base: "https://api.deepseek.com/v1", model: "fixture", key: "fixture", session: session)
  let original = try await deep.answer(.wav(Data([1, 2])), prompt: "Test") { _ in }
  let followUp = try await deep.makeRequest(
    .text("Again"), prompt: "Test", history: [Exchange(question: original, answer: "42")])
  let body = try #require(followUp.httpBody)
  #expect(String(decoding: body, as: UTF8.self).contains("What is six times seven?"))
  #expect(!String(decoding: body, as: UTF8.self).contains("input_audio"))
  await #expect(throws: AssistantError.self) {
    try await client.makeRequest(
      .text("Again"), prompt: "Test", history: [Exchange(question: .wav(Data([1])), answer: "42")])
  }
}
