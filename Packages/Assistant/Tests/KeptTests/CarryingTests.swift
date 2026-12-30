import Cards
import Foundation
import Testing

@testable import Assistant
@testable import Kept

/// Everything as it was, made again from what was carried over.
private struct Back {
  let now: Book.Reading
  let from: Carried
  init(_ from: Carried) { (self.from, now) = (from, from.book.reading()) }

  private func ofKind(_ kinds: String...) -> [Card] {
    now.cards.values.filter { card in kinds.contains { card[.kind] == .text($0) } }
  }
  private func words(_ value: Cards.Value?) -> String? { value.flatMap(Carried.words) }
  private func date(_ value: Cards.Value?) -> Date? {
    if case .instant(let date) = value { date } else { nil }
  }
  private func flag(_ value: Cards.Value?) -> Bool? {
    if case .flag(let isOn) = value { isOn } else { nil }
  }
  private func id(_ value: Cards.Value?) -> UUID? {
    if case .card(let id) = value { UUID(uuidString: id) } else { nil }
  }
  private func number(_ value: Cards.Value?) -> Decimal? {
    if case .number(let number, _) = value { number } else { nil }
  }
  private func spot(_ value: Cards.Value?) -> (Double, Double)? {
    if case .place(let latitude, let longitude) = value { (latitude, longitude) } else { nil }
  }
  private func list(_ card: Card, _ field: String) -> [Cards.Value] {
    card.all(field).sorted { $0.key < $1.key }.map(\.value)
  }
  private func pictures(_ card: Card) -> [String] {
    list(card, "写真").compactMap { if case .picture(let file) = $0 { file } else { nil } }
  }

  private func place(_ id: String) -> String {
    [Place.home, Place.car].first { id == "\($0)@a" } ?? id
  }

