import AppKit
import PDFKit
import Testing

@testable import SlipglassCore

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

@Test func multiFolderCacheDeduplicationAndManifest() async throws {
  let root = try temporaryCourse()
  defer { try? FileManager.default.removeItem(at: root) }
  let mathParent = root.appendingPathComponent("Math", isDirectory: true)
  let physParent = root.appendingPathComponent("Physics", isDirectory: true)
  let mathLectures = mathParent.appendingPathComponent("Lectures", isDirectory: true)
  let physLectures = physParent.appendingPathComponent("Lectures", isDirectory: true)
  let nestedSub = mathLectures.appendingPathComponent("Nested", isDirectory: true)
  for dir in [mathLectures, physLectures, nestedSub] {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  }
  try "Eigenvalue theorem alpha = 17".write(
    to: mathLectures.appendingPathComponent("Matrix.md"), atomically: true, encoding: .utf8)
  try "Nested note gamma = 5".write(
    to: nestedSub.appendingPathComponent("Sub.txt"), atomically: true, encoding: .utf8)
  try "Momentum law beta = 25".write(
    to: physLectures.appendingPathComponent("Mechanics.md"), atomically: true, encoding: .utf8)

  let labels = LectureLibrary.disambiguatedLabels(for: [mathLectures, physLectures])
  #expect(labels == ["Math / Lectures", "Physics / Lectures"])

  let sources = [
    CourseFolderSource(id: "f1", label: labels[0], url: mathLectures),
    CourseFolderSource(id: "f2", label: labels[1], url: physLectures),
    // Nested folder overlapping f1 must not duplicate Sub.txt.
    CourseFolderSource(id: "f3", label: "Nested", url: nestedSub),
  ]

  let cache = CourseLibraryCache()
  // Ad-hoc load with storeInCache: false must not retain bytes in the shared cache.
  let adHoc = try await cache.load(folders: sources, storeInCache: false)
  #expect(adHoc.summary.documents == 3)
  #expect(await cache.cachedByteCount() == 0)

  let first = try await cache.load(folders: sources)
  #expect(first.summary.documents == 3)
  #expect(first.summary.folders.count == 3)
  #expect(await cache.cachedByteCount() > 0)
  // Nested folder whose files were already indexed by its parent must not report an error.
  let nestedStat = try #require(first.summary.folders.first(where: { $0.id == "f3" }))
  #expect(nestedStat.documents == 0 && nestedStat.deduplicated == 1 && nestedStat.error == nil)

  // Second load with unchanged files must hit cache and return exact same LectureLibrary instance.
  let second = try await cache.load(folders: sources)
  #expect(first.library === second.library)

  // Search spans both folders and carries folder labels.
  let mathHits = try await first.library.search("Eigenvalue")
  let physHits = try await first.library.search("Momentum")
  #expect(mathHits.first?.0.folder == "Math / Lectures")
  #expect(physHits.first?.0.folder == "Physics / Lectures")
  let cat = await first.library.catalog()
  #expect(cat.contains("Math / Lectures") && cat.contains("Physics / Lectures"))

  // ResearchShell exposes manifest.json and D*.txt across all folders so Python can act across them.
  let shell = try await ResearchShell(library: first.library)
  let script = #"""
    python3 - <<'PY'
    import json, re
    manifest = json.load(open("../course/manifest.json"))
    vals = {}
    for item in manifest:
      txt = open("../course/" + item["id"] + ".txt").read()
      for k, v in re.findall(r"(alpha|beta|gamma) = (\d+)", txt):
        vals[k] = (item["folder"], int(v))
    print(vals["alpha"][1] + vals["beta"][1] + vals["gamma"][1], len(manifest))
    PY
    """#
  let out = try await shell.run(script)
  #expect(out.success && out.output == "Exit 0\n47 3\n")

  // Modifying a file invalidates the fingerprint and returns a fresh LectureLibrary.
  try await Task.sleep(for: .milliseconds(20))
  try "Momentum law beta = 100".write(
    to: physLectures.appendingPathComponent("Mechanics.md"), atomically: true, encoding: .utf8)
  let third = try await cache.load(folders: sources)
  #expect(third.library !== first.library)
  let updatedHits = try await third.library.search("100")
  #expect(updatedHits.first?.0.folder == "Physics / Lectures")
}

@Test func deduplicationBudgetAndPartialCacheIsolation() async throws {
  let root = try temporaryCourse()
  defer { try? FileManager.default.removeItem(at: root) }
  let parent = root.appendingPathComponent("Course", isDirectory: true)
  let child = parent.appendingPathComponent("Sub", isDirectory: true)
  let sibling = root.appendingPathComponent("Sibling", isDirectory: true)
  for dir in [parent, child, sibling] {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  }

  // Child has two 60 KB files (120 KB total). Parent adds a 40 KB file.
  // Under a 256 KB budget (136 KB left after child), parent's duplicates must not consume budget.
  let dup1 = String(repeating: "a", count: 60_000)
  let dup2 = String(repeating: "b", count: 60_000)
  let uniqueParent = "ParentOnlyMarker " + String(repeating: "c", count: 39_983)
  try dup1.write(to: child.appendingPathComponent("Dup1.txt"), atomically: true, encoding: .utf8)
  try dup2.write(to: child.appendingPathComponent("Dup2.txt"), atomically: true, encoding: .utf8)
  try uniqueParent.write(
    to: parent.appendingPathComponent("Unique.txt"), atomically: true, encoding: .utf8)
  try "SiblingMarker".write(
    to: sibling.appendingPathComponent("Sib.txt"), atomically: true, encoding: .utf8)

  let cache = CourseLibraryCache()
  let childSource = CourseFolderSource(id: "child", label: "Sub", url: child)
  let parentSource = CourseFolderSource(id: "parent", label: "Course", url: parent)
  let siblingSource = CourseFolderSource(id: "sibling", label: "Sibling", url: sibling)

  let loaded = try await cache.load(folders: [childSource, parentSource], maxBytes: 256_000)
  #expect(loaded.summary.documents == 3)
  let parentStat = try #require(loaded.summary.folders.first(where: { $0.id == "parent" }))
  #expect(parentStat.documents == 1)
  #expect(parentStat.deduplicated == 2)
  #expect(parentStat.skipped == 0)
  #expect(parentStat.error == nil)
  #expect(try await loaded.library.search("ParentOnlyMarker").count == 1)

  // Deduped parent parse must NOT pollute folderCache; standalone load of parent sees all 3 files.
  #expect(await cache.cachedByteCount() == 120_000)
  let standaloneParent = try await cache.load(folders: [parentSource])
  #expect(standaloneParent.summary.documents == 3)

  // Skipped file due to budget must NOT be recorded in seenIdentities and cause a false duplicate.
  let tightLib = LectureLibrary()
  let tightSummary = try await tightLib.load(
    folders: [
      CourseFolderSource(id: "p", label: "Course", url: parent),
      CourseFolderSource(id: "c", label: "Sub", url: child),
    ],
    maxBytes: 70_000
  )
  // Lexicographically Sub/Dup1.txt (60 KB) fits; Sub/Dup2.txt (60 KB) and Unique.txt (40 KB) exceed 10 KB left.
  #expect(tightSummary.documents == 1)
  let tightChild = try #require(tightSummary.folders.first(where: { $0.id == "c" }))
  #expect(tightChild.documents == 0)
  #expect(tightChild.deduplicated == 1)
  #expect(tightChild.skipped == 1)

  // Non-overlapping second folder under normal budget IS cached in folderCache.
  let cleanCache = CourseLibraryCache()
  _ = try await cleanCache.load(folders: [childSource, siblingSource])
  #expect(await cleanCache.cachedByteCount() == 120_000 + "SiblingMarker".utf8.count)

  // Budget-exhausted cached folder must NOT be reused for non-canonical loads where later smaller
  // files can fit (4x60 KB + Sub/E 40 KB + Z 30 KB under 256 KB budget).
  let exhaustedRoot = try temporaryCourse()
  defer { try? FileManager.default.removeItem(at: exhaustedRoot) }
  let exParent = exhaustedRoot.appendingPathComponent("Parent", isDirectory: true)
  let exSub = exParent.appendingPathComponent("Sub", isDirectory: true)
  try FileManager.default.createDirectory(at: exSub, withIntermediateDirectories: true)
  for name in ["A.txt", "B.txt", "C.txt", "D.txt"] {
    try String(repeating: "x", count: 60_000).write(
      to: exParent.appendingPathComponent(name), atomically: true, encoding: .utf8)
  }
  try ("SubEMarker " + String(repeating: "e", count: 39_989)).write(
    to: exSub.appendingPathComponent("E.txt"), atomically: true, encoding: .utf8)
  try ("TailZMarker " + String(repeating: "z", count: 29_988)).write(
    to: exParent.appendingPathComponent("Z.txt"), atomically: true, encoding: .utf8)

  let exCache = CourseLibraryCache(maxCacheBytes: 256_000)
  let exParentSrc = CourseFolderSource(id: "ep", label: "Parent", url: exParent)
  let exSubSrc = CourseFolderSource(id: "es", label: "Sub", url: exSub)
  // Pre-index parent standalone -> caches A, B, C, D (240 KB) with budgetExhausted == true.
  let pre = try await exCache.load(folders: [exParentSrc])
  #expect(pre.summary.documents == 4 && pre.summary.skipped == 2)
  // Ad-hoc load of [Sub, Parent] must bypass the exhausted parent cache and include Z (5 docs total).
  let combined = try await exCache.load(folders: [exSubSrc, exParentSrc], storeInCache: false)
  #expect(combined.summary.documents == 5)
  #expect(try await combined.library.search("TailZMarker").count == 1)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SLIPGLASS_CHECK_COURSE"] == "1"))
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
