import AppKit
import PDFKit
import Testing

@testable import LumaCore

private func temporaryCourse() throws -> URL {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
  return root
}

// Raster pages force the same OCR and visual path as a scanned lecture.
@MainActor private func lecture(_ folder: URL) throws {
  let pdf = PDFDocument()
  for (title, rule) in [
    ("Kestrel score, old rule", "K = 4x + y"),
    ("Kestrel score, revised rule", "K = 7x - 2y + 13"),
  ] {
    let image = NSImage(size: NSSize(width: 850, height: 460), flipped: false) { rect in
      NSColor.white.setFill()
      rect.fill()
      for (value, y) in [(title, 300), (rule, 140)] {
        (value as NSString).draw(
          at: NSPoint(x: 55, y: y),
          withAttributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black])
      }
      return true
    }
    let page = try #require(PDFPage(image: image))
    pdf.insert(page, at: pdf.pageCount)
  }
  try #require(pdf.write(to: folder.appendingPathComponent("Rules.pdf")))
}

@Test func arithmeticIsBounded() {
  #expect(Arithmetic.evaluate("7*5 - 2*4 +13") == 40)
  #expect(Arithmetic.evaluate("2^3^2") == 512)
  #expect(Arithmetic.evaluate("-2^2 + (-3.5)*2") == -11)
  for value in [
    "1/0", "0^-1", "2+2)", "2+(", "1..0", "a()", "3 4", "2^99999",
    String(repeating: "-", count: 240),
  ] {
    #expect(Arithmetic.evaluate(value) == nil)
  }
}

@Test func courseBoundary() async throws {
  let course = try temporaryCourse()
  let other = try temporaryCourse()
  defer { for dir in [course, other] { try? FileManager.default.removeItem(at: dir) } }
  let note = other.appendingPathComponent("other.txt")
  try "unrelated".write(to: note, atomically: true, encoding: .utf8)
  try FileManager.default.createSymbolicLink(
    at: course.appendingPathComponent("escape.txt"), withDestinationURL: note)
  try FileManager.default.createSymbolicLink(
    at: course.appendingPathComponent("dir"), withDestinationURL: other)
  try "unrelated".write(
    to: course.appendingPathComponent(".hidden.md"), atomically: true, encoding: .utf8)
  try "The spectral theorem for real matrices.".write(
    to: course.appendingPathComponent("Algebra.md"), atomically: true, encoding: .utf8)
  let selected = course.appendingPathComponent("dir/other.txt")
  let imported = try await LectureLibrary().load(files: [selected])
  #expect(imported.documents == 1)
  await #expect(throws: AssistantError.self) {
    try await LectureLibrary().load(files: [course.appendingPathComponent("escape.txt")])
  }
  let lib = LectureLibrary()
  let summary = try await lib.load(course)
  #expect(summary.documents == 1 && summary.pages == 1)
  #expect(try await lib.search("unrelated").isEmpty)
  #expect(try await lib.search("spectr").count == 1)
  #expect(try await lib.search("**'()").isEmpty)
  await #expect(throws: AssistantError.self) { try await lib.read("../other.txt", page: 1) }
  await #expect(throws: AssistantError.self) { try await lib.read("D1", page: 0) }
  let tools = StudyTools(library: lib) { _ in }
  let input = Data(
    #"{"threadId":"t","turnId":"a","callId":"c","tool":"read_page","arguments":{"document":"D1","page":1}}"#
      .utf8)
  #expect(try await !tools.execute(input, thread: "t", turn: "b").success)
  #expect(try await tools.execute(input, thread: "t", turn: "a").success)
  #expect(try await !tools.execute(input, thread: "t", turn: "a").success)
  #expect(await tools.hasEvidence())
}

@Test @MainActor func scannedCourse() async throws {
  let course = try temporaryCourse()
  defer { try? FileManager.default.removeItem(at: course) }
  try lecture(course)
  let lib = LectureLibrary()
  let summary = try await lib.load(course)
  #expect(summary.scans == 2)
  #expect(try await lib.search("revised").first?.0.page == 2)
  let page = try await lib.read("D1", page: 2)
  let data = try #require(page.image)
  let image = try #require(NSBitmapImageRep(data: data))
  #expect(image.pixelsWide == 1750)
  // The first glyph starts at x=55 on an 850-point sheet. A centered,
  // unscaled rendering would leave this entire region blank.
  let leadingInk = stride(from: 90, to: 240, by: 4).contains { x in
    stride(from: 110, to: 810, by: 4).contains { y in
      (image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.5
    }
  }
  #expect(leadingInk)
  #expect(page.source.key == "D1:2")
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LUMA_CHECK_COURSE"] == "1"))
@MainActor func liveCourse() async throws {
  let course = try temporaryCourse()
  defer { try? FileManager.default.removeItem(at: course) }
  try lecture(course)
  let lib = LectureLibrary()
  _ = try await lib.load(course)
  var opened = [Int]()
  var ranBash = false
  var searched = false
  let study = StudyTools(library: lib) { event in
    if case .opened(let page) = event { opened.append(page.page) }
    if case .action(let label) = event, label.hasPrefix("Ran Bash · Python 3") { ranBash = true }
  }
  let session = CodexSession(
    prompt: "Solve from course evidence.", model: "gpt-6.3-astra", webSearch: true, study: study)
  defer { session.cancel() }
  #expect(session.webSearch)
  var answer = ""
  try await session.answer(
    .text(
      "Use the revised Kestrel rule in the lecture for x=5 and y=4. Give the result and the page marker. Verify your result by actually running python3 via run_bash. Separately use web search for RFC 9110 at rfc-editor.org and cite its title and an HTTPS link."
    ), effort: .high, onSearch: { searched = true }
  ) { answer += $0 }
  #expect(opened.contains(2))
  #expect(ranBash && searched)
  #expect(answer.contains("HTTP Semantics") && answer.contains("https://www.rfc-editor.org/"))
  #expect(answer.contains("40"))
  #expect(answer.contains("[D1:2]"))
  answer = ""
  try await session.answer(.text("Now set x=6, same y. Give the answer."), effort: .high) {
    answer += $0
  }
  #expect(answer.contains("47"))
}
