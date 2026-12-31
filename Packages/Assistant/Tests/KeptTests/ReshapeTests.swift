import Cards
import Foundation
import Testing
import Vault

@testable import Kept

/// What was kept before the only shop of a thing was on the thing itself, and before there were templates.
struct ReshapeTests {
  private static func group(_ item: KeptItem, _ called: [String: String]) -> String {
    item.shelf ?? called["行きたい所"] ?? "行きたい所"
  }
  private static func before(_ files: KeptFiles) throws -> Vault.Contents {
    try files.moved(me: "a", isShaped: false) { group($0, files.called) }
  }
  private func shop(_ name: String) -> KeptItem.Shop {
    .init(
      name: name, area: "見本町", address: "見本 1-2", station: "見本駅", latitude: 35, longitude: 139,
      isSure: true)
  }

  @Test func whateverWasKeptIsTheSameInTheNewShape() throws {
    for seed in 0..<100 as Range<UInt64> {
      var dice = Seeded(state: seed)
      let files = MovingTests.anything(&dice)
      var cupboard = try Cupboard(try Self.before(files), group: Self.group)
      #expect(cupboard.files.evened == files.evened, "seed \(seed)")
      _ = try #require(try cupboard.reshape())
      let kept = try KeptFiles(cupboard.contents)
      #expect(kept.evened.different(from: files.evened) == [], "seed \(seed)")
      let cards = cupboard.contents.book.reading().cards
      let shops = files.items.map(\.shops).filter { $0.count > 1 }.joined().map(\.id.uuidString)
      let there = cards.values.filter { $0[OwnSlot.was] == Was.shop.value }.map(\.id)
      #expect(Set(there) == Set(shops), "seed \(seed)")
      #expect(try cupboard.reshape() == nil)
    }
  }
  /// It says what one that was never in the old shape says.
  @Test func itIsAsIfItHadAlwaysBeenSo() throws {
    let files = KeptFiles(items: [
      KeptItem(link: URL(string: "https://example.com"), shops: [shop("甲")]),
      KeptItem(link: URL(string: "https://example.com/2"), shops: [shop("乙"), shop("丙")]),
      KeptItem(text: "見本"),
    ])
    var cupboard = try Cupboard(try Self.before(files), group: Self.group)
    _ = try cupboard.reshape()
    let new = try files.moved(me: "a") { Self.group($0, [:]) }
    for id in new.book.replica.items.keys where cupboard.contents.book.own(id) != nil {
      // Pockets of groups are made anew each time.
      let said = { (contents: Vault.Contents) in
        contents.book.own(id)?.values.filter { $0.key != .home }
      }
      #expect(said(cupboard.contents) == said(new))
    }
    let own = { (index: Int) in
      cupboard.contents.book.own(files.items[index].id.uuidString)
    }
    #expect(own(0)?[AppLabel.address.slot] == .text("見本 1-2"))
    #expect(
      own(0)?[.template] == .text("app/template/shop")
        && own(1)?[.template] == .text("app/template/link"))
    #expect(own(2)?[.template] == nil)
    let listed = cupboard.contents.catalog.reading()
    let fields = try listed.fields(of: #require(own(1)), by: "app/template/link").map(\.path.label)
    #expect(fields.last == AppLabel.shops.id)
    let other = try listed.fields(of: #require(own(0)), by: "app/template/link").map(\.path.label)
    #expect(!other.contains(AppLabel.shops.id))
  }
  @Test func whatPointedToTheShopPointsToTheThing() throws {
    let item = KeptItem(shops: [shop("甲")]), other = KeptItem(text: "記事")
    var contents = try Self.before(KeptFiles(items: [item, other]))
    let slot = Slot("points")
    contents.book.set(other.id.uuidString, [slot: .card(item.shops[0].id.uuidString)])
    var cupboard = try Cupboard(contents, group: Self.group)
    _ = try cupboard.reshape()
    #expect(cupboard.contents.book.own(other.id.uuidString)?[slot] == .card(item.id.uuidString))
  }
  @Test func whatHasAnArticleHasItsTemplate() throws {
    let item = KeptItem(text: "見本")
    var cupboard = try Cupboard(try Self.before(KeptFiles(items: [item])), group: Self.group)
    let card = { (cupboard: Cupboard) in
      try #require(cupboard.contents.book.own(item.id.uuidString))
    }
    let article = Article([.init(.words("文"))])
    let edits = try article.edits(on: card(cupboard)).map { edit in
      // As it was written before there were templates.
      guard case .set(let id, var values) = edit else { return edit }
      values[.template] = nil
      return .set(id, values)
    }
    _ = try cupboard.apply(edits)
    #expect(try card(cupboard)[.template] == nil)
    _ = try cupboard.reshape()
    #expect(try card(cupboard)[.template] == OwnTemplate.article.value)
    _ = try cupboard.apply(Article().edits(on: card(cupboard)))
    #expect(try card(cupboard)[.template] == nil)
    _ = try cupboard.apply(article.edits(on: card(cupboard)))
    #expect(try card(cupboard)[.template] == OwnTemplate.article.value)
  }
  @Test func everyLabelOfATemplateIsThere() throws {
    let listed = try KeptFiles().moved(me: "a") { Self.group($0, [:]) }.catalog.reading()
    for own in OwnTemplate.allCases {
      #expect(listed.templates[own.id] == own.template && own.template.look.drawn != nil)
      for path in own.template.fields.map(\.path) {
        #expect(listed.label(path.label) != nil && path.column.map(listed.label) != .some(nil))
      }
    }
  }
  /// One shop becomes two and one again.
  @Test func shopsComeAndGo() throws {
    var item = KeptItem(shops: [shop("甲")])
    var cupboard = try Cupboard(try Self.before(KeptFiles(items: [item])), group: Self.group)
    _ = try cupboard.reshape()
    for shops in [[item.shops[0], shop("乙")], [shop("丙")], [], [shop("丁")]] {
      item.shops = shops
      var files = cupboard.files
      files.items = [item]
      _ = try cupboard.change(to: files)
      #expect(try KeptFiles(cupboard.contents).items == [item])
      let cards = cupboard.contents.book.reading().cards.values
      #expect(
        cards.filter { $0[OwnSlot.was] == Was.shop.value }.count
          == (shops.count > 1 ? shops.count : 0))
    }
  }

  @Test func theDatabaseIsCopiedAndThenReshaped() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let cards = folder.appending(path: "cards"), copy = cards.appending(path: "unshaped.sqlite")
    try FileManager.default.createDirectory(at: cards, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var dice = Seeded(state: 8)
    let files = MovingTests.anything(&dice)
    try Vault(at: cards.appending(path: "kept.sqlite")).replace(with: try Self.before(files))
    func open(_ now: Date = .now) throws -> Keeper {
      guard case .ready(let keeper) = Keeper.open(in: folder, now: now, group: Self.group) else {
        throw VaultError(kind: .failed, description: "Not ready")
      }
      return keeper
    }
    for _ in 0..<2 {
      let keeper = try open()
      #expect(keeper.trouble == nil && keeper.contents.isShaped)
      #expect(keeper.files.evened.different(from: files.evened) == [])
    }
    let old = try #require(try Vault(at: copy).contents())
    #expect(!old.isShaped)
    #expect(try KeptFiles(old).evened.different(from: files.evened) == [])
    _ = try open(.now + 31 * 86400)
    #expect(!FileManager.default.fileExists(atPath: copy.path))
  }
}
