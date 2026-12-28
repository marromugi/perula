import Cards
import Foundation
import Testing

@testable import Assistant
@testable import Kept

extension KeptFiles {
  /// As `differences` sees it, and looked at once more without its help.
  fileprivate func comesBack(_ note: Comment) throws { try comesBack(Carried(self, me: "a"), note) }
  fileprivate func comesBack(_ carried: Carried, _ note: Comment) throws {
    let back = carried.files()
    #expect(differences(from: back) == [:], note)
    #expect(back.items.map(\.id) == items.map(\.id), note)
    #expect(back.projects.projects.map(\.name) == projects.projects.map(\.name), note)
    #expect(back.projects.deeds == projects.deeds, note)
    #expect(back.notebooks.books == notebooks.books, note)
    #expect(back.notebooks.entries.map(\.id) == notebooks.entries.map(\.id), note)
    #expect(back.arrivals == arrivals, note)
    #expect(back.places == places, note)
    let now = carried.book.reading()
    let even = { (text: String) in Money(text).map { "\($0.amount) \($0.currency)" } ?? text }
    for item in items {
      let card = try #require(now.card(item.id.uuidString))
      for (field, text) in [
        ("要約", item.finding?.summary), ("始まり", item.finding?.starts.map(even)),
        ("終わり", item.finding?.ends.map(even)), ("営業時間", item.finding?.hours),
      ] {
        #expect(card[field].flatMap(Carried.words) == text, note)
        #expect(card[.source(of: Slot(field))] == text.map { _ in .text("guessed") }, note)
      }
    }
  }
}

