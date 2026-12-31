import Foundation
import PDFKit
import SQLite3
import Vision

public struct LecturePage: Codable, Sendable, Equatable {
  public let document: String
  public let title: String
  public let page: Int
  public var key: String { "\(document):\(page)" }
}

public struct LecturePreview: Sendable {
  public let source: LecturePage
  public let text: String
  public let image: Data?
}

public struct LibrarySummary: Sendable {
  public var documents = 0
  public var pages = 0
  public var skipped = 0
  public var scans = 0
}

// One immutable snapshot of the chosen course. Tools address documents by ID.
// No filenames from model input ever reach the filesystem.
public actor LectureLibrary {
  private struct Document {
    let title: String
    let pdf: PDFDocument?
    let pages: [String]
  }
  private var documents = [String: Document]()
  private var index: PageIndex?
  private var summary = LibrarySummary()
  private var reading = false
  private let unavailable = AssistantError("That page is unavailable.")

  public init() {}

  public func load(_ folder: URL) throws -> LibrarySummary {
    guard !reading, index == nil else { throw AssistantError("Choose the folder again.") }
    reading = true
    defer { reading = false }
    guard folder.isFileURL, let canonical = realpath(folder.path, nil) else {
      throw AssistantError("The course folder is unavailable.")
    }
    defer { free(canonical) }
    let root = URL(fileURLWithPath: String(cString: canonical), isDirectory: true)
    let prefix = root.path + "/"
    guard root.isFileURL, root.path != "/",
      let files = FileManager.default.enumerator(
        at: root,
        includingPropertiesForKeys: [
          .isSymbolicLinkKey, .isRegularFileKey, .isAliasFileKey, .isPackageKey,
        ], options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true })
    else { throw AssistantError("Select a readable course folder.") }
    return try build(files, prefix: prefix)
  }

  public func load(files: [URL]) throws -> LibrarySummary {
    guard index == nil, !reading, !files.isEmpty, files.count <= 160,
      files.allSatisfy({ $0.isFileURL })
    else { throw AssistantError("Select up to 160 local files.") }
    return try build(files.map(Self.selectedFile), prefix: nil)
  }

  // Resolve the explicitly chosen parent once. Never follow the leaf or links
  // discovered while walking a folder.
  private static func selectedFile(_ url: URL) -> URL {
    guard url.isFileURL, let parent = realpath(url.deletingLastPathComponent().path, nil)
    else { return url }
    defer { free(parent) }
    return URL(fileURLWithPath: String(cString: parent), isDirectory: true)
      .appendingPathComponent(url.lastPathComponent, isDirectory: false)
  }

  private func build<S: Sequence>(_ files: S, prefix: String?) throws -> LibrarySummary {
    let index = try PageIndex()
    var remaining = 192 * 1024 * 1024
    var scanned = 0
    for case let url as URL in files {
      try Task.checkCancellation()
      scanned += 1
      if scanned > 12000 || summary.documents >= 160 || summary.pages >= 4000 {
        summary.skipped += 1
        break
      }
      let ext = url.pathExtension.lowercased()
      guard ["txt", "md", "markdown", "pdf"].contains(ext) else { continue }
      guard prefix.map({ url.path.hasPrefix($0) }) ?? true,
        let keys = try? url.resourceValues(forKeys: [
          .isRegularFileKey, .isAliasFileKey, .isSymbolicLinkKey, .isPackageKey,
        ]), keys.isRegularFile == true, keys.isSymbolicLink != true, keys.isAliasFile != true,
        keys.isPackage != true, let bytes = Self.read(url, budget: remaining)
      else {
        summary.skipped += 1
        continue
      }
      let pdf: PDFDocument?
      var texts = [String]()
      if ext == "pdf" {
        guard let file = PDFDocument(data: bytes), !file.isLocked, file.pageCount > 0,
          file.pageCount <= 4000 - summary.pages
        else {
          summary.skipped += 1
          continue
        }
        pdf = file
        for number in 0..<file.pageCount {
          try Task.checkCancellation()
          let text = autoreleasepool {
            String((file.page(at: number)?.string ?? "").prefix(16000))
          }
          texts.append(text)
        }
      } else {
        guard bytes.count <= 4_000_000, let text = String(data: bytes, encoding: .utf8),
          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
          summary.skipped += 1
          continue
        }
        pdf = nil
        var rest = text[...]
        while !rest.isEmpty {
          let page = rest.prefix(4500)
          texts.append(String(page))
          rest = rest.dropFirst(page.count)
        }
        guard texts.count <= 4000 - summary.pages else {
          summary.skipped += 1
          continue
        }
      }
      let id = "D\(summary.documents + 1)"
      let title = String(url.lastPathComponent.prefix(160))
      for number in texts.indices {
        try Task.checkCancellation()
        if let pdf, texts[number].trimmingCharacters(in: .whitespacesAndNewlines).count < 12 {
          summary.scans += 1
          // Limit up-front OCR. The visual tools can still inspect any page.
          if summary.scans <= 32, let page = pdf.page(at: number) {
            let recognized = autoreleasepool { Self.recognize(page) }
            if !recognized.isEmpty { texts[number] = recognized }
          }
        }
        try index.insert(document: id, page: number + 1, text: title + " " + texts[number])
      }
      remaining -= bytes.count
      documents[id] = Document(title: title, pdf: pdf, pages: texts)
      summary.documents += 1
      summary.pages += texts.count
    }
    guard summary.documents > 0 else {
      throw AssistantError("No readable PDF, Markdown or text files found.")
    }
    self.index = index
    return summary
  }

  public static func importImages(_ files: [URL]) async throws -> [Data] {
    guard files.count <= 8 else { throw AssistantError("Choose up to eight images.") }
    return try files.map { url in
      try Task.checkCancellation()
      guard url.isFileURL, let data = read(selectedFile(url), budget: 32 * 1024 * 1024) else {
        throw AssistantError("Could not read the selected image.")
      }
      return try normalizedImage(data)
    }
  }

  public static func pastedImages(_ items: [Data]) async throws -> [Data] {
    guard !items.isEmpty, items.count <= 8 else {
      throw AssistantError("Paste up to eight images.")
    }
    var result = [Data]()
    for data in items {
      try Task.checkCancellation()
      result.append(try normalizedImage(data))
      try Question.validateImages(result)
    }
    return result
  }

  private static func normalizedImage(_ data: Data) throws -> Data {
    guard data.count <= 32 * 1024 * 1024,
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 2048,
        ] as CFDictionary)
    else { throw AssistantError("Could not read the selected image.") }
    let bytes = NSMutableData()
    guard let output = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)
    else { throw AssistantError("Could not convert the image.") }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else {
      throw AssistantError("Image conversion failed.")
    }
    return bytes as Data
  }

  private static func read(_ url: URL, budget: Int) -> Data? {
    // Reject symlinks in any component, FIFOs and hard links, even after enumeration.
    let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
    guard fd >= 0 else { return nil }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1,
      info.st_size > 0, info.st_size <= min(budget, 64 * 1024 * 1024),
      let data = try? handle.read(upToCount: Int(info.st_size)), data.count == info.st_size
    else { return nil }
    return data
  }

  private static func bitmap(_ page: PDFPage, edge: CGFloat) -> CGImage? {
    guard let ref = page.pageRef else { return nil }
    var rect = page.bounds(for: .cropBox)
    guard rect.width.isFinite, rect.height.isFinite, min(rect.width, rect.height) > 0 else {
      return nil
    }
    if abs(ref.rotationAngle) % 180 == 90 {
      rect.size = CGSize(width: rect.height, height: rect.width)
    }
    let scale = edge / max(rect.width, rect.height)
    guard scale.isFinite, scale > 0 else { return nil }
    let pageRect = CGRect(origin: .zero, size: rect.size)
    rect = CGRect(
      origin: .zero,
      size: CGSize(
        width: (rect.width * scale).rounded(),
        height: (rect.height * scale).rounded()))
    guard rect.width >= 1, rect.height >= 1, rect.width <= edge, rect.height <= edge,
      let context = CGContext(
        data: nil, width: Int(rect.width), height: Int(rect.height),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(rect)
    // CGPDFPage centers small pages without upscaling. Apply the scale to
    // the context so text fills the raster at OCR and reading resolutions.
    context.scaleBy(x: scale, y: scale)
    context.concatenate(
      ref.getDrawingTransform(.cropBox, rect: pageRect, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(ref)
    return context.makeImage()
  }

  private static func recognize(_ page: PDFPage) -> String {
    guard let image = bitmap(page, edge: 1400) else { return "" }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Automatic language detection can stall on sparse scanned formulas.
    let supported = (try? request.supportedRecognitionLanguages()) ?? []
    let languages = ["en-US", "uk-UA", "ru-RU"].filter(supported.contains)
    if !languages.isEmpty { request.recognitionLanguages = languages }
    request.usesLanguageCorrection = false
    do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { return "" }
    return String(
      (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        .joined(separator: " ").prefix(16000))
  }

  // The same page boundaries and document IDs as read_page. File names are
  // generated locally and the destination is new, before Bash can access it.
  func writeTextSnapshot(to directory: URL) throws -> Int {
    var omitted = 0
    var remaining = 64 * 1024 * 1024
    for number in 1..<(documents.count + 1) {
      let id = "D\(number)"
      guard let document = documents[id] else { continue }
      try Task.checkCancellation()
      let data = Data(document.pages.joined(separator: "\u{c}").utf8)
      guard data.count <= remaining else {
        omitted += 1
        continue
      }
      remaining -= data.count
      try data.write(to: directory.appendingPathComponent(id + ".txt"), options: .withoutOverwriting)
    }
    return omitted
  }

  public func catalog() -> String {
    let items = documents.keys.sorted().compactMap { id -> String? in
      guard let doc = documents[id] else { return nil }
      return "\(id) · \(doc.title) · \(doc.pages.count) pages"
    }
    return
      (["\(summary.skipped) skipped or limited. Some pages may require visual inspection."] + items)
      .joined(separator: "\n")
  }

  public func search(_ query: String) throws -> [(LecturePage, String)] {
    guard let index else { throw unavailable }
    return try index.search(query).compactMap { id, page, snippet in
      guard let doc = documents[id] else { return nil }
      return (LecturePage(document: id, title: doc.title, page: page), snippet)
    }
  }

  public func read(_ id: String, page: Int, small: Bool = false) throws -> LecturePreview {
    try Task.checkCancellation()
    guard let doc = documents[id], page > 0, page <= doc.pages.count else { throw unavailable }
    let source = LecturePage(document: id, title: doc.title, page: page)
    var data: Data?
    if let pdf = doc.pdf {
      guard let sheet = pdf.page(at: page - 1),
        let image = Self.bitmap(sheet, edge: small ? 480 : 1750)
      else { throw unavailable }
      let bytes = NSMutableData()
      guard let output = CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil)
      else { throw unavailable }
      CGImageDestinationAddImage(
        output, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
      guard CGImageDestinationFinalize(output) else { throw unavailable }
      data = bytes as Data
    }
    return LecturePreview(source: source, text: doc.pages[page - 1], image: data)
  }
}

// SQLite is confined to LectureLibrary's executor. Nothing is written to disk.
private final class PageIndex {
  private var db: OpaquePointer?
  private let failure = AssistantError("Could not search the course index.")
  init() throws {
    guard sqlite3_open(":memory:", &db) == SQLITE_OK,
      sqlite3_exec(
        db, "CREATE VIRTUAL TABLE pages USING fts5(doc UNINDEXED, n UNINDEXED, body)",
        nil, nil, nil) == SQLITE_OK
    else { throw failure }
  }
  deinit { sqlite3_close(db) }

  private func bind(_ text: String, _ statement: OpaquePointer?, _ position: Int32) {
    sqlite3_bind_text(
      statement, position, text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
  }

  func insert(document: String, page: Int, text: String) throws {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, "INSERT INTO pages VALUES(?,?,?)", -1, &stmt, nil) == SQLITE_OK
    else { throw failure }
    defer { sqlite3_finalize(stmt) }
    bind(document, stmt, 1)
    sqlite3_bind_int(stmt, 2, Int32(page))
    bind(text, stmt, 3)
    guard sqlite3_step(stmt) == SQLITE_DONE else { throw failure }
  }

  func search(_ query: String) throws -> [(String, Int, String)] {
    let terms = query.prefix(320).split { !$0.isLetter && !$0.isNumber }.prefix(14)
    guard !terms.isEmpty else { return [] }
    let expression = terms.map { "\"" + $0 + "\"*" }.joined(separator: " OR ")
    var stmt: OpaquePointer?
    let sql =
      "SELECT doc,n,snippet(pages,2,'','','…',32) FROM pages WHERE pages MATCH ? ORDER BY rank LIMIT 8"
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw failure }
    defer { sqlite3_finalize(stmt) }
    bind(expression, stmt, 1)
    var rows = [(String, Int, String)]()
    while sqlite3_step(stmt) == SQLITE_ROW {
      guard let doc = sqlite3_column_text(stmt, 0), let snippet = sqlite3_column_text(stmt, 2)
      else { continue }
      rows.append(
        (
          String(cString: doc), Int(sqlite3_column_int(stmt, 1)),
          String(String(cString: snippet).prefix(450))
        ))
    }
    return rows
  }
}
