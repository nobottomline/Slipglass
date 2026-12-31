import Foundation

// One ephemeral thread per task, including its text follow-ups. Prepare it while the user speaks.
public final class CodexSession: Sendable {
  private typealias JSON = [String: Any]
  private let process = Process()
  private struct Turn: Sendable {
    let question: Question
    let imageInstruction: String?
  }
  private let input = AsyncStream<Turn>.makeStream(bufferingPolicy: .bufferingOldest(1))
  private enum Event: Sendable {
    case text(String)
    case completed
  }
  private let output = AsyncThrowingStream<Event, Error>.makeStream()
  @MainActor private var answering = false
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

  @MainActor public func answer(
    _ question: Question, imageInstruction: String? = nil,
    onText: @MainActor @Sendable (String) -> Void
  )
    async throws
  {
    try Task.checkCancellation()
    guard !answering else { throw AssistantError("Wait for the previous answer to finish.") }
    answering = true
    defer { answering = false }
    input.continuation.yield(Turn(question: question, imageInstruction: imageInstruction))
    let timeout = Task {
      try await Task.sleep(for: .seconds(90))
      try Task.checkCancellation()
      output.continuation.finish(throwing: AssistantError("Codex timed out."))
      cancel()
    }
    defer { timeout.cancel() }
    try await withTaskCancellationHandler {
      for try await event in output.stream {
        try Task.checkCancellation()
        switch event {
        case .text(let text): onText(text)
        case .completed: return
        }
      }
      throw AssistantError("This Codex conversation has ended. Start a new chat.")
    } onCancel: {
      self.cancel()
    }
  }

  public func cancel() {
    input.continuation.finish()
    worker.cancel()
    output.continuation.finish(throwing: CancellationError())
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
    _ stream: AsyncStream<Turn>, _ sink: AsyncThrowingStream<Event, Error>.Continuation,
    _ prompt: String, _ model: String, _ url: URL, _ p: Process
  ) async throws {
    let input = Pipe()
    let output = Pipe()
    p.executableURL = url
    // Never use the user's home or a project as an implicit Codex workspace.
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "LumaKey-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: directory) }
    p.currentDirectoryURL = directory
    p.arguments =
      [
        "app-server", "--stdio", "-c", "mcp_servers={}", "-c", "web_search='disabled'", "-c",
        "project_doc_max_bytes=0",
      ]
      + [
        "shell_tool", "view_image", "apps", "plugins", "hooks", "multi_agent", "multi_agent_v2",
        "memories", "external_agent_memory_import",
      ]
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
    try send("initialize", 1, [
      "clientInfo": [
        "name": "lumakey",
        "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev",
      ],
      "capabilities": ["experimentalApi": true],
    ])
    var bytes = Data()
    var thread = ""
    var received = false
    var modalities = [String]()
    var iterator = stream.makeAsyncIterator()
    var turnRequest = 4
    var turnID: String?
    func submit(_ turn: Turn) throws {
      let question = turn.question
      func attachment(_ type: String, _ url: String) throws -> [JSON] {
        guard modalities.contains(type) else {
          let kind = type == "audio" ? "audio" : "images"
          throw AssistantError("\(model) does not accept \(kind). Choose GPT-6.3 Astra in Settings.")
        }
        return [
          [
            "type": "text",
            "text": turn.imageInstruction ?? "Answer the questions in this attachment.",
          ],
          ["type": type, "url": url],
        ]
      }
      let parts: [JSON]
      switch question {
      case .text(let text): parts = [["type": "text", "text": text]]
      case .png(let data):
        parts = try attachment("image", "data:image/png;base64," + data.base64EncodedString())
      case .wav(let data, _):
        parts = try attachment("audio", "data:audio/wav;base64," + data.base64EncodedString())
      }
      received = false
      turnID = nil
      turnRequest += 1
      try send(
        "turn/start", turnRequest, ["threadId": thread, "effort": "low", "input": parts],
        submission: question)
    }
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
          guard let result = obj["result"] as? JSON else {
            if id == 4 {
              throw AssistantError("Could not open an isolated chat. Check your sign-in and update Codex CLI.")
            }
            throw failed
          }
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
                "cwd": directory.path, "sandbox": "read-only", "approvalPolicy": "never",
                "isolatedDynamicTools": true, "dynamicTools": [], "environments": [],
                "baseInstructions": "Answer only from this conversation. Never invoke tools.",
                "developerInstructions": prompt,
              ])
          case 4:
            guard let id = (result["thread"] as? JSON)?["id"] as? String else { throw failed }
            thread = id
            guard let question = await iterator.next() else { return }
            try submit(question)
          case turnRequest:
            guard let id = (result["turn"] as? JSON)?["id"] as? String else { throw failed }
            turnID = id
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
          guard let turnID, params["turnId"] as? String == turnID else { continue }
          if let text = params["delta"] as? String, !text.isEmpty {
            received = true
            sink.yield(.text(text))
          }
        case "turn/completed":
          guard let turnID, let turn = params["turn"] as? JSON, turn["id"] as? String == turnID
          else { continue }
          guard received, turn["status"] as? String == "completed" else { throw failed }
          sink.yield(.completed)
          guard let next = await iterator.next() else { return }
          try submit(next)
        default: break
        }
      }
    }
  }
}