struct CarryingTests {
  private func stored<T: Decodable>(_ name: String) throws -> T {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Files")
    return try JSONDecoder().decode(T.self, from: Data(contentsOf: #require(url)))
  }
  private func stored() throws -> KeptFiles {
    let arrivals: ArrivalsFile = try stored("arrivals")
    return KeptFiles(
      items: try stored("kept"), projects: try stored("projects"),
      notebooks: try stored("notebooks"), arrivals: arrivals.arrivals, places: try stored("places"))
  }

  @Test func nothingOfTheStoredFilesIsLost() throws {
    let all = try stored()
    try all.comesBack("stored")
  }

  @Test func theHallIsACardLikeAnyOther() throws {
    let all = try stored()
    let now = Carried(all, me: "a").book.reading()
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
      Carried(KeptFiles(arrivals: [arrival], places: places), me: $0)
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
    for words in [
      "1200", "2026-12", "2.50 usd", "2026-12-24T", "あいう1", "2026-12-24T18:00|x",
      "2026-12-24T18:00|",
    ] {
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
    let now = Carried(KeptFiles(notebooks: file), me: "a").book.reading()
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
    var all = KeptFiles()
    all.items = [KeptItem(pictures: (0..<12).map { "\($0).jpg" })]
    try all.comesBack("pictures")
  }

  @Test func whateverWasKeptComesBack() throws {
    for seed in 0..<300 as Range<UInt64> {
      var dice = Seeded(state: seed)
      try Self.anything(&dice).comesBack("seed \(seed)")
    }
  }

  // MARK: One book kept up with the files

  @Test func whateverChangesIsKeptUpWith() throws {
    for seed in 0..<50 as Range<UInt64> {
      var dice = Seeded(state: seed)
      var carried = Carried(me: "a")
      var files = KeptFiles()
      for step in 0..<6 {
        files = Self.changed(files, &dice)
        carried.update(files)
        // As it is written down and read again between two saves.
        carried = try JSONDecoder().decode(Carried.self, from: JSONEncoder().encode(carried))
        try files.comesBack(carried, "seed \(seed), step \(step)")
        // But for the numbers they are put in order by, it is the book that would be made anew.
        let books = [carried, Carried(files, me: "a")].map {
          $0.book.reading().cards.mapValues { $0.values.filter { $0.key != Slot("order") } }
        }
        #expect(books[0] == books[1], "seed \(seed), step \(step)")
      }
    }
  }
  @Test func whatStayedTheSameIsNotWrittenAgain() throws {
    var files = try stored()
    var carried = Carried(files, me: "a")
    let before = carried
    carried.update(files)
    #expect(carried == before)

    let words = { (carried: Carried) throws -> Int in
      let written = try JSONEncoder().encode(carried.book)
      let object = try #require(JSONSerialization.jsonObject(with: written) as? [String: Any])
      let replica = try #require(object["replica"] as? [String: Any])
      return try #require(replica["clock"] as? Int)
    }
    // One put in before all the others is one change.
    files.items.insert(KeptItem(text: "新しい"), at: 0)
    carried.update(files)
    #expect(try words(carried) == words(before) + 1)
    // So is one put in between two.
    files.items.insert(KeptItem(text: "間"), at: 2)
    carried.update(files)
    #expect(try words(carried) == words(before) + 2)
    try files.comesBack(carried, "put in")
  }
  @Test func nothingIsLeftOfWhatWasTakenOut() throws {
    let item = KeptItem(text: "ひみつの贈りもの", shops: [.init(name: "ひみつの店")])
    var carried = Carried(KeptFiles(items: [item]), me: "a")
    carried.update(KeptFiles())
    let written = String(decoding: try JSONEncoder().encode(carried), as: UTF8.self)
    #expect(!written.contains("ひみつ") && !written.contains(item.id.uuidString))
    carried.update(KeptFiles(items: [item]))
    try KeptFiles(items: [item]).comesBack(carried, "back again")
  }
  @Test func notEvenTheNameIsLeftOfAFactThatWasTakenOut() throws {
    var item = KeptItem(text: "宿")
    item.filed = Filed(
      project: UUID(), facts: [.init(name: "ひみつの相談", text: "x", source: .said)])
    var carried = Carried(KeptFiles(items: [item]), me: "a")
    item.filed?.facts = []
    carried.update(KeptFiles(items: [item]))
    #expect(
      !String(decoding: try JSONEncoder().encode(carried), as: UTF8.self).contains("ひみつ"))
    try KeptFiles(items: [item]).comesBack(carried, "without the fact")
  }
  @Test func manyPutInBetweenTheSameTwoStayInOrder() throws {
    var files = KeptFiles(items: [KeptItem(text: "a"), KeptItem(text: "b")])
    var carried = Carried(files, me: "a")
    for _ in 0..<150 {
      files.items.insert(KeptItem(), at: 1)
      carried.update(files)
    }
    #expect(carried.files().items == files.items)
  }

  // MARK: What differs

  @Test func everyKindOfDifferenceIsToldWithoutWhatItSays() throws {
    let files = try stored()
    let told = { (change: (inout KeptFiles) -> Void) in
      var other = files
      change(&other)
      return files.differences(from: other)
    }
    #expect(told { _ in } == [:])
    #expect(told { $0.items[0].shelf = "ひみつ" } == ["kept.shelf": 1])
    #expect(told { $0.items[0].at += 0.001 } == ["kept.at": 1])
    #expect(told { $0.items.removeFirst() } == ["kept.missing": 1])
    #expect(told { $0.items.append(KeptItem()) } == ["kept.extra": 1])
    #expect(told { $0.items.append($0.items[0]) } == ["kept.extra": 1])
    #expect(told { $0.items.reverse() } == ["kept.order": 1])
    #expect(told { $0.projects.projects[0].name += "x" } == ["projects.name": 1])
    #expect(told { $0.projects.deeds = [] } == ["deeds.missing": files.projects.deeds.count])
    #expect(told { $0.notebooks.books[0].isMoney.toggle() } == ["notebooks.isMoney": 1])
    #expect(told { $0.notebooks.entries[0].values = [:] } == ["entries.values": 1])
    #expect(told { $0.arrivals[0].title += "x" } == ["arrivals.title": 1])
    #expect(told { $0.places[0].latitude += 1 } == ["places.latitude": 1])
  }
  @Test func theSameInOtherWordsIsNoDifference() throws {
    let day = KeptItem.calendar.startOfDay(for: .now)
    let files = { (amount: String, hours: Double, items: [Entry.Item]?) in
      let id = UUID(uuid: (1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1))
      return KeptFiles(
        items: [
          KeptItem(
            id: id, at: day,
            filed: Filed(project: id, facts: [.init(name: "費用", text: amount, source: .said)]))
        ],
        projects: ProjectsFile(projects: [
          Project(id: id, at: day, name: "旅", day: day + hours * 3600)
        ]),
        notebooks: NotebooksFile(entries: [
          Entry(
            id: id, at: day, notebook: id, values: [id: .init(text: amount, source: .said)],
            items: items)
        ]))
    }
    #expect(files("2.50 USD", 3, []).differences(from: files("2.5 USD", 0, nil)) == [:])
    #expect(files("2.50 USD", 25, []).differences(from: files("2.5 USD", 0, nil)).count == 1)
  }

  @Test func aNumberIsTheSameHoweverItsZerosAreWritten() {
    let fields = [Field(name: "数", type: .number), Field(name: "言葉", type: .text)]
    let book = Notebook(name: "本", isMoney: false, fields: fields)
    let entry = Entry(
      notebook: book.id,
      values: [
        fields[0].id: .init(text: "1.50", source: .said),
        fields[1].id: .init(text: "1.50", source: .said),
      ])
    let files = KeptFiles(notebooks: NotebooksFile(books: [book], entries: [entry]))
    #expect(files.differences(from: Carried(files, me: "a").files()) == [:])
    var other = files
    other.notebooks.entries[0].values[fields[1].id]?.text = "1.5"
    #expect(files.differences(from: other) == ["entries.values": 1])
  }

  // MARK: Made up

  /// Some go, some change, some move and some come in.
  private static func changed(_ files: KeptFiles, _ dice: inout Seeded) -> KeptFiles {
    func mix<T: Identifiable>(
      _ old: [T], _ new: [T], _ dice: inout Seeded, _ change: (inout T, inout Seeded) -> Void
    ) -> [T] {
      var all = old.filter { _ in Int.random(in: 0..<4, using: &dice) > 0 }
      for index in all.indices where Bool.random(using: &dice) { change(&all[index], &dice) }
      for one in new { all.insert(one, at: Int.random(in: 0...all.count, using: &dice)) }
      if Int.random(in: 0..<4, using: &dice) == 0 { all.shuffle(using: &dice) }
      return all
    }
    let new = anything(&dice)
    var all = files
    all.projects.projects = mix(files.projects.projects, new.projects.projects, &dice) {
      ($0.name, $0.day) = (words(&$1), nil)
    }
    all.notebooks.books = mix(files.notebooks.books, new.notebooks.books, &dice) { book, _ in
      book.fields = book.fields.reversed().dropLast()
      book.isMoney.toggle()
    }
    let homes = all.projects.projects.map(\.id) + [id(&dice)]
    all.items = mix(files.items, new.items, &dice) {
      $0.pictures = Array($0.pictures.dropFirst())
      $0.shops = $0.shops.reversed().dropLast()
      ($0.note, $0.shelf) = (maybe(&$1, words), maybe(&$1, words))
      $0.filed = maybe(&$1) { Filed(project: homes.randomElement(using: &$0) ?? homes[0]) }
      ($0.tries, $0.next) = ($0.tries + 1, maybe(&$1, date))
    }
    all.notebooks.entries = mix(files.notebooks.entries, new.notebooks.entries, &dice) {
      $0.items = $0.items?.dropLast()
      $0.values = $0.values.filter { $0.key.uuid.0 > 100 }
      $0.project = maybe(&$1) { homes.randomElement(using: &$0) ?? homes[0] }
    }
    all.arrivals = mix(files.arrivals, new.arrivals, &dice) {
      ($0.starts, $0.project) = (maybe(&$1, date), nil)
    }
    let own = [Place.home]
    all.places = mix(
      files.places, new.places.filter { !own.contains($0.id) }, &dice
    ) { $0.inside = maybe(&$1) { Bool.random(using: &$0) } }
    return all
  }

  private static let odd = [
    "", " ", "あ", "a|b", "#", "%23", "text|x", "2480 JPY", "007 JPY", "2.50 USD", "2026-12-24",
    "2026-12-24T18:00", "2026-1", "T", "card|", "\n", "60 名で 380 万円から", "🍜", "null",
  ]
  private static func maybe<T>(_ dice: inout Seeded, _ make: (inout Seeded) -> T) -> T? {
    Bool.random(using: &dice) ? make(&dice) : nil
  }
  private static func words(_ dice: inout Seeded) -> String {
    odd.randomElement(using: &dice) ?? ""
  }
  private static func date(_ dice: inout Seeded) -> Date {
    Date(timeIntervalSinceReferenceDate: Double.random(in: -1e9...1e9, using: &dice))
  }
  private static func id(_ dice: inout Seeded) -> UUID {
    let (a, b) = (dice.next(), dice.next())
    return withUnsafeBytes(of: (a, b)) { $0.loadUnaligned(as: UUID.self) }
  }
  private static func decimal(_ dice: inout Seeded) -> Decimal {
    Decimal(Int.random(in: -99999...99999, using: &dice)) / 100
  }
  private static func some<T>(_ dice: inout Seeded, _ make: (inout Seeded) -> T) -> [T] {
    (0..<Int.random(in: 0..<4, using: &dice)).map { _ in make(&dice) }
  }
  private static func one<T: CaseIterable>(_ dice: inout Seeded, _ type: T.Type) -> T
  where T.AllCases.Index == Int { T.allCases[Int.random(in: 0..<T.allCases.count, using: &dice)] }

  private static func anything(_ dice: inout Seeded) -> KeptFiles {
    var all = KeptFiles()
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
        wish: maybe(&dice, words), wishAt: maybe(&dice, date), project: maybe(&dice, home))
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