  func places() throws -> [Place] {
    try ofKind("場所").sorted {
      (number($0["order"]) ?? -1, $0.id) < (number($1["order"]) ?? -1, $1.id)
    }.map { card in
      let spot = try #require(spot(card["位置"]))
      return Place(
        id: place(card.id), name: try #require(card.name), latitude: spot.0, longitude: spot.1,
        inside: from.isInside[card.id])
    }
  }
  func projects() throws -> [Project] {
    try ofKind("ノート").filter { $0["しまった"] != nil }.map { card in
      Project(
        id: try #require(UUID(uuidString: card.id)), at: try #require(date(card["作った時"])),
        name: try #require(card.name),
        day: words(card["日付"]).flatMap { KeptItem.day($0)?.date },
        isPutAway: try #require(flag(card["しまった"]) as Bool?))
    }
  }
  func notebooks() throws -> [Notebook] {
    try ofKind("ノート").filter { $0["お金"] != nil }.map { card in
      Notebook(
        id: try #require(UUID(uuidString: card.id)), at: try #require(date(card["作った時"])),
        name: try #require(card.name), isMoney: try #require(flag(card["お金"]) as Bool?),
        fields: try now.columns(in: card.id).map {
          Field(
            id: try #require(UUID(uuidString: $0.id)), name: $0.name,
            type: try #require(FieldType(rawValue: $0.type)), isHidden: $0.isHidden)
        })
    }
  }
  func items() throws -> [KeptItem] {
    try ofKind("もの").map { card in
      let look = try #require(from.looks[card.id])
      var item = KeptItem(
        id: try #require(UUID(uuidString: card.id)), at: try #require(date(card["作った時"])),
        text: words(card["本文"]), note: words(card["メモ"]), preview: look.preview,
        pictures: pictures(card), state: look.state, finding: look.finding)
      if case .link(let link) = card["リンク"] { item.link = link }
      item.shops = try now.cards(in: card.id).filter { $0[.kind] == .text("店") }.map { shop in
        KeptItem.Shop(
          id: try #require(UUID(uuidString: shop.id)), name: try #require(shop.name),
          area: words(shop["地域"]), address: words(shop["住所"]), station: words(shop["駅"]),
          latitude: spot(shop["位置"])?.0, longitude: spot(shop["位置"])?.1,
          isSure: try #require(flag(shop["確か"]) as Bool?))
      }
      if let project = id(card[.home]) {
        item.filed = Filed(project: project, kind: words(card["分類"]))
        let read = ["要約", "始まり", "終わり", "営業時間"]
        let sources = card.all("source").sorted {
          let (a, b) = (Slot(written: $0.key).key, Slot(written: $1.key).key)
          return (number(card[Slot("ことの順", a)]) ?? -1) < (number(card[Slot("ことの順", b)]) ?? -1)
        }
        for (written, source) in sources where !read.contains(written) {
          let source = try #require(words(source).flatMap(Fact.Source.init))
          let slot = Slot(written: written)
          item.filed?.set(slot.key.isEmpty ? slot.field : slot.key, words(card[slot]), source)
        }
      }
      (item.isPictured, item.shape, item.wordsInPicture) = (
        look.isPictured, look.shape, look.wordsInPicture
      )
      (item.tries, item.next, item.shelf) = (look.tries, look.next, words(card["棚"]))
      (item.wasThere, item.said, item.went) = (
        flag(card["行った"]), date(card["行ったと言った時"]), date(card["行った時"])
      )
      return item
    }
  }
  func entries() throws -> [Entry] {
    try ofKind("記録").map { card in
      var values: [Field.ID: Kept.Value] = [:]
      for (written, source) in card.all("source") {
        values[try #require(UUID(uuidString: written))] = Kept.Value(
          text: try #require(words(card[written])),
          source: try #require(words(source).flatMap(Kept.Value.Source.init)))
      }
      let lines = try zip(
        zip(list(card, "明細の番号"), list(card, "明細の名前")), list(card, "明細の額")
      ).map {
        Entry.Item(
          id: try #require(words($0.0)), name: try #require(words($0.1)),
          price: try #require(number($1)))
      }
      let split = try zip(list(card, "分担の人"), list(card, "分担の額")).map {
        Entry.Share(name: try #require(words($0)), amount: try #require(number($1)))
      }
      return Entry(
        id: try #require(UUID(uuidString: card.id)), at: try #require(date(card["作った時"])),
        notebook: try #require(id(card[.home])), values: values, picture: pictures(card).first,
        wordsInPicture: words(card["写真の文字"]), request: words(card["頼んだ言葉"]),
        items: lines.isEmpty ? nil : lines, split: split.isEmpty ? nil : split,
        project: card.all("shown").keys.first.flatMap { UUID(uuidString: $0) })
    }
  }
  func arrivals() throws -> [Arrival] {
    try ofKind("やること", "予定").map { card in
      let call = try #require(from.calls[card.id])
      return Arrival(
        id: try #require(UUID(uuidString: card.id)), title: try #require(card.name), cue: call.cue,
        place: call.place.map(place), at: call.at, event: call.event, starts: date(card["始まる時"]),
        answer: words(card["答え"]).flatMap(Arrival.Answer.init), answered: date(card["答えた時"]),
        kept: id(card["について"]), wish: call.wish, wishAt: call.wishAt,
        project: id(card[.home]),
        link: { if case .link(let link) = $0 { link } else { nil } }(card["リンク"]))
    }
  }
}

struct Everything {
  var items: [KeptItem] = []
  var projects = ProjectsFile()
  var notebooks = NotebooksFile()
  var arrivals: [Arrival] = []
  var places: [Place] = []

  func comesBack(_ note: Comment) throws {
    let carried = Carried(items, projects, notebooks, arrivals, places, me: "a")
    let back = Back(carried)
    // A list with nothing in it says no more than no list.
    let entries = notebooks.entries.map { entry in
      var entry = entry
      if entry.items == [] { entry.items = nil }
      if entry.split == [] { entry.split = nil }
      entry.values = entry.values.mapValues {
        Kept.Value(text: Self.asCarried($0.text), source: $0.source)
      }
      return entry
    }
    let order = { (a: UUID, b: UUID) in a.uuidString < b.uuidString }
    #expect(
      try back.items().sorted { order($0.id, $1.id) }
        == items.map(Self.asCarried).sorted { order($0.id, $1.id) }, note)
    #expect(
      try back.projects().sorted { order($0.id, $1.id) }
        == projects.projects.sorted { order($0.id, $1.id) }, note)
    #expect(
      try back.notebooks().sorted { order($0.id, $1.id) }
        == notebooks.books.sorted { order($0.id, $1.id) }, note)
    #expect(
      try back.entries().sorted { order($0.id, $1.id) }
        == entries.sorted { order($0.id, $1.id) }, note)
    #expect(
      try back.arrivals().sorted { order($0.id, $1.id) } == arrivals.sorted { order($0.id, $1.id) },
      note)
    #expect(try back.places() == places, note)
    #expect(carried.deeds == projects.deeds, note)
    for item in items {
      let card = try #require(back.now.card(item.id.uuidString))
      for (field, text) in [
        ("要約", item.finding?.summary), ("始まり", item.finding?.starts.map(Self.asCarried)),
        ("終わり", item.finding?.ends.map(Self.asCarried)),
        ("営業時間", item.finding?.hours),
      ] {
        #expect(card[field].flatMap(Carried.words) == text, note)
        #expect(card[.source(of: Slot(field))] == text.map { _ in .text("guessed") }, note)
      }
    }
  }
  /// An amount says the same without the zeros around it.
  static func asCarried(_ text: String) -> String {
    Money(text).map { "\($0.amount) \($0.currency)" } ?? text
  }
  private static func asCarried(_ item: KeptItem) -> KeptItem {
    var item = item
    let facts = item.filed?.facts.map {
      Fact(name: $0.name, text: asCarried($0.text), source: $0.source)
    }
    item.filed?.facts = facts ?? []
    return item
  }
}

struct CarryingTests {
  private func stored<T: Decodable>(_ name: String) throws -> T {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Files")
    return try JSONDecoder().decode(T.self, from: Data(contentsOf: #require(url)))
  }
  private func stored() throws -> Everything {
    let arrivals: ArrivalsFile = try stored("arrivals")
    return Everything(
      items: try stored("kept"), projects: try stored("projects"),
      notebooks: try stored("notebooks"), arrivals: arrivals.arrivals, places: try stored("places"))
  }

  @Test func nothingOfTheStoredFilesIsLost() throws {
    var all = try stored()
    // Only the day of a project was ever the person's to choose.
    for index in all.projects.projects.indices {
      all.projects.projects[index].day = all.projects.projects[index].day.map {
        KeptItem.calendar.startOfDay(for: $0)
      }
    }
    try all.comesBack("stored")
  }

  @Test func theHallIsACardLikeAnyOther() throws {
    let all = try stored()
    let now = Carried(
      all.items, all.projects, all.notebooks, all.arrivals, all.places, me: "a"
    ).book.reading()
    let wedding = "AAAAAAAA-0000-4000-8000-000000000001"
    let hall = try #require(now.card("AAAAAAAA-0000-4000-8000-000000000010"))
    #expect(hall.name == "川辺のホール" && now.home(of: hall.id) == wedding)
    #expect(hall["始まり"] == .day("2027-03-01"))
    #expect(hall["費用"] == .text("60 名で 380 万円から"))
    #expect(now.pointing(at: hall.id).map(\.card.name) == ["式場の下見"])
    let inside = now.cards(in: wedding).compactMap { $0[.kind] }
    #expect(inside.contains(.text("予定")) && inside.contains(.text("記録")))
    #expect(
      now.total("AAAAAAAA-0000-4000-8000-000000000033", of: now.cards(in: wedding)) == ["JPY": 2480]
    )
  }

  @Test func twoPeoplesHomesAreTwoCards() {
    let places = [Place.home, Place.car].map {
      Place(id: $0, name: $0, latitude: 35, longitude: 139)
    }
    let arrival = Arrival(id: UUID(), title: "帰る", cue: .home, place: Place.home)
    let carried = ["a", "b"].map {
      Carried([], ProjectsFile(), NotebooksFile(), [arrival], places, me: $0)
    }
    let cards = carried.map { $0.book.reading().cards.values.filter { $0[.kind] == .text("場所") } }
    #expect(Set(cards[0].map(\.id)) == ["home@a", "car@a"])
    #expect(Set(cards[1].map(\.id)) == ["home@b", "car@b"])
    #expect(carried.map { $0.calls.values.map(\.place) } == [["home@a"], ["home@b"]])
  }
  @Test func wordsAreReadAsWhatTheyAre() {
    #expect(Carried.read("2026-12-24") == .day("2026-12-24"))
    #expect(Carried.read("2026-12-24T18:00") == .moment("2026-12-24T18:00", zone: nil))
    #expect(Carried.read("2.50 USD") == .money(2.5, currency: "USD"))
    for words in ["1200", "2026-12", "2.50 usd", "2026-12-24T", "あいう1"] {
      #expect(Carried.read(words) == .text(words))
    }
    #expect(Carried.read("1200", isNumber: true) == .number(1200, unit: nil))
    #expect(Carried.read("0901234", isNumber: true) == .text("0901234"))
    #expect(Carried.read("2026-12-24", isNumber: true) == .day("2026-12-24"))
  }
  @Test func amountsAndNumbersOfANotebookAddUp() {
    let fields = [Field(name: "額", type: .money), Field(name: "数", type: .number)]
    let book = Notebook(id: UUID(), at: .now, name: "家計", isMoney: true, fields: fields)
    let entries = [("2.50 USD", "1200"), ("3.25 USD", "3")].map { money, number in
      Entry(
        id: UUID(), at: .now, notebook: book.id,
        values: [
          fields[0].id: .init(text: money, source: .said),
          fields[1].id: .init(text: number, source: .said),
        ],
        items: [.init(id: "1", name: "x", price: 2)], split: [.init(name: "a", amount: 1)],
        project: UUID())
    }
    var file = NotebooksFile()
    (file.books, file.entries) = ([book], entries)
    let now = Carried([], ProjectsFile(), file, [], [], me: "a").book.reading()
    let cards = now.cards(in: book.id.uuidString)
    #expect(now.total(fields[0].id.uuidString, of: cards) == ["USD": 5.75])
    #expect(now.total(fields[1].id.uuidString, of: cards) == ["": 1203])
    for card in cards {
      #expect(card[Slot("分担の額", "0000")] == .number(1, unit: nil))
      #expect(card[Slot("明細の額", "0000")] == .number(2, unit: nil))
      #expect(Array(card.all("shown").values) == [.flag(true)])
    }
  }
  @Test func moreThanTenPicturesStayInOrder() throws {
    var all = Everything()
    all.items = [KeptItem(pictures: (0..<12).map { "\($0).jpg" })]
    try all.comesBack("pictures")
  }

  @Test func whateverWasKeptComesBack() throws {
    for seed in 0..<300 as Range<UInt64> {
      var dice = Seeded(state: seed)
      try Self.anything(&dice).comesBack("seed \(seed)")
    }
  }

  // MARK: Made up

  private static let odd = [
    "", " ", "あ", "a|b", "#", "%23", "text|x", "2480 JPY", "007 JPY", "2.50 USD", "2026-12-24",
    "2026-12-24T18:00", "2026-1", "T", "card|", "\n", "60 名で 380 万円から", "🍜", "null",
  ]
  static func maybe<T>(_ dice: inout Seeded, _ make: (inout Seeded) -> T) -> T? {
    Bool.random(using: &dice) ? make(&dice) : nil
  }
  static func words(_ dice: inout Seeded) -> String {
    odd.randomElement(using: &dice) ?? ""
  }
  static func date(_ dice: inout Seeded) -> Date {
    Date(timeIntervalSinceReferenceDate: Double.random(in: -1e9...1e9, using: &dice))
  }
  private static func id(_ dice: inout Seeded) -> UUID {
    let (a, b) = (dice.next(), dice.next())
    return withUnsafeBytes(of: (a, b)) { $0.loadUnaligned(as: UUID.self) }
  }
  private static func decimal(_ dice: inout Seeded) -> Decimal {
    Decimal(Int.random(in: -99999...99999, using: &dice)) / 100
  }
  static func some<T>(_ dice: inout Seeded, _ make: (inout Seeded) -> T) -> [T] {
    (0..<Int.random(in: 0..<4, using: &dice)).map { _ in make(&dice) }
  }
  private static func one<T: CaseIterable>(_ dice: inout Seeded, _ type: T.Type) -> T
  where T.AllCases.Index == Int { T.allCases[Int.random(in: 0..<T.allCases.count, using: &dice)] }

  static func anything(_ dice: inout Seeded) -> Everything {
    var all = Everything()
    let projects = some(&dice) { dice in
      Project(
        id: id(&dice), at: date(&dice), name: words(&dice),
        day: maybe(&dice) { KeptItem.calendar.startOfDay(for: date(&$0)) },
        isPutAway: Bool.random(using: &dice))
    }
    all.projects.projects = projects
    // Some are in a project that is there no more.
    let homes = projects.map(\.id) + [id(&dice)]
    let home: (inout Seeded) -> UUID = { homes.randomElement(using: &$0) ?? homes[0] }
    all.items = some(&dice) { item(&$0, home: home) }
    all.notebooks.books = some(&dice) { dice in
      Notebook(
        id: id(&dice), at: date(&dice), name: words(&dice), isMoney: Bool.random(using: &dice),
        fields: some(&dice) { dice in
          Field(
            id: id(&dice), name: words(&dice), type: one(&dice, FieldType.self),
            isHidden: Bool.random(using: &dice))
        })
    }
    all.notebooks.entries = all.notebooks.books.flatMap { book in
      some(&dice) { entry(&$0, in: book, home: home) }
    }
    let kept = all.items.map(\.id) + [id(&dice)]
    all.arrivals = some(&dice) { dice in
      Arrival(
        id: id(&dice), title: words(&dice),
        cue: [Cue.time, .leaving, .home, .undecided].randomElement(using: &dice) ?? .time,
        place: maybe(&dice) { [Place.home, words(&$0)].randomElement(using: &$0) ?? "" },
        at: maybe(&dice, date), event: maybe(&dice, words),
        starts: maybe(&dice, date), answer: maybe(&dice) { Bool.random(using: &$0) ? .yes : .no },
        answered: maybe(&dice, date),
        kept: maybe(&dice) { kept.randomElement(using: &$0) ?? kept[0] },
        wish: maybe(&dice, words), wishAt: maybe(&dice, date), project: maybe(&dice, home),
        link: maybe(&dice) { _ in URL(string: "https://example.com/b") } ?? nil)
    }
    all.places = some(&dice) { dice in
      Place(
        id: id(&dice).uuidString, name: words(&dice),
        latitude: Double.random(in: -90...90, using: &dice),
        longitude: Double.random(in: -180...180, using: &dice),
        inside: maybe(&dice) { Bool.random(using: &$0) })
    }
    if Bool.random(using: &dice) {
      all.places.append(Place(id: Place.home, name: words(&dice), latitude: 1, longitude: 2))
    }
    return all
  }

  private static func item(_ dice: inout Seeded, home: @escaping (inout Seeded) -> UUID) -> KeptItem
  {
    var item = KeptItem(
      id: id(&dice), at: date(&dice),
      link: maybe(&dice) { _ in URL(string: "https://example.com/a?b=c|d#e") } ?? nil,
      text: maybe(&dice, words), note: maybe(&dice, words),
      preview: maybe(&dice) { PagePreview(title: maybe(&$0, words), words: maybe(&$0, words)) },
      pictures: some(&dice) { "\(id(&$0)).jpg" },
      state: [.waiting, .found, .unread, .settled].randomElement(using: &dice) ?? .found,
      finding: maybe(&dice) { dice in
        SharedFinding(
          kind: .event, name: maybe(&dice, words), summary: maybe(&dice, words), places: [],
          starts: maybe(&dice, words), ends: maybe(&dice, words), hours: maybe(&dice, words))
      },
      shops: some(&dice) { dice in
        let isFound = Bool.random(using: &dice)
        return KeptItem.Shop(
          id: id(&dice), name: words(&dice), area: maybe(&dice, words),
          address: maybe(&dice, words),
          station: maybe(&dice, words), latitude: isFound ? 35.123456789 : nil,
          longitude: isFound ? -139.1 : nil, isSure: Bool.random(using: &dice))
      })
    if let project = maybe(&dice, home) {
      item.filed = Filed(project: project, kind: maybe(&dice, words))
      for name in Filed.names
        + [
          "a#b", "予約", "リンク", "写真", "name",
        ].shuffled(using: &dice) where Bool.random(using: &dice)
      {
        item.filed?.set(
          name, words(&dice),
          [.written, .said, .guessed, .looked, .theirs, .agent, .told].randomElement(using: &dice)
            ?? .said)
      }
    }
    (item.isPictured, item.shape) = (
      maybe(&dice) { Bool.random(using: &$0) }, maybe(&dice) { _ in 0.75 }
    )
    (item.wordsInPicture, item.tries) = (maybe(&dice, words), Int.random(in: 0..<5, using: &dice))
    (item.next, item.shelf) = (maybe(&dice, date), maybe(&dice, words))
    item.wasThere = maybe(&dice) { Bool.random(using: &$0) }
    (item.said, item.went) = (maybe(&dice, date), maybe(&dice, date))
    return item
  }

  private static func entry(
    _ dice: inout Seeded, in book: Notebook, home: @escaping (inout Seeded) -> UUID
  ) -> Entry {
    var values: [Field.ID: Kept.Value] = [:]
    for field in book.fields where Bool.random(using: &dice) {
      values[field.id] = Kept.Value(
        text: words(&dice),
        source: [.written, .said, .guessed].randomElement(using: &dice) ?? .said)
    }
    return Entry(
      id: id(&dice), at: date(&dice), notebook: book.id, values: values,
      picture: maybe(&dice) { _ in "r.jpg" }, wordsInPicture: maybe(&dice, words),
      request: maybe(&dice, words),
      items: maybe(&dice) { dice in
        some(&dice) { Entry.Item(id: words(&$0), name: words(&$0), price: decimal(&$0)) }
      },
      split: maybe(&dice) { dice in
        some(&dice) { Entry.Share(name: words(&$0), amount: decimal(&$0)) }
      }, project: maybe(&dice, home))
  }
}
