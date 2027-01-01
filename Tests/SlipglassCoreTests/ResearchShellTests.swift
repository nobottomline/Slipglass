import Darwin
import Foundation
import Testing

@testable import SlipglassCore

@Test func bashAndPython() async throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  let note = directory.appendingPathComponent("Lesson.md")
  try "7 5 2 4 13".write(to: note, atomically: true, encoding: .utf8)
  let course = LectureLibrary()
  _ = try await course.load(directory)
  let shell = try await ResearchShell(library: course)
  let result = try await shell.run(
    """
    cat ../course/D1.txt | python3 -c 'import sys, math, statistics; a,x,b,y,c=map(int,sys.stdin.read().split());print(a*x-b*y+c)' > answer
    cat answer
    """)
  #expect(result.success && result.output == "Exit 0\n40\n")
  #expect(try await shell.run("cat answer").output == "Exit 0\n40\n")
  #expect(try await !shell.run("echo x > ../course/D1.txt").success)
  #expect(try await !shell.run("cat '\(note.path)'").success)
  #expect(try await !shell.run("echo other > '\(note.path)'").success)
  #expect(try String(contentsOf: note, encoding: .utf8) == "7 5 2 4 13")
  #expect(
    try await !shell.run("python3 -c 'import socket; socket.socket().bind((\"127.0.0.1\",0))'")
      .success)
  #expect(try await !shell.run("false | cat").success)
}

@Test func bashLimits() async throws {
  let shell = try await ResearchShell(library: nil)
  let output = try await shell.run("yes abc")
  #expect(!output.success && output.output.utf8.count < 25000)
  let expired = try await shell.run("sleep 10", limit: .milliseconds(100))
  #expect(!expired.success && expired.output.contains("timed out"))
  let marker = shell.root.appendingPathComponent("work/ready")
  let command = Task { try await shell.run("sleep 10 & echo $! > child; mv child ready; wait") }
  let deadline = ContinuousClock.now + .seconds(3)
  while !FileManager.default.fileExists(atPath: marker.path) {
    try #require(ContinuousClock.now < deadline)
    try await Task.sleep(for: .milliseconds(20))
  }
  let value = try String(contentsOf: marker, encoding: .utf8)
  let pid = try #require(pid_t(value.trimmingCharacters(in: .whitespacesAndNewlines)))
  try #require(pid > 1 && kill(pid, 0) == 0)
  command.cancel()
  await #expect(throws: CancellationError.self) { try await command.value }
  while kill(pid, 0) == 0 {
    try #require(ContinuousClock.now < deadline)
    try await Task.sleep(for: .milliseconds(20))
  }
  #expect(errno == ESRCH)
}

@Test func researchWithoutFolder() async throws {
  let tools = StudyTools { _ in }
  #expect(tools.definitions.compactMap { $0["name"] as? String } == ["run_bash"])
  let request = Data(
    #"{"threadId":"t","turnId":"a","callId":"1","tool":"run_bash","arguments":{"command":"pwd"}}"#
      .utf8)
  let result = try await tools.execute(request, thread: "t", turn: "a")
  let reply = try #require(result.contentItems.first?["text"])
  let path = try #require(reply.split(separator: "\n").last)
  let root = URL(fileURLWithPath: String(path)).deletingLastPathComponent()
  #expect(result.success && root.lastPathComponent.hasPrefix("Slipglass-Research-"))
  #expect(FileManager.default.fileExists(atPath: root.path))
  await tools.close()
  #expect(!FileManager.default.fileExists(atPath: root.path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SLIPGLASS_CHECK_COURSE"] == "1"))
@MainActor func offlineToolsInCodex() async throws {
  var executed = false
  let tools = StudyTools { event in
    if case .action(let label) = event, label.hasPrefix("Ran Bash") { executed = true }
  }
  let session = CodexSession(
    prompt: "Verify the result with the requested tool.", model: "gpt-6.3-astra",
    webSearch: false, study: tools)
  defer { session.cancel() }
  var text = ""
  var searched = false
  try await session.answer(
    .text("Actually run python3 via run_bash to compute 91 * 37. Only return the integer."),
    effort: .high, onSearch: { searched = true }
  ) { text += $0 }
  #expect(executed && !searched)
  #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == "3367")
}
