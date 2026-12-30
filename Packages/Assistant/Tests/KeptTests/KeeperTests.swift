import Assistant
import Cards
import Foundation
import Testing
import Vault

@testable import Kept

struct KeeperTests {
  private let folder: URL
  init() throws {
    folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  private static func group(_ item: KeptItem, _ called: [String: String]) -> String {
    let usual = item.finding == nil ? "気になったもの" : "行きたい所"
    return item.shelf ?? called[usual] ?? usual
  }
  private func open(now: Date = .now) -> Keeper.Opened {
    Keeper.open(in: folder, now: now, group: Self.group)
  }
  private func ready(now: Date = .now) throws -> Keeper {
    guard case .ready(let keeper) = open(now: now) else {
      throw VaultError(kind: .failed, description: "Not ready")
    }
    return keeper
  }
  private func put(_ value: some Encodable, _ name: String) throws {
    try JSONEncoder().encode(value).write(to: folder.appending(path: "\(name).json"))
  }
  private func put(_ files: KeptFiles) throws {
    try put(files.items, "kept")
    try put(files.projects, "projects")
    try put(files.notebooks, "notebooks")
    try put(ArrivalsFile(arrivals: files.arrivals), "arrivals")
    try put(files.places, "places")
    try put(files.pockets, "pockets")
    try put(files.called, "shelves")
    try put(files.days, "days")
    try put(files.remembered, "remembered")
  }
  private func isThere(_ name: String) -> Bool {
    FileManager.default.fileExists(atPath: folder.appending(path: name).path)
  }

  @Test func theFilesAreTakenOverOnceAndCopied() throws {
    var dice = Seeded(state: 3)
    let files = MovingTests.anything(&dice)
    try put(files)
    #expect(try ready().files.evened == files.evened)
    #expect(!isThere("kept.json") && isThere("cards/before/kept.json"))
    // What an older version leaves is not taken for the person's.
    try put([KeptItem(text: "old")], "kept")
    #expect(try ready().files.evened == files.evened)
    #expect(isThere("kept.json"))
    #expect(try ready(now: .now + 31 * 86400).files.evened == files.evened)
    #expect(!isThere("cards/before"))
  }
  @Test func whatWasTakenAwayComesBackUntilItIsOpenedAgain() throws {
    let item = KeptItem(text: "見本")
    try put([item], "kept")
    let keeper = try ready()
    let gone = CardEdit.remove(item.id.uuidString, withContents: false)
    try keeper.undo(try keeper.apply([gone]))
    #expect(try ready().files.items.map(\.id) == [item.id])
    _ = try keeper.apply([gone])
    #expect(try ready().contents.shelves[.reading]?.isEmpty != false)
    #expect(try ready().files.items.isEmpty)
  }
  @Test func aFileThatCantBeReadLeavesAllAsItWas() throws {
    var dice = Seeded(state: 4)
    try put(MovingTests.anything(&dice))
    try Data("{".utf8).write(to: folder.appending(path: "notebooks.json"))
    guard case .stays = open() else { Issue.record("Taken over"); return }
    #expect(isThere("kept.json") && !isThere("cards/kept.sqlite"))
  }
  /// Cut off after the copy, and with a database half made.
  @Test func whatWasCutOffIsDoneAnew() throws {
    var dice = Seeded(state: 5)
    let files = MovingTests.anything(&dice)
    try put(files)
    try FileManager.default.createDirectory(
      at: folder.appending(path: "cards/before"), withIntermediateDirectories: true)
    try Data(repeating: 1, count: 9000).write(to: folder.appending(path: "cards/making.sqlite"))
    try Data("{}".utf8).write(to: folder.appending(path: "cards/before/kept.json"))
    #expect(try ready().files.evened == files.evened)
  }
  @Test func aBrokenDatabaseIsSetAside() throws {
    try ready().change { $0.called = ["行きたい所": "旅"] }
    try Data(repeating: 1, count: 9000).write(to: folder.appending(path: "cards/kept.sqlite"))
    guard case .lost(let keeper) = open() else { Issue.record("Not lost"); return }
    #expect(keeper.files == KeptFiles())
    let names = try FileManager.default.contentsOfDirectory(
      atPath: folder.appending(path: "cards").path)
    #expect(names.contains { $0.hasPrefix("unread-") })
  }

  /// Whatever the files become, what is kept becomes too, on the disk as well.
  @Test func everyChangeIsKept() throws {
    for seed in 0..<60 as Range<UInt64> {
      var dice = Seeded(state: seed)
      let vault = try Vault(at: folder.appending(path: "\(seed).sqlite"))
      var files = MovingTests.anything(&dice)
      let called = files.called
      let first = try files.moved(me: "a") { Self.group($0, called) }
      try vault.replace(with: first)
      var cupboard = try Cupboard(first, group: Self.group)
      for round in 0..<8 {
        files = Self.changed(cupboard.files, &dice)
        let changes = try cupboard.change(to: files)
        try vault.write(changes, in: cupboard.contents)
        let kept = try #require(try vault.contents())
        #expect(kept.book == cupboard.contents.book, "seed \(seed), round \(round)")
        #expect(kept.catalog == cupboard.contents.catalog, "seed \(seed), round \(round)")
        let other = try KeptFiles(kept).evened.different(from: files.evened)
        #expect(other == [], "seed \(seed), round \(round)")
      }
    }
  }
  /// Some things of two lists, moved about, with some of one written over.
  private static func mixed<T: Identifiable>(_ a: [T], _ b: [T], _ dice: inout Seeded) -> [T] {
    let some = a.filter { _ in Int.random(in: 0..<5, using: &dice) > 0 }
    let there = Set(some.map(\.id))
    let new = b.filter { !there.contains($0.id) && Int.random(in: 0..<3, using: &dice) == 0 }
    let all = Bool.random(using: &dice) ? new + some : some + new
    return Int.random(in: 0..<5, using: &dice) == 0 ? all.shuffled(using: &dice) : all
  }
  private static func changed(_ files: KeptFiles, _ dice: inout Seeded) -> KeptFiles {
    let other = MovingTests.anything(&dice)
    var new = files
    if Bool.random(using: &dice) { new.items = mixed(files.items, other.items, &dice) }
    for index in new.items.indices where Int.random(in: 0..<4, using: &dice) == 0 {
      new.items[index].note = CarryingTests.words(&dice)
      if let filed = other.items.first?.filed { new.items[index].filed?.facts = filed.facts }
      if let shop = new.items[index].shops.indices.last { new.items[index].shops.remove(at: shop) }
    }
    if Bool.random(using: &dice) {
      new.projects.projects = mixed(files.projects.projects, other.projects.projects, &dice)
      for index in new.projects.projects.indices where Bool.random(using: &dice) {
        new.projects.projects[index].day = CarryingTests.maybe(&dice, CarryingTests.date)
      }
    }
    if Bool.random(using: &dice) {
      new.notebooks.books = mixed(files.notebooks.books, other.notebooks.books, &dice)
      for index in new.notebooks.books.indices where Bool.random(using: &dice) {
        new.notebooks.books[index].fields.reverse()
        if let field = new.notebooks.books[index].fields.indices.last {
          new.notebooks.books[index].fields[field].name = ["店", "額", "メモ"].randomElement(
            using: &dice)!
        }
      }
      new.notebooks.entries = mixed(files.notebooks.entries, other.notebooks.entries, &dice)
    }
    for index in new.notebooks.entries.indices where Int.random(in: 0..<4, using: &dice) == 0 {
      if let entry = other.notebooks.entries.first {
        (new.notebooks.entries[index].items, new.notebooks.entries[index].split) = (
          entry.items, entry.split
        )
      }
    }
    if Bool.random(using: &dice) { new.arrivals = mixed(files.arrivals, other.arrivals, &dice) }
    if Bool.random(using: &dice) { new.places = mixed(files.places, other.places, &dice) }
    if Bool.random(using: &dice) {
      (new.called, new.pockets) = (["行きたい所": CarryingTests.words(&dice)], other.pockets)
    }
    if Bool.random(using: &dice) {
      (new.days, new.remembered) = (other.days, other.remembered)
      new.projects.deeds = other.projects.deeds
    }
    return new
  }

  @Test func onlyWhatIsDifferentIsSaid() throws {
    let keeper = try ready()
    let items = (0..<50).map { KeptItem(text: "\($0)") }
    try keeper.change { $0.items = items }
    var cupboard = try Cupboard(keeper.contents, group: Self.group)
    var files = cupboard.files
    files.items.insert(KeptItem(text: "x"), at: 0)
    #expect(try cupboard.change(to: files).cards.count == 1)
    files.items[7].note = "y"
    let change = try cupboard.change(to: files)
    #expect(change.cards.map(\.fields.count) == [1] && change.listed.isEmpty && change.put.isEmpty)
  }
  @Test func whatTheFilesKnowNothingOfStays() throws {
    let item = KeptItem(text: "a")
    var contents = try KeptFiles(items: [item]).moved(me: "a") { Self.group($0, [:]) }
    contents.book.set(item.id.uuidString, [Slot("new"): .text("kept")])
    var cupboard = try Cupboard(contents, group: Self.group)
    var files = cupboard.files
    files.items[0].text = "b"
    _ = try cupboard.change(to: files)
    let card = cupboard.contents.book.reading().card(item.id.uuidString)
    #expect(card?[Slot("new")] == .text("kept") && card?[AppLabel.text.slot] == .text("b"))
  }
  @Test func aGroupThatIsCalledAnewIsTheSamePocket() throws {
    let item = KeptItem(text: "a")
    let keeper = try ready()
    try keeper.change {
      ($0.items, $0.called) = ([item], ["気になったもの": "一"])
      $0.pockets.looks["shelf:一"] = .init(hue: 3, icon: .leaf)
    }
    let pocket = keeper.contents.book.reading().home(of: item.id.uuidString)
    try keeper.change { $0.called = ["気になったもの": "二"] }
    let now = keeper.contents.book.reading()
    #expect(now.home(of: item.id.uuidString) == pocket)
    #expect(pocket.flatMap(now.card)?.name == "二")
    try keeper.change { $0.pockets.follow("shelf:一", to: "shelf:二") }
    #expect(try ready().files.pockets.looks["shelf:二"] == .init(hue: 3, icon: .leaf))
  }

  /// Prints how long thousands of things take. The limits are wide, for a busy machine.
  @Test func thousandsOfThingsAreQuick() throws {
    let clock = ContinuousClock()
    try put((0..<5000).map { KeptItem(text: "\($0)", note: "n") }, "kept")
    var keeper: Keeper?
    let take = try clock.measure { keeper = try ready() }
    let open = try clock.measure { keeper = try ready() }
    let one = try clock.measure { try keeper?.change { $0.items[2500].note = "x" } }
    let new = try clock.measure {
      try keeper?.change { $0.items.insert(KeptItem(text: "y"), at: 0) }
    }
    print("5000 things: taken over \(take), opened \(open), one changed \(one), one put in \(new)")
    #expect(try ready().files.items.count == 5001)
    #expect(take < .seconds(120) && open < .seconds(60) && one < .seconds(10) && new < .seconds(10))
  }
}
