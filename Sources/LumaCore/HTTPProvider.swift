import Foundation

public struct AssistantError: LocalizedError, Sendable {
  public let errorDescription: String?
  public init(_ description: String) { errorDescription = description }
}

public struct HTTPProvider: Sendable {
  public let endpoint: URL
  let key: String
  let model: String
  let session: URLSession

  public static func baseURL(_ raw: String) throws -> URL {
    guard
      let url = URL(
        string: raw.trimmingCharacters(in: .whitespacesAndNewlines),
        encodingInvalidCharacters: false),
      url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil
    else {
      throw AssistantError("Enter an HTTPS API base URL without credentials or query parameters.")
    }
    if url.path.hasSuffix("/chat/completions") {
      throw AssistantError("Enter the base URL without /chat/completions.")
    }
    return url
  }

  // Share the transport, never credentials, cookies or response storage.
  private static let transport: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
  }()

  public init(base: String, model: String, key: String, session: URLSession? = nil) throws {
    endpoint = try Self.baseURL(base)
    self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !self.key.isEmpty, !self.model.isEmpty else {
      throw AssistantError("Set an API key and model in Settings.")
    }
    self.session = session ?? Self.transport
  }

  private func request(_ path: String, type: String = "application/json") -> URLRequest {
    var request = URLRequest(url: endpoint.appendingPathComponent(path))
    request.httpMethod = "POST"
    request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    request.setValue(type, forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 45
    return request
  }

  private func check(_ response: URLResponse) throws {
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(code) else {
      throw AssistantError("Provider returned HTTP \(code). Check the API key, model and endpoint.")
    }
  }

  private func transcribe(_ wav: Data, question: Question) async throws -> String {
    let boundary = UUID().uuidString
    let req = request("tools/asr", type: "multipart/form-data; boundary=\(boundary)")
    var body = Data(
      "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"voice.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
        .utf8)
    body.append(wav)
    body.append(Data("\r\n--\(boundary)--\r\n".utf8))
    try question.checkSubmission()
    let (data, response) = try await session.upload(for: req, from: body)
    try check(response)
    struct Transcript: Decodable { let text: String }
    let text = try JSONDecoder().decode(Transcript.self, from: data).text
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw AssistantError("No speech detected.")
    }
    return text
  }

  private var usesASR: Bool { endpoint.host?.lowercased() == "api.deepseek.com" }

  // After a successful transcription only text remains to be sent.
  func checkChatSubmission(_ question: Question) throws {
    if usesASR { try Task.checkCancellation() } else { try question.checkSubmission() }
  }

  private func prepare(_ question: Question) async throws -> Question {
    if case .wav(let data, _) = question, usesASR {
      return .text(try await transcribe(data, question: question))
    }
    return question
  }

  @MainActor public func dictate(_ clip: Question, prompt: String) async throws -> String {
    guard case .wav(let data, _) = clip else { throw AssistantError("Audio required.") }
    if usesASR { return try await transcribe(data, question: clip) }
    if endpoint.host?.lowercased() == "openrouter.ai" {
      var req = request("audio/transcriptions")
      req.httpBody = try JSONSerialization.data(
        withJSONObject: [
          "model": "openai/whisper-large-v3",
          "input_audio": ["data": data.base64EncodedString(), "format": "wav"],
        ] as [String: Any])
      try clip.checkSubmission()
      let (bytes, response) = try await session.data(for: req)
      try check(response)
      struct Transcript: Decodable { let text: String }
      return try JSONDecoder().decode(Transcript.self, from: bytes).text
    }
    var result = ""
    try await answer(clip, prompt: prompt) { result += $0 }
    return result
  }

  private func content(_ question: Question) -> Any {
    switch question {
    case .text(let text): return text
    case .pages(let images, _):
      return [["type": "text", "text": question.requestText] as [String: Any]]
        + images.map {
          [
            "type": "image_url",
            "image_url": ["url": "data:image/png;base64," + $0.base64EncodedString()],
          ]
        }
    case .png(let data):
      return [
        [
          "type": "image_url",
          "image_url": ["url": "data:image/png;base64," + data.base64EncodedString()],
        ]
      ] as [[String: Any]]
    case .wav(let data, _):
      return [
        [
          "type": "input_audio",
          "input_audio": ["data": data.base64EncodedString(), "format": "wav"],
        ]
      ] as [[String: Any]]
    }
  }

  func makeRequest(_ question: Question, prompt: String, history: [Exchange] = []) async throws
    -> URLRequest
  {
    return try await chatRequest(prepare(question), prompt: prompt, history: history)
  }

  private func chatRequest(_ prepared: Question, prompt: String, history: [Exchange]) throws
    -> URLRequest
  {
    var req = request("chat/completions")
    var messages: [[String: Any]] = [["role": "system", "content": prompt]]
    for exchange in history {
      if case .wav = exchange.question {
        throw AssistantError("Recordings cannot be sent again.")
      }
      messages.append(["role": "user", "content": content(exchange.question)])
      messages.append(["role": "assistant", "content": exchange.answer])
    }
    messages.append(["role": "user", "content": content(prepared)])
    req.httpBody = try JSONSerialization.data(withJSONObject: [
      "model": model, "stream": true, "messages": messages,
    ])
    return req
  }

  struct Chunk: Decodable {
    struct Choice: Decodable {
      struct Delta: Decodable { let content: String? }
      let delta: Delta
      let finish_reason: String?
    }
    let choices: [Choice]
  }

  @discardableResult public func answer(
    _ question: Question, prompt: String, history: [Exchange] = [],
    onText: @MainActor @Sendable (String) -> Void
  ) async throws -> Question {
    let prepared = try await prepare(question)
    let req = try chatRequest(prepared, prompt: prompt, history: history)
    try checkChatSubmission(question)
    let (bytes, response) = try await session.bytes(for: req)
    try check(response)
    var received = false
    var finished = false
    for try await line in bytes.lines where line.hasPrefix("data:") {
      try Task.checkCancellation()
      let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
      if json == "[DONE]" {
        finished = true
        break
      }
      let chunk = try JSONDecoder().decode(Chunk.self, from: Data(json.utf8))
      guard let choice = chunk.choices.first else { continue }
      if let text = choice.delta.content, !text.isEmpty {
        received = true
        await onText(text)
      }
      if let reason = choice.finish_reason {
        guard reason == "stop" else {
          throw AssistantError("The provider stopped before finishing the answer.")
        }
        finished = true
      }
    }
    guard finished, received else { throw AssistantError("The response ended unexpectedly.") }
    if case .wav = prepared { return .text("[Voice question]") }
    return prepared
  }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

