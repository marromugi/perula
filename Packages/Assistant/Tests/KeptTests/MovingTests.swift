import Assistant
import Cards
import Foundation
import Testing
import Vault

@testable import Kept

struct MovingTests {
  private func stored<T: Decodable>(_ name: String) throws -> T {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Files")
    return try JSONDecoder().decode(T.self, from: Data(contentsOf: #require(url)))
  }
  private func stored() throws -> KeptFiles {
    let arrivals: ArrivalsFile = try stored("arrivals")
    return KeptFiles(
      items: try stored("kept"), projects: try stored("projects"),
      notebooks: try stored("notebooks"), arrivals: arrivals.arrivals, places: try stored("places"),
      called: try stored("shelves"))
  }
  private static func group(_ item: KeptItem) -> String { item.shelf ?? "そのほか" }

  /// Moved, written into the database, read from it and made into the files again.
  private func comesBack(_ files: KeptFiles, _ note: Comment) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let vault = try Vault(at: folder.appending(path: "vault.sqlite"))
    try vault.replace(with: files.moved(me: "a", group: Self.group))
    let back = try KeptFiles(#require(try vault.contents())).evened
    let old = files.evened
    #expect(back.items == old.items, note)
    #expect(back.projects.projects == old.projects.projects, note)
    #expect(back.projects.deeds == old.projects.deeds, note)
    #expect(back.notebooks.books == old.notebooks.books, note)
    #expect(back.notebooks.entries == old.notebooks.entries, note)
    #expect(back.arrivals == old.arrivals, note)
    #expect(back.places == old.places, note)
    #expect(back.pockets == old.pockets, note)
    #expect(back.called == old.called, note)
    #expect(back.days == old.days, note)
    #expect(back.remembered == old.remembered, note)
  }

  @Test func nothingOfTheStoredFilesIsLost() async throws {
    try await comesBack(try stored(), "stored")
  }
  @Test func whateverWasKeptComesBack() async throws {
    for seed in 0..<200 as Range<UInt64> {
      var dice = Seeded(state: seed)
      try await comesBack(Self.anything(&dice), "seed \(seed)")
    }
  }
  static func anything(_ dice: inout Seeded) -> KeptFiles {
    let all = CarryingTests.anything(&dice)
    var files = KeptFiles(
      items: all.items, projects: all.projects, notebooks: all.notebooks, arrivals: all.arrivals,
      places: all.places)
    let things = all.projects.projects.map(\.id) + all.notebooks.books.map(\.id) + [UUID()]
    let pockets =
      things.map(\.uuidString) + all.items.map { PocketsFile.shelf + group($0) } + ["shelf:無い"]
    for pocket in Set(pockets).sorted() {
      files.pockets.looks[pocket] = CarryingTests.maybe(&dice) { _ in .init(hue: 3, icon: .leaf) }
      files.pockets.lays[pocket] = CarryingTests.maybe(&dice) { _ in
        .init(order: ["map", "later"], off: ["date"])
      }
      files.pockets.screens[pocket] = CarryingTests.maybe(&dice) {
        [.init(design: "{}", state: CarryingTests.maybe(&$0, CarryingTests.words))]
      }
    }
    for pocket in Set(pockets).sorted() where Bool.random(using: &dice) {
      files.pockets.laid[pocket] = [
        LaidPart(.album, .large), LaidPart(id: "1", card: "c", label: "l", part: LaidPart.value),
      ]
    }
    files.called = Bool.random(using: &dice) ? ["行きたい所": "そのほか", "欲しいもの": "買う"] : [:]
    files.projects.deeds = CarryingTests.some(&dice) {
      Deed(at: CarryingTests.date(&$0), project: things[0], words: CarryingTests.words(&$0))
    }
    files.days.pages = (0..<Int.random(in: 0..<3, using: &dice)).map {
      DayPage(
        day: "2026-12-2\($0)", title: CarryingTests.words(&dice),
        parts: [.init(heading: nil, words: "x", of: [.init(.item, things[0])])])
    }
    files.remembered.memories = CarryingTests.some(&dice) {
      .init(about: "me", text: CarryingTests.words(&$0), at: CarryingTests.date(&$0))
    }
    files.remembered.forms = CarryingTests.some(&dice) {
      .init(name: CarryingTests.words(&$0), when: CarryingTests.words(&$0), design: "{}")
    }
    return files
  }

  @Test func aPocketPointsToTheCardOfItsDay() throws {
    let project = Project(name: "旅行", day: KeptItem.day("2027-01-03")?.date)
    let now = try KeptFiles(projects: .init(projects: [project])).moved(group: Self.group).book
      .reading()
    let cards = now.cards(in: project.id.uuidString)
    #expect(cards.count == 1 && cards[0][AppLabel.day.slot] == .day("2027-01-03"))
    #expect(now.card(project.id.uuidString)?[.date] == .card(cards[0].id))
  }
  @Test func aReceiptIsOneCardWithRowsOfPeopleAndAmounts() throws {
    let files = try stored()
    let moved = try files.moved(group: Self.group)
    let (now, listed) = (moved.book.reading(), moved.catalog.reading())
    let receipt = try #require(now.card("AAAAAAAA-0000-4000-8000-000000000035"))
    let items = receipt.table(AppLabel.items.id).rows
    #expect(
      items.map { $0.cells[AppLabel.price.id]?[""] }
        == [.money(238, currency: "JPY"), .money(2242, currency: "JPY")])
    let split = receipt.table(AppLabel.split.id).rows.compactMap { $0.cells[AppLabel.who.id]?[""] }
    let people = split.compactMap {
      if case .person(let who) = $0 { listed.person(who) } else { nil }
    }
    #expect(people.map(\.name) == ["自分", "ハル"] && people.map(\.isMe) == [true, false])
    #expect(receipt["AAAAAAAA-0000-4000-8000-000000000031"] == .spot("マルヤマ"))
    guard case .text(let template)? = receipt[.template] else {
      Issue.record("No template")
      return
    }
    let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    #expect(listed.fields(of: receipt, by: template).map(\.path.label).contains(AppLabel.items.id))
    #expect(listed.marks(on: receipt, by: template, zone: zone) == [])
  }
  /// A shop is beside the thing it was read from, and nothing but pockets has anything in it.
  @Test func onlyPocketsHoldCards() throws {
    for seed in 0..<50 as Range<UInt64> {
      var dice = Seeded(state: seed)
      let now = try Self.anything(&dice).moved(group: Self.group).book.reading()
      for card in now.cards.values where card[.pocket] != .flag(true) {
        #expect(now.cards(in: card.id).isEmpty, "seed \(seed)")
      }
    }
  }
  @Test func fieldsOfOneNameInTwoNotebooksAreOneLabelAndTwoInOneAreNot() throws {
    let books = [["額", "店", "店"], ["額"], ["額"]].map { names in
      Notebook(
        name: "家計", isMoney: true,
        fields: names.map { Field(name: $0, type: $0 == "額" ? .money : .text) })
    }
    let listed = try KeptFiles(notebooks: .init(books: books)).moved(group: Self.group).catalog
      .reading()
    #expect(Set(books.map { listed.label($0.fields[0].id.uuidString)?.id }).count == 1)
    #expect(listed.labels(named: "店").filter { $0.kind == .text }.count == 2)
  }
  @Test func wordsThatAreNoAmountStayAndAreMarked() throws {
    let book = Notebook(name: "家計", isMoney: true, fields: [Field(name: "額", type: .money)])
    let entry = Entry(
      notebook: book.id, values: [book.fields[0].id: .init(text: "だいたい千円", source: .said)])
    let moved = try KeptFiles(notebooks: .init(books: [book], entries: [entry]))
      .moved(group: Self.group)
    let card = try #require(moved.book.reading().card(entry.id.uuidString))
    let marks = moved.catalog.reading().marks(on: card, by: book.id.uuidString, zone: .gmt)
    #expect(marks.map(\.reason) == [.otherKind])
  }
  @Test func anArticleIsPiecesInOrder() {
    var book = Book(me: "a")
    let pieces: [(AppLabel, Cards.Value)] = [
      (.heading, .text("着いた日")), (.text, .text("晴れ")), (.picture, .picture("a.jpg")),
    ]
    for (index, (label, value)) in pieces.enumerated() {
      let row = CardTable.Row(order: Decimal(index), cells: [label.id: ["": value]])
      book.set("1", CardTable.written(row, under: AppLabel.body.id))
    }
    let rows = book.reading().card("1")?.table(AppLabel.body.id).rows ?? []
    #expect(rows.flatMap { $0.cells.values.flatMap(\.values) } == pieces.map(\.1))
    let slots = book.reading().card("1")?.values ?? [:]
    var catalog = Catalog()
    for label in AppLabel.allCases { catalog.set(label.label) }
    let listed = catalog.reading()
    #expect(slots.allSatisfy { listed.takes($0.value, at: $0.key) })
  }
  @Test func howAPocketIsLaidOutIsReadFromWhatWasWrittenBefore() throws {
    let part = LaidPart(id: "1", card: "c", label: "app/picture", part: "photo", size: "large")
    let old = Data(#"{"look":{"hue":3,"icon":"leaf"}}"#.utf8)
    let new = Data(
      #"{"parts":[{"id":"1","card":"c","label":"app/picture","part":"photo","size":"large"}]}"#.utf8
    )
    #expect(
      try JSONDecoder().decode(PocketRecord.self, from: old)
        == PocketRecord(look: .init(hue: 3, icon: .leaf)))
    #expect(try JSONDecoder().decode(PocketRecord.self, from: new) == PocketRecord(parts: [part]))
  }
}
