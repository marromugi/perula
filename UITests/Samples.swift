import XCTest

/// What the build before left on the iPhone.
@MainActor enum Samples {
  /// The record of money is moved to this month, as only what was spent in this month is summed up.
  @discardableResult static func copy(to folder: URL) throws -> URL {
    let files = try XCTUnwrap(
      Bundle(for: HomeTests.self).url(forResource: "Files", withExtension: nil))
    try FileManager.default.copyItem(at: files, to: folder)
    let books = folder.appending(path: "notebooks.json"), old = "2026-12-20T18:05"
    let text = try String(contentsOf: books, encoding: .utf8)
    XCTAssertTrue(text.contains(old))
    let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: .now)
    let first = String(format: "%04d-%02d-01T00:05", now.year ?? 0, now.month ?? 0)
    try text.replacingOccurrences(of: old, with: first).write(
      to: books, atomically: true, encoding: .utf8)
    return folder
  }
}
