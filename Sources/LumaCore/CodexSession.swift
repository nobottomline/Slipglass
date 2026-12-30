import Foundation

// One ephemeral thread per question. Prepare it while the user speaks.
public final class CodexSession: Sendable {
  private typealias JSON = [String: Any]
  private let process = Process()
  private let input = AsyncStream<Question>.makeStream(bufferingPolicy: .bufferingOldest(1))
  private let output = AsyncThrowingStream<String, Error>.makeStream()
  private let worker: Task<Void, Never>

  public static var installed: URL? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    return [
      "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
      home.appendingPathComponent(".local/bin/codex").path,
    ]
    .first(where: FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
  }

  public init(prompt: String, model: String, executable: URL? = installed) {
    let sink = output.continuation
    let stream = input.stream
    let p = process
    worker = Task.detached {
      defer { Self.terminate(p) }
      do {
        guard let executable else {
          throw AssistantError("Install Codex CLI and sign in with ChatGPT.")
        }
        try await Self.run(stream, sink, prompt, model, executable, p)
        sink.finish()
      } catch {
        sink.finish(
          throwing: error as? AssistantError ?? AssistantError("Could not connect to Codex CLI."))
      }
    }
  }

  public func answer(_ question: Question, onText: @MainActor @Sendable (String) -> Void)
    async throws
  {
    input.continuation.yield(question)
    input.continuation.finish()
    let timeout = Task {
      try await Task.sleep(for: .seconds(90))
      output.continuation.finish(throwing: AssistantError("Codex timed out."))
      cancel()
    }
    defer {
      timeout.cancel()
      cancel()
    }
    try await withTaskCancellationHandler {
      for try await text in output.stream {
        try Task.checkCancellation()
        await onText(text)
      }
      try Task.checkCancellation()
    } onCancel: {
      self.cancel()
    }
  }

  public func cancel() {
    input.continuation.finish()
    worker.cancel()
    Self.terminate(process)
  }

  deinit { cancel() }

  private static func terminate(_ p: Process) {
    guard p.isRunning else { return }
    p.terminate()
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
      if p.isRunning { _ = kill(p.processIdentifier, SIGKILL) }
    }
  }

  private static func run(
    _ stream: AsyncStream<Question>, _ sink: AsyncThrowingStream<String, Error>.Continuation,
    _ prompt: String, _ model: String, _ url: URL, _ p: Process
  ) async throws {
    let input = Pipe()
    let output = Pipe()
    p.executableURL = url
    p.currentDirectoryURL = URL(fileURLWithPath: "/")
    p.arguments =
      [
        "app-server", "--stdio", "-c", "mcp_servers={}", "-c", "web_search='disabled'", "-c",
        "project_doc_max_bytes=0",
      ]
      + ["shell_tool", "view_image", "apps", "plugins", "hooks", "multi_agent", "multi_agent_v2"]
      .flatMap { ["--disable", $0] }
    p.standardInput = input
    p.standardOutput = output
    p.standardError = FileHandle.nullDevice
    try Task.checkCancellation()
    try p.run()
    let writer = input.fileHandleForWriting
    defer { try? writer.close() }
    _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
    func send(_ method: String, _ id: Int?, _ params: JSON, submission: Question? = nil) throws {
      try Task.checkCancellation()
      var message: JSON = ["method": method, "params": params]
      if let id { message["id"] = id }
      var data = try JSONSerialization.data(withJSONObject: message)
      data.append(10)
      try submission?.checkSubmission()
      try writer.write(contentsOf: data)
    }
    let failed = AssistantError("Codex could not finish. Check your login, model and usage limits.")
    try send("initialize", 1, ["clientInfo": ["name": "lumakey", "version": "0.1.0"]])
    var bytes = Data()
    var thread = ""
    var received = false
    var modalities = [String]()
    var chunk = [UInt8](repeating: 0, count: 65536)
    while true {
      try Task.checkCancellation()
      let n = Darwin.read(output.fileHandleForReading.fileDescriptor, &chunk, 65536)
      if n < 0 && errno == EINTR { continue }
      guard n > 0 else { throw failed }
      bytes.append(contentsOf: chunk.prefix(n))
      guard bytes.count < 32_000_000 else { throw failed }
      while let nl = bytes.firstIndex(of: 10) {
        let line = bytes[..<nl]
        bytes.removeSubrange(...nl)
        guard let obj = try JSONSerialization.jsonObject(with: line) as? JSON else { throw failed }
        if let id = obj["id"] as? Int {
          guard let result = obj["result"] as? JSON else { throw failed }
          switch id {
          case 1:
            try send("initialized", nil, [:])
            try send("account/read", 2, ["refreshToken": false])
          case 2:
            guard (result["account"] as? JSON)?["type"] as? String == "chatgpt" else {
              throw AssistantError("Run codex login and choose ChatGPT.")
            }
            try send("model/list", 3, [:])
          case 3:
            guard
              let item = (result["data"] as? [JSON])?.first(where: { $0["id"] as? String == model })
            else {
              throw AssistantError("Model unavailable in Codex. Check Settings.")
            }
            modalities = item["inputModalities"] as? [String] ?? []
            try send(
              "thread/start", 4,
              [
                "model": model, "modelProvider": "openai", "ephemeral": true,
                "sandbox": "read-only", "approvalPolicy": "never", "developerInstructions": prompt,
              ])
          case 4:
            guard let id = (result["thread"] as? JSON)?["id"] as? String else { throw failed }
            thread = id
            var iterator = stream.makeAsyncIterator()
            guard let question = await iterator.next() else { throw CancellationError() }
            let media: (String, String)
            switch question {
            case .png(let data):
              media = ("image", "data:image/png;base64," + data.base64EncodedString())
            case .wav(let data, _):
              media = ("audio", "data:audio/wav;base64," + data.base64EncodedString())
            }
            guard modalities.contains(media.0) else {
              throw AssistantError("This Codex model cannot accept \(media.0).")
            }
            try send(
              "turn/start", 5,
              [
                "threadId": thread, "effort": "low",
                "input": [
                  ["type": "text", "text": "Answer the questions in this attachment."],
                  ["type": media.0, "url": media.1],
                ],
              ], submission: question)
          default: break
          }
          continue
        }
        guard obj["id"] == nil else { throw failed }
        guard let params = obj["params"] as? JSON, params["threadId"] as? String == thread else {
          continue
        }
        switch obj["method"] as? String {
        case "item/agentMessage/delta":
          if let text = params["delta"] as? String, !text.isEmpty {
            received = true
            sink.yield(text)
          }
        case "turn/completed":
          guard received, (params["turn"] as? JSON)?["status"] as? String == "completed" else {
            throw failed
          }
          return
        default: break
        }
      }
    }
  }
}
