import Cards
import Foundation
import Testing
import Together

@testable import Vault

struct VaultTests {
  private let folder: URL
  private var file: URL { folder.appending(path: "vault.sqlite") }

  init() throws {
    folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  @Test func whatIsPutInComesBackTheSame() throws {
    var (book, catalog) = (Book(me: "a"), Catalog(me: "a"))
    book.set("1", [.name: .text("a'b\0\"か\u{3099}"), Slot("額"): .money(100, currency: "JPY")])
    book.set("2", [.name: .text(""), .home: .card("1")])
    book.set("2", [.name: nil])
    book.remove("1")
    catalog.set(CardLabel(id: "額", name: "金額", kind: .money))
    let shelves: [Vault.Shelf: [Vault.Record]] = Dictionary(
      uniqueKeysWithValues: Vault.Shelf.allCases.map {
        ($0, [.init(id: "z", body: "{}"), .init(id: "a", body: $0.rawValue)])
      })
    #expect(try Vault(at: file).contents() == nil)
    try Vault(at: file).replace(with: .init(book: book, catalog: catalog, shelves: shelves))
    let now = try #require(try Vault(at: file).contents())
    #expect(now.book == book && now.catalog == catalog && now.shelves == shelves)
  }
  @Test func onlyWhatChangedIsWrittenAndItIsAsIfAllWere() throws {
    let vault = try Vault(at: file)
    var (book, catalog) = (Book(me: "a"), Catalog(me: "a"))
    try vault.replace(with: .init(book: book, catalog: catalog))
    for round in 0..<20 {
      let cards = book.set("\(round % 7)", [.name: .text("\(round)"), Slot("x"): .flag(true)])
      let listed = catalog.set(CardLabel(id: "l", name: "\(round)", kind: .text))
      try vault.write(cards + book.set("0", [Slot("x"): nil]), in: book, listed, in: catalog)
    }
    // One that comes late has no say.
    let late = Change(
      item: "1", fields: ["name": "text|x"], stamp: .init(count: 1, by: "0"), at: .now)
    book.take(late)
    try vault.write([late], in: book)
    let now = try #require(try Vault(at: file).contents())
    #expect(now.book == book && now.catalog == catalog)
  }
  @Test func aShelfIsKeptInOrder() throws {
    let vault = try Vault(at: file)
    try vault.replace(with: .init(book: Book(), catalog: Catalog()))
    try vault.write([.init(id: "b", body: "1"), .init(id: "a", body: "2")], on: .memory)
    try vault.write([.init(id: "a", body: "3"), .init(id: "c", body: "4")], on: .memory)
    #expect(
      try vault.contents()?.shelves[.memory]
        == [.init(id: "a", body: "3"), .init(id: "c", body: "4")])
  }
  @Test func whatFailsHalfwayChangesNothing() throws {
    let vault = try Vault(at: file)
    let old = [Vault.Record(id: "a", body: "1")]
    try vault.replace(with: .init(book: Book(), catalog: Catalog(), shelves: [.day: old]))
    #expect(throws: VaultError.self) {
      try vault.write([.init(id: "b", body: "2"), .init(id: "b", body: "3")], on: .day)
    }
    #expect(try vault.contents()?.shelves[.day] == old)
  }
  @Test func oneOfANewerVersionIsNotTouched() throws {
    try Database(file.path()).run("PRAGMA user_version = 99")
    #expect { try Vault(at: file) } throws: { ($0 as? VaultError)?.kind == .newer }
  }
  @Test func whatIsNoDatabaseIsSaidToBeBroken() throws {
    try Data(repeating: 0x7b, count: 5000).write(to: file)
    #expect { try Vault(at: file) } throws: { ($0 as? VaultError)?.kind == .broken }
  }
  /// The form of the file, which every later version has to read.
  @Test func theFormIsAsBefore() throws {
    _ = try Vault(at: file)
    let database = try Database(file.path())
    let tables = try database.run(
      "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
    #expect(
      tables.compactMap { $0.first?.text }
        == ["call", "day", "deed", "form", "memory", "place", "pocket", "reading", "side", "word"])
    #expect(try database.run("PRAGMA user_version") == [[.whole(2)]])
  }
  @Test func whatAnOlderVersionWroteIsStillThere() throws {
    let old = [Vault.Record(id: "a", body: "1")]
    try Vault(at: file).replace(
      with: .init(book: Book(), catalog: Catalog(), shelves: [.memory: old]))
    let database = try Database(file.path())
    try database.run("DROP TABLE form")
    try database.run("PRAGMA user_version = 1")
    let shelves = try Vault(at: file).contents()?.shelves
    #expect(shelves?[.memory] == old && shelves?[.form] == [])
  }

  /// Prints how long thousands of cards take. The limits are wide, for a busy machine.
  @Test func thousandsOfCardsAreQuick() throws {
    let clock = ContinuousClock()
    var (book, catalog) = (Book(me: "a"), Catalog(me: "a"))
    for name in ["額", "日", "店", "人", "品目"] {
      catalog.set(CardLabel(id: name, name: name, kind: .text))
    }
    for pocket in 0..<50 { book.set("p\(pocket)", [.name: .text("ポケット\(pocket)")]) }
    for card in 0..<5000 {
      var values: [Slot: Cards.Value?] = [
        .name: .text("会計\(card)"), .home: .card("p\(card % 50)"),
        Slot("額"): .money(Decimal(card), currency: "JPY"), Slot("日"): .day("2026-12-28"),
        Slot("店"): .text("店\(card % 90)"), Slot("人", "p"): .person("p"),
      ]
      for row in 0..<5 {
        for column in ["品名", "値段", "付ける人"] {
          values[CardTable.cell("品目", row: "\(row)", column: column)] = .text("\(row)")
        }
      }
      book.set("c\(card)", values)
    }
    let vault = try Vault(at: file)
    let all = Vault.Contents(book: book, catalog: catalog)
    let replace = try clock.measure { try vault.replace(with: all) }
    var read: Vault.Contents?
    let load = try clock.measure { read = try vault.contents() }
    #expect(read?.book == book)
    let work = clock.measure { _ = book.reading() }
    let change = book.set("c7", [Slot("額"): .money(1, currency: "JPY")])
    let write = try clock.measure { try vault.write(change, in: book) }
    let size = try Data(contentsOf: file).count
    print(
      "5050 cards, 21 words each: all \(replace), read \(load), work out \(work), one \(write), \(size) bytes"
    )
    #expect(replace < .seconds(60) && load < .seconds(60) && write < .seconds(5))
  }
}
