import Darwin
import Foundation

/// A private working directory for one Research thread. The host never follows
/// agent-supplied paths. Course inputs and scratch files have separate roots.
final class ResearchShell: Sendable {
  let root: URL
  private let work: URL
  private static let runtime = python()
  static var hasPython: Bool { runtime != nil }
  let omitted: Int
  private static let unavailable = AssistantError("Could not start isolated Bash on this Mac.")

  private static let profile = """
    (version 1)
    (deny default)
    (import "dyld-support.sb")
    (allow process-fork process-exec sysctl-read)
    (deny process-exec (literal "/usr/bin/python3"))
    (allow file-read* file-map-executable
      (subpath "/bin") (subpath "/usr/bin") (subpath "/usr/lib") (subpath "/usr/share")
      (subpath "/System/Library") (subpath (param "PYTHON"))
      (literal "/dev/urandom") (literal "/dev/random") (literal "/dev/null"))
    (allow file-read* (subpath (param "ROOT")))
    (allow file-write* (subpath (param "WORK")) (literal "/dev/null"))
    (allow file-read-metadata (path-ancestors (param "ROOT") (param "PYTHON")))
    """

  private static func python() -> URL? {
    let fm = FileManager.default
    let roots = [
      "/Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework",
      "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework",
      "/Library/Frameworks/Python.framework",
    ]
    for path in roots {
      let bin = URL(fileURLWithPath: path).appendingPathComponent("Versions/Current/bin/python3")
        .resolvingSymlinksInPath()
      if fm.isExecutableFile(atPath: bin.path), bin.path.hasPrefix(path + "/Versions/") {
        return bin
      }
    }
    for path in ["/opt/homebrew/bin/python3", "/usr/local/bin/python3"] {
      let bin = URL(fileURLWithPath: path).resolvingSymlinksInPath()
      if fm.isExecutableFile(atPath: bin.path), bin.path.contains("/Python.framework/Versions/") {
        return bin
      }
    }
    return nil
  }

  init(library: LectureLibrary?) async throws {
    let fm = FileManager.default
    let parent = fm.temporaryDirectory.resolvingSymlinksInPath()
    let directory = parent.appendingPathComponent("Slipglass-Research-" + UUID().uuidString)
    let scratch = directory.appendingPathComponent("work")
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    do {
      try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
      if let library {
        let course = directory.appendingPathComponent("course")
        try fm.createDirectory(at: course, withIntermediateDirectories: false)
        omitted = try await library.writeTextSnapshot(to: course)
      } else {
        omitted = 0
      }
    } catch {
      try? fm.removeItem(at: directory)
      throw error
    }
    root = directory
    work = scratch
  }

  deinit { try? FileManager.default.removeItem(at: root) }

  struct Result: Sendable {
    let success: Bool
    let output: String
  }

