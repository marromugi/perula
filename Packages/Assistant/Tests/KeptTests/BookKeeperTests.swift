import Foundation
import Testing

@testable import Kept

final class BookKeeperTests {
  private let folder = URL.temporaryDirectory.appending(path: "BookKeeperTests-\(UUID())")
  private var keeper: BookKeeper { BookKeeper(folder: folder) }

  init() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  deinit { try? FileManager.default.removeItem(at: folder) }

  private func file(_ name: String) -> URL { folder.appending(path: "\(name).json") }
  private func putStoredFiles() throws {
    for name in BookKeeper.names {
      let from = try #require(
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Files"))
      try FileManager.default.copyItem(at: from, to: file(name))
    }
  }
  private func files() throws -> [String: Data] {
    let all = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    return try Dictionary(
      uniqueKeysWithValues: all.map { ($0.lastPathComponent, try Data(contentsOf: $0)) })
  }

  @Test func theBookSaysWhatTheFilesSay() async throws {
    try putStoredFiles()
    let before = try files()
    let found = try await keeper.keepUp()
    #expect(found.differences == [:] && found.cards > 5)
    var after = try files()
    #expect(after.removeValue(forKey: "book.json") != nil)
    #expect(after == before)
  }
  @Test func aChangeIsAddedToTheBookThatIsThere() async throws {
    try putStoredFiles()
    _ = try await keeper.keepUp()
    let me = try JSONDecoder().decode(Carried.self, from: Data(contentsOf: file("book"))).book.me
    var items = try JSONDecoder().decode([KeptItem].self, from: Data(contentsOf: file("kept")))
    items[0].note = "書き足した"
    try JSONEncoder().encode(items).write(to: file("kept"))
    #expect(try await keeper.keepUp().differences == [:])
    let now = try JSONDecoder().decode(Carried.self, from: Data(contentsOf: file("book")))
    #expect(now.book.me == me && now.files().items == items)
  }
  @Test func itIsMadeOfEveryFileTheCardsAreIn() {
    #expect(BookKeeper.names == ["kept", "projects", "notebooks", "arrivals", "places"])
  }
  @Test func aBookThatSaysTheSameIsNotWrittenAgain() async throws {
    try putStoredFiles()
    _ = try await keeper.keepUp()
    let long = Date(timeIntervalSinceReferenceDate: 0)
    try FileManager.default.setAttributes(
      [.modificationDate: long], ofItemAtPath: file("book").path)
    _ = try await keeper.keepUp()
    let now = try FileManager.default.attributesOfItem(atPath: file("book").path)
    #expect(now[.modificationDate] as? Date == long)
  }
  /// The app moves a file it can't read away.
  @Test(arguments: BookKeeper.names.sorted())
  func aFileThatWasMovedAwayTakesNothingOutOfTheBook(_ name: String) async throws {
    try putStoredFiles()
    _ = try await keeper.keepUp()
    try FileManager.default.moveItem(at: file(name), to: file("\(name)-unread-1"))
    let before = try files()
    await #expect(throws: BookKeeper.IsMissing.self) { try await keeper.keepUp() }
    #expect(try files() == before)
  }
  /// A folder stands in for a file that is there and gives nothing, as while the iPhone is locked.
  @Test(arguments: BookKeeper.names.sorted() + ["book"])
  func aFileThatGivesNothingIsNotTakenForNone(_ name: String) async throws {
    if name != "book" {
      try putStoredFiles()
      try FileManager.default.removeItem(at: file(name))
    }
    try FileManager.default.createDirectory(at: file(name), withIntermediateDirectories: true)
    await #expect(throws: CocoaError.self) { try await keeper.keepUp() }
    #expect(name == "book" || !FileManager.default.fileExists(atPath: file("book").path))
  }
  @Test func nothingKeptIsNothingToTell() async throws {
    #expect(try await keeper.keepUp() == .init(cards: 0, differences: [:]))
  }
  @Test func aBrokenBookIsMadeAnew() async throws {
    try putStoredFiles()
    try Data("{".utf8).write(to: file("book"))
    #expect(try await keeper.keepUp().differences == [:])
    #expect(try await keeper.keepUp().differences == [:])
  }
  @Test(arguments: BookKeeper.names.sorted())
  func aFileThatCannotBeReadChangesNothing(_ name: String) async throws {
    try putStoredFiles()
    _ = try await keeper.keepUp()
    try Data("{".utf8).write(to: file(name))
    let before = try files()
    await #expect(throws: (any Error).self) { try await keeper.keepUp() }
    #expect(try files() == before)
  }
}
