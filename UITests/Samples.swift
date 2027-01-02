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
    try text.replacingOccurrences(of: old, with: begun(at: "00:05")).write(
      to: books, atomically: true, encoding: .utf8)
    return folder
  }
  /// The first day of this month, which is never still to come.
  static func begun(at time: String) -> String {
    let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: .now)
    return String(format: "%04d-%02d-01T", now.year ?? 0, now.month ?? 0) + time
  }
}