  /// Give every launch a new process group, including pipelines and background
  /// children. Close inherited descriptors, including the Codex transport.
  private func spawn(_ command: String, output: Int32) throws -> pid_t {
    var actions: posix_spawn_file_actions_t?
    var attrs: posix_spawnattr_t?
    guard posix_spawn_file_actions_init(&actions) == 0 else { throw Self.unavailable }
    defer { posix_spawn_file_actions_destroy(&actions) }
    guard posix_spawnattr_init(&attrs) == 0 else { throw Self.unavailable }
    defer { posix_spawnattr_destroy(&attrs) }
    guard
      posix_spawnattr_setflags(&attrs, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        == 0,
      posix_spawnattr_setpgroup(&attrs, 0) == 0,
      posix_spawn_file_actions_addchdir_np(&actions, work.path) == 0,
      posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0) == 0,
      posix_spawn_file_actions_adddup2(&actions, output, 1) == 0,
      posix_spawn_file_actions_adddup2(&actions, output, 2) == 0
    else { throw Self.unavailable }

    // Foundation may shorten /private/var to /var. Seatbelt matches the
    // kernel path, including the /private prefix.
    guard let pathBytes = realpath(root.path, nil) else { throw Self.unavailable }
    defer { free(pathBytes) }
    let canonical = String(cString: pathBytes)
    let pythonBin = Self.runtime?.deletingLastPathComponent()
    let pythonHome = pythonBin?.deletingLastPathComponent().path ?? "/usr/lib"
    let path = [pythonBin?.path, "/bin", "/usr/bin"].compactMap { $0 }.joined(separator: ":")
    let env = [
      "HOME=" + canonical + "/work", "TMPDIR=" + canonical + "/work", "PATH=" + path,
      "LANG=en_US.UTF-8",
      "PYTHONNOUSERSITE=1", "PYTHONDONTWRITEBYTECODE=1", "PYTHONUTF8=1",
    ]
    let program = "/usr/bin/sandbox-exec"
    let script = """
      ulimit -c 0 && ulimit -t 15 && ulimit -f 16384 && ulimit -n 128 || exit 125
      set -o pipefail
      \(command)
      """
    let args = [
      program, "-D", "ROOT=" + canonical, "-D", "WORK=" + canonical + "/work",
      "-D", "PYTHON=" + pythonHome, "-p", Self.profile, "/bin/bash", "--noprofile", "--norc", "-c",
      script,
    ]
    let strings = (args + env).map { strdup($0) }
    defer { strings.forEach { free($0) } }
    guard strings.allSatisfy({ $0 != nil }) else { throw Self.unavailable }
    var argv = Array(strings.prefix(args.count)) + [nil]
    var envp = Array(strings.suffix(env.count)) + [nil]
    var pid: pid_t = 0
    guard posix_spawn(&pid, program, &actions, &attrs, &argv, &envp) == 0, pid > 1 else {
      throw Self.unavailable
    }
    return pid
  }

  func run(_ command: String, limit: Duration = .seconds(20)) async throws -> Result {
    try Task.checkCancellation()
    guard !command.isEmpty, !command.utf8.contains(0), command.utf8.count <= 12000 else {
      return Result(success: false, output: "Expected a Bash command up to 12 KB.")
    }
    let output = Pipe()
    let reader = output.fileHandleForReading
    let fd = reader.fileDescriptor
    guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw Self.unavailable }
    let pid = try spawn(command, output: output.fileHandleForWriting.fileDescriptor)
    // Keep the group leader unreaped until cleanup to prevent PID reuse.
    var finished = false
    defer {
      kill(-pid, SIGKILL)
      while waitpid(pid, nil, 0) == -1 && errno == EINTR {}
      try? reader.close()
    }
    try output.fileHandleForWriting.close()
    let deadline = ContinuousClock.now + limit
    var bytes = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    var status = siginfo_t()
    while true {
      try Task.checkCancellation()
      guard ContinuousClock.now < deadline else {
        return Result(success: false, output: "Bash timed out. Try a smaller computation.")
      }
      let n = Darwin.read(fd, &buffer, buffer.count)
      if n > 0 {
        bytes.append(contentsOf: buffer.prefix(n))
        if bytes.count > 24000 {
          return Result(
            success: false,
            output: String(decoding: bytes.prefix(24000), as: UTF8.self)
              + "\nOutput exceeded 24 KB. Filter the results.")
        }
        continue
      }
      if n < 0 && errno != EAGAIN && errno != EINTR { throw Self.unavailable }
      if finished { break }
      let value = waitid(P_PID, id_t(pid), &status, WNOHANG | WEXITED | WNOWAIT)
      if value == 0 && status.si_pid == pid {
        finished = true
        continue
      }
      if value < 0 && errno != EINTR { throw Self.unavailable }
      try await Task.sleep(for: .milliseconds(20))
    }
    let normal = status.si_code == CLD_EXITED
    let label = (normal ? "Exit " : "Signal ") + String(status.si_status)
    let note =
      omitted == 0 ? "" : "Course text limit reached. Use read_page for missing documents.\n"
    return Result(
      success: normal && status.si_status == 0,
      output: note + label + "\n" + String(decoding: bytes, as: UTF8.self))
  }
}