// The Chat Completions adapter sends the same model and credentials as Quick.
// Tool calls must go through the same bounded dispatcher used by Codex.
extension HTTPProvider {
  // A single Research turn owns one input channel. Chat Completions cannot
  // steer a live response, so replace only the outstanding HTTP request.
  @MainActor public final class ResearchInput {
    fileprivate var pending: [String] = []
    fileprivate var request: Task<(Data, URLResponse), Error>?

    public init() {}

    public func steer(_ text: String) {
      pending.append(text)
      request?.cancel()
    }
  }

  @MainActor public func research(
    _ question: Question, prompt: String, tools: StudyTools, input: ResearchInput = ResearchInput(),
    onText: @MainActor @Sendable (String) -> Void
  ) async throws {
    let thread = UUID().uuidString
    let turn = UUID().uuidString
    await tools.beginTurn()
    var messages: [[String: Any]] = [
      ["role": "system", "content": prompt + "\n" + tools.instructions],
      ["role": "user", "content": content(question)],
    ]
    let functions = tools.definitions.map { spec -> [String: Any] in
      [
        "type": "function",
        "function": [
          "name": spec["name"]!, "description": spec["description"]!,
          "parameters": spec["inputSchema"]!,
        ],
      ]
    }
    var completedCalls = 0
    while true {
      try Task.checkCancellation()
      for text in input.pending {
        messages.append(["role": "user", "content": text])
      }
      input.pending.removeAll()
      var req = request("chat/completions")
      req.timeoutInterval = 180
      let final = completedCalls >= StudyTools.callBudget
      var body: [String: Any] = ["model": model, "stream": false, "messages": messages]
      if final {
        body["messages"] = messages + [["role": "user", "content": StudyTools.finishInstruction]]
      } else {
        body["tools"] = functions
      }
      req.httpBody = try JSONSerialization.data(withJSONObject: body)
      let request = Task { try await session.data(for: req) }
      input.request = request
      let result = await withTaskCancellationHandler {
        await request.result
      } onCancel: {
        request.cancel()
      }
      input.request = nil
      try Task.checkCancellation()
      // Do not execute stale tool calls even if the network beat cancellation.
      if !input.pending.isEmpty { continue }
      let (data, response) = try result.get()
      try check(response)
      guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        let choice = (json["choices"] as? [[String: Any]])?.first,
        let message = choice["message"] as? [String: Any]
      else {
        throw AssistantError("Research needs a Chat Completions model with tool support.")
      }
      let calls = message["tool_calls"] as? [[String: Any]] ?? []
      if calls.isEmpty {
        guard choice["finish_reason"] as? String == "stop",
          let text = message["content"] as? String,
          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
          throw AssistantError("The provider did not finish its answer.")
        }
        onText(text)
        return
      }
      guard !final else { throw AssistantError("Research reached its tool limit.") }
      guard calls.count <= StudyTools.callBudget, choice["finish_reason"] as? String == "tool_calls"
      else {
        throw AssistantError("Invalid tool response.")
      }
      messages.append(message)
      var images = [[String: Any]]()
      for call in calls {
        try Task.checkCancellation()
        guard let id = call["id"] as? String else { throw AssistantError("Missing tool call ID.") }
        // A completion can request several tools. Finish the one already in flight
        // and account for every remaining ID without executing the obsolete plan.
        if !input.pending.isEmpty {
          messages.append([
            "role": "tool", "tool_call_id": id,
            "content": "Skipped after user clarification.",
          ])
          continue
        }
        if completedCalls >= StudyTools.callBudget {
          messages.append([
            "role": "tool", "tool_call_id": id, "content": StudyTools.finishInstruction,
          ])
          continue
        }
        completedCalls += 1
        guard call["type"] as? String == "function",
          let function = call["function"] as? [String: Any], let name = function["name"] as? String,
          let raw = function["arguments"] as? String, raw.utf8.count < 16384,
          let args = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]
        else {
          throw AssistantError("Invalid tool arguments.")
        }
        let toolInput = try JSONSerialization.data(
          withJSONObject: [
            "threadId": thread, "turnId": turn, "callId": id, "tool": name, "arguments": args,
          ] as [String: Any])
        let result = try await tools.execute(toolInput, thread: thread, turn: turn)
        let text = result.contentItems.compactMap { $0["text"] }.joined(separator: "\n")
        messages.append(["role": "tool", "tool_call_id": id, "content": text])
        for item in result.contentItems {
          if let url = item["imageUrl"] {
            images.append(["type": "text", "text": "Page from tool call " + id])
            images.append(["type": "image_url", "image_url": ["url": url]])
          }
        }
      }
      if !images.isEmpty { messages.append(["role": "user", "content": images]) }
    }
  }
}
