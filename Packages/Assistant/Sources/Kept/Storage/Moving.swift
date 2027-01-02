import Assistant
import Cards
import Foundation
import Together
import Vault

/// Every file that the one database is to take the place of, as they are at one moment.
public struct KeptFiles: Equatable {
  public var items: [KeptItem]
  public var projects: ProjectsFile
  public var notebooks: NotebooksFile
  public var arrivals: [Arrival]
  public var places: [Place]
  public var pockets: PocketsFile
  /// `shelves.json`: what the person calls the groups that things go to by themselves.
  public var called: [String: String]
  public var days: DaysFile
  public var remembered: Remembered

  public init(
    items: [KeptItem] = [], projects: ProjectsFile = .init(), notebooks: NotebooksFile = .init(),
    arrivals: [Arrival] = [], places: [Place] = [], pockets: PocketsFile = .init(),
    called: [String: String] = [:], days: DaysFile = .init(), remembered: Remembered = .init()
  ) {
    (self.items, self.projects, self.notebooks) = (items, projects, notebooks)
    (self.arrivals, self.places, self.pockets) = (arrivals, places, pockets)
    (self.called, self.days, self.remembered) = (called, days, remembered)
  }
}

/// The labels the app itself writes under. The ids are written down, so they stay as they are. The names are the
/// person's to change.
enum AppLabel: String, CaseIterable {
  case day, place, sort, link, text, note, summary, starts, ends, hours, went, saidAt, wentAt,
    picture
  case words, asked, shops, area, address, station, sure, done, answer, answeredAt, about
  case items, item, price, count, who, split, share
  /// An article is a table of pieces, each with one of a heading, words or a picture.
  case body, heading
  /// These came with the templates.
  case shop, money, payer, off, tax, closed, budget, due, with, doer
  static let ofTemplates: Set<AppLabel> = [
    .shop, .money, .payer, .off, .tax, .closed, .budget, .due, .with, .doer,
  ]

  var id: CardLabel.ID { "app/\(rawValue)" }
  var slot: Slot { Slot(id) }
  func slot(_ key: String) -> Slot { Slot(id, key) }

  var label: CardLabel {
    let (name, kind): (String, ValueKind) =
      switch self {
      case .day: ("日付", .when)
      case .place: ("場所", .place)
      case .sort: ("分類", .text)
      case .link: ("リンク", .link)
      case .text: ("本文", .text)
      case .note: ("メモ", .text)
      case .summary: ("要約", .text)
      case .starts: ("始まり", .when)
      case .ends: ("終わり", .when)
      case .hours: ("営業時間", .text)
      case .went: ("行った", .flag)
      case .saidAt: ("行ったと言った時", .when)
      case .wentAt: ("行った時", .when)
      case .picture: ("写真", .picture)
      case .words: ("写真の文字", .text)
      case .asked: ("頼んだ言葉", .text)
      case .shops: ("店", .card)
      case .area: ("地域", .text)
      case .address: ("住所", .text)
      case .station: ("駅", .text)
      case .sure: ("確か", .flag)
      case .done: ("済み", .flag)
      case .answer: ("答え", .text)
      case .answeredAt: ("答えた時", .when)
      case .about: ("について", .card)
      case .items: ("品目", .table)
      case .item: ("品名", .text)
      case .price: ("値段", .money)
      case .count: ("個数", .number)
      case .who: ("付ける人", .person)
      case .split: ("分担", .table)
      case .share: ("分担の額", .money)
      case .body: ("記事", .table)
      case .heading: ("見出し", .text)
      case .shop: ("店名", .text)
      case .money: ("金額", .money)
      case .payer: ("払った人", .person)
      case .off: ("値引き", .money)
      case .tax: ("税", .money)
      case .closed: ("休みの日", .text)
      case .budget: ("予算", .money)
      case .due: ("期限", .when)
      case .with: ("一緒に行く人", .person)
      case .doer: ("する人", .person)
      }
    return CardLabel(id: id, name: name, kind: kind)
  }
}

/// What the app says about a card or a pocket and shows under no label. Written down, so they stay as they are.
enum OwnSlot {
  static let at = Slot("at"), away = Slot("away"), isMoney = Slot("money")
  /// Which file it came from. It is here only until nothing is made from the old files any more.
  static let was = Slot("was")
  /// Those that the app may write for an agent, once it has made sure of what they say.
  static let written: Set<String> = [
    at.field, away.field, was.field, shop.field, memos,
  ]
  /// A thing points to each memo on it, by the id that others know the memo by.
  static let memos = "memos"
  static func memo(_ id: Article.Piece.ID) -> Slot { Slot(memos, id) }
  /// Where things of a sort go by themselves.
  static func gathers(_ usual: String) -> Slot { Slot("gathers", usual) }
  /// The id that the only shop of a thing goes by, which is on the thing itself.
  static let shop = Slot("shop")
  /// Which templates are used in a pocket.
  static func template(_ id: CardTemplate.ID) -> Slot { Slot("templates", id) }
}

/// What a card or a pocket was before. Written down. A memo was in none of the files, which is why they know nothing of it.
enum Was: String {
  case project, notebook, shelf, day, item, shop, entry, todo, plan, place, memo
  var value: Cards.Value { .text(rawValue) }
}

/// How a pocket looks and what is laid out in it, on this iPhone alone.
struct PocketRecord: Codable, Equatable {
  var look: PocketLook?
  var lay: PocketLay?
  var screens: [PocketScreen]?
  /// What the page shows, from the top. Nothing as long as the app lays it out by itself.
  var parts: [LaidPart]?
  /// The number at its head. Nothing for the one the app puts there.
  var tally: String?
}
/// How far the reading of something shared is, and what was read. What was read is here as it came: what the card says
/// may have been put right since.
struct ReadingRecord: Codable, Equatable {
  var state: KeptItem.State
  var tries: Int
  var next: Date?
  var preview: PagePreview?
  var finding: SharedFinding?
  var wordsInPicture: String?
  var shape: Double?
  var isPictured: Bool?
  /// The group the person said it is in.
  var shelf: String?
}
/// What brings a card up. Of two who share a card, each has their own.
struct CallRecord: Codable, Equatable {
  var cue: Cue
  var place: Card.ID?
  var at: Date?
  var event: String?
  var wish: String?
  var wishAt: Date?
}
/// Whether the person was at a place last.
struct InsideRecord: Codable, Equatable { var inside: Bool? }

extension KeptFiles {
  /// All of it in the new form. `group` is what the app calls the group that a thing in no project is in.
  public func moved(me: String = freshID(), group: (KeptItem) -> String) throws -> Vault.Contents {
    try moved(me: me, isShaped: true, group: group)
  }
  func moved(me: String, isShaped: Bool, group: (KeptItem) -> String) throws -> Vault.Contents {
    var moving = Moving(me: me, isShaped)
    try moving.move(self, books: notebooks.books, group)
    try moving.shelve(pockets)
    try moving.shelve(projects.deeds)
    try moving.shelve(days)
    try moving.shelve(remembered)
    if let (other, own) = Moving.otherOfMe(moving.catalog) {
      moving.catalog.merge(other, into: own)
    }
    moving.joinSames(notebooks.books)
    return moving.contents
  }
}

struct Moving {
  private let me: String
  private(set) var book: Book
  fileprivate(set) var catalog: Catalog
  private(set) var shelves: [Vault.Shelf: [Vault.Record]] = [:]
  private var people: [String: Person.ID] = [:]
  private(set) var groups: [String: Card.ID] = [:]
  /// Where each stands among those of its file. Where nothing is said, it is as they come.
  private let orders: [Card.ID: Decimal]
  /// What is kept already, whose cards of days and groups go on being used.
  private let before: Book?
  /// The only shop of a thing is on the thing itself, and there are templates. Before, each shop was a card.
  private let isShaped: Bool
  private let mine: Person

  var contents: Vault.Contents { .init(book: book, catalog: catalog, shelves: shelves) }

  // What the person is called where a receipt was split, in either language.
  private static let ownNames = ["自分", "Me"]

  init(me: String, _ isShaped: Bool) {
    (self.me, book, catalog, self.isShaped) = (me, Book(me: me), Catalog(me: me), isShaped)
    (orders, before, mine) = ([:], nil, Person(name: Self.ownNames[0], isMe: true))
  }
  /// For some of what is kept already, under the ids it goes by there.
  init(
    _ kept: Vault.Contents, _ groups: [String: Card.ID], _ orders: [Card.ID: Decimal],
    isShaped: Bool? = nil
  ) {
    self.init(me: kept.book.replica.me, kept, groups, orders, isShaped ?? kept.isShaped)
  }
  private init(
    me: String, _ kept: Vault.Contents, _ groups: [String: Card.ID], _ orders: [Card.ID: Decimal],
    _ isShaped: Bool
  ) {
    (self.me, book, catalog, self.isShaped) = (me, Book(me: me), Catalog(me: me), isShaped)
    (self.groups, self.orders, before) = (groups, orders, kept.book)
    let listed = kept.catalog.reading()
    for (id, name) in listed.everyone.sorted(by: { $0.key > $1.key }) { people[name] = id }
    let own = listed.everyone.keys.sorted().first {
      listed.everyone[$0] == Self.ownNames[0] && listed.person($0)?.isMe == true
    }
    mine = Person(id: own ?? UUID().uuidString, name: Self.ownNames[0], isMe: true)
  }

  mutating func move(
    _ files: KeptFiles, books: [Notebook], _ group: (KeptItem) -> String
  ) throws {
    for label in AppLabel.allCases where isShaped || !AppLabel.ofTemplates.contains(label) {
      catalog.set(label.label)
    }
    if isShaped { for own in OwnTemplate.allCases { catalog.set(own.template) } }
    catalog.set(mine)
    people[mine.name] = mine.id

    for (index, place) in files.places.enumerated() { try move(place, index) }
    for (index, project) in files.projects.projects.enumerated() { move(project, index) }
    for (index, notebook) in files.notebooks.books.enumerated() { move(notebook, index) }
    for (index, item) in files.items.enumerated() { try move(item, index, group) }
    for (usual, name) in files.called.sorted(by: { $0.key < $1.key }) {
      book.set(pocket(ofGroup: name), [OwnSlot.gathers(usual): .flag(true)])
    }
    let books = Dictionary(
      books.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for (index, entry) in files.notebooks.entries.enumerated() {
      move(entry, index, in: books[entry.notebook])
    }
    for (index, arrival) in files.arrivals.enumerated() { try move(arrival, index) }
  }
  mutating func shelve(_ pockets: PocketsFile) throws { try move(pockets) }
  mutating func shelve(_ deeds: [Deed]) throws {
    for deed in deeds { try put(deed, deed.id.uuidString, on: .deed) }
  }
  mutating func shelve(_ days: DaysFile) throws {
    for page in days.pages { try put(page, page.day, on: .day) }
  }
  mutating func shelve(_ remembered: Remembered) throws {
    for memory in remembered.memories { try put(memory, memory.id, on: .memory) }
    for form in remembered.forms { try put(form, form.id, on: .form) }
  }
  mutating func joinSames(_ books: [Notebook]) {
    for (from, to) in Self.sames(books, catalog).sorted(by: { $0.key < $1.key }) {
      catalog.merge(from, into: to)
    }
  }
  /// The person under the name they have in the other language. Nothing where nobody goes by it.
  static func otherOfMe(_ catalog: Catalog) -> (Person.ID, Person.ID)? {
    let listed = catalog.reading()
    let ids = ownNames.compactMap { name in
      listed.everyone.keys.sorted().first { listed.everyone[$0] == name }
    }
    return ids.count == 2 && listed.person(ids[1])?.isMe != true ? (ids[1], ids[0]) : nil
  }

  /// The labels that go by one name and hold one kind, and which of them stands for the others.
  static func sames(_ books: [Notebook], _ catalog: Catalog) -> [CardLabel.ID: CardLabel.ID] {
    var all: [(label: CardLabel, from: String)] = AppLabel.allCases.map { ($0.label, "app") }
    for book in books {
      all += book.fields.map {
        (CardLabel(id: $0.id.uuidString, name: $0.name, kind: $0.type.kind), book.id.uuidString)
      }
    }
    all += catalog.replica.items.keys.sorted().compactMap { id in
      ofFact(id).map { ($0, "facts") }
    }
    struct Key: Hashable {
      var name: String
      var kind: ValueKind
    }
    var sames: [CardLabel.ID: CardLabel.ID] = [:]
    for labels in Dictionary(grouping: all, by: { Key(name: $0.label.name, kind: $0.label.kind) })
      .values
    {
      // Two under one name in one pocket were made apart on purpose.
      let once = Dictionary(grouping: labels, by: \.from).filter { $0.value.count == 1 }
      let same = labels.filter { once[$0.from] != nil }
      for one in same.dropFirst() { sames[one.label.id] = same[0].label.id }
    }
    return sames
  }

  // MARK: What cards point to

  private mutating func person(_ name: String) -> Cards.Value {
    guard !name.isEmpty else { return .text("") }
    if let id = people[name] { return .person(id) }
    let person = Person(name: name)
    catalog.set(person)
    people[name] = person.id
    return .person(person.id)
  }
  private mutating func pocket(ofGroup name: String) -> Card.ID {
    if let id = groups[name] { return id }
    let id = UUID().uuidString
    book.set(
      id,
      [
        .name: .text(name), .pocket: .flag(true), OwnSlot.was: Was.shelf.value,
        .order: .number(Decimal(groups.count), unit: nil),
      ])
    groups[name] = id
    return id
  }
  /// The groups that are kept already have to be named here too, or a new name would not be heard of.
  mutating func name(_ group: String, _ id: Card.ID) {
    groups[group] = id
    book.set(id, [.name: .text(group), .pocket: .flag(true), OwnSlot.was: Was.shelf.value])
  }
  private mutating func put(_ thing: some Encodable, _ id: String, on shelf: Vault.Shelf) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let body = String(decoding: try encoder.encode(thing), as: UTF8.self)
    shelves[shelf, default: []].append(.init(id: id, body: body))
  }

  // MARK: Pockets

  private mutating func move(_ project: Project, _ index: Int) {
    let id = project.id.uuidString
    var values: [Slot: Cards.Value?] = [
      .name: .text(project.name), .pocket: .flag(true), OwnSlot.was: Was.project.value,
      OwnSlot.at: .instant(project.at),
      .order: place(index, id), OwnSlot.away: .flag(project.isPutAway),
    ]
    if let day = project.day {
      let card = dayCard(id)
      values[.date] = .card(card)
      book.set(
        card,
        [
          .home: .card(id), OwnSlot.was: Was.day.value,
          AppLabel.day.slot: .day(KeptItem.written(day)),
        ])
    }
    book.set(id, values)
  }

  private func dayCard(_ project: Card.ID) -> Card.ID {
    if case .card(let card) = before?.own(project)?[.date] { card } else { UUID().uuidString }
  }

  private mutating func move(_ notebook: Notebook, _ index: Int) {
    let id = notebook.id.uuidString
    book.set(
      id,
      [
        .name: .text(notebook.name), .pocket: .flag(true), OwnSlot.was: Was.notebook.value,
        OwnSlot.at: .instant(notebook.at), .order: place(index, id),
        OwnSlot.isMoney: .flag(notebook.isMoney), OwnSlot.template(id): .number(0, unit: nil),
      ])
    var fields = notebook.fields.enumerated().map { index, field in
      CardField(
        .init(field.id.uuidString), order: Decimal(index), isHidden: field.isHidden)
    }
    for field in notebook.fields {
      catalog.set(CardLabel(id: field.id.uuidString, name: field.name, kind: field.type.kind))
    }
    if notebook.isMoney {
      let paths: [CardField.Path] =
        [.init(AppLabel.items.id)]
        + [AppLabel.item, .price, .count, .who].map { .init(AppLabel.items.id, $0.id) }
      fields += paths.enumerated().map {
        CardField($1, order: Decimal(notebook.fields.count + $0))
      }
    }
    catalog.set(CardTemplate(id: id, name: notebook.name, fields: fields))
  }

  private mutating func move(_ pockets: PocketsFile) throws {
    let ids = pockets.pockets
    for old in ids.sorted() {
      let group =
        old.hasPrefix(PocketsFile.shelf) ? String(old.dropFirst(PocketsFile.shelf.count)) : nil
      try put(
        PocketRecord(
          look: pockets.looks[old], lay: pockets.lays[old], screens: pockets.screens[old],
          parts: pockets.laid[old], tally: pockets.tallies[old]),
        group.flatMap { groups[$0] } ?? old, on: .pocket)
    }
  }

  // MARK: Cards

  private mutating func move(_ place: Place, _ index: Int) throws {
    let id = Carried.card(ofPlace: place.id, of: me)
    book.set(
      id,
      [
        .name: .text(place.name), OwnSlot.was: Was.place.value, .order: self.place(index, id),
        AppLabel.place.slot: .place(latitude: place.latitude, longitude: place.longitude),
      ])
    try put(InsideRecord(inside: place.inside), id, on: .place)
  }

  private mutating func move(
    _ item: KeptItem, _ index: Int, _ group: (KeptItem) -> String
  ) throws {
    let id = item.id.uuidString
    let home = item.filed?.project.uuidString ?? pocket(ofGroup: group(item))
    var values: [Slot: Cards.Value?] = [
      .name: item.name.map { .text($0) }, .home: .card(home), OwnSlot.was: Was.item.value,
      OwnSlot.at: .instant(item.at), .order: place(index, id),
      AppLabel.sort.slot: item.filed?.kind.map { .text($0) },
      AppLabel.link.slot: item.link.map { .link($0) },
      AppLabel.text.slot: item.text.map { .text($0) },
      AppLabel.note.slot: item.note.map { .text($0) },
      AppLabel.went.slot: item.wasThere.map { .flag($0) },
      AppLabel.saidAt.slot: item.said.map { .instant($0) },
      AppLabel.wentAt.slot: item.went.map { .instant($0) },
    ]
    for (label, value) in [
      (AppLabel.summary, item.finding?.summary.map { Cards.Value.text($0) }),
      (.starts, item.finding?.starts.map { Self.value($0, .when) }),
      (.ends, item.finding?.ends.map { Self.value($0, .when) }),
      (.hours, item.finding?.hours.map { .text($0) }),
    ] {
      guard let value else { continue }
      values[label.slot] = value
      values[.source(of: label.slot)] = .text(Fact.Source.guessed.rawValue)
    }
    for (order, fact) in (item.filed?.facts ?? []).enumerated() {
      let value = Self.value(ofFact: fact.text)
      let label = self.label(ofFact: fact.name, value.kind ?? .text)
      values[Slot(label)] = value
      values[.source(of: Slot(label))] = .text(fact.source.rawValue)
      let field = CardField(.init(label), order: Decimal(order))
      values.merge(field.written.mapValues(Optional.some)) { $1 }
    }
    for (order, file) in item.pictures.enumerated() {
      values[AppLabel.picture.slot(Self.key(order))] = .picture(file)
    }
    if isShaped {
      values[.template] = OwnTemplate.of(item)?.value
      if item.shops.count > 1 {
        // The template has no such label, so this one card says that it does.
        values.merge(CardField(.init(AppLabel.shops.id)).written.mapValues(Optional.some)) { $1 }
      }
    }
    if isShaped, item.shops.count == 1 {
      let shop = item.shops[0]
      values[OwnSlot.shop] = .text(shop.id.uuidString)
      values[AppLabel.shop.slot] = .text(shop.name)
      values.merge(Self.values(of: shop)) { $1 }
    } else {
      for (order, shop) in item.shops.enumerated() {
        values[AppLabel.shops.slot(Self.key(order))] = .card(shop.id.uuidString)
        move(shop, in: home)
      }
    }
    book.set(id, values)
    try put(
      ReadingRecord(
        state: item.state, tries: item.tries, next: item.next, preview: item.preview,
        finding: item.finding, wordsInPicture: item.wordsInPicture, shape: item.shape,
        isPictured: item.isPictured, shelf: item.shelf), id, on: .reading)
  }

  /// One of several shops is a card beside what it was read from, which points to it.
  private mutating func move(_ shop: KeptItem.Shop, in home: Card.ID) {
    var values = Self.values(of: shop)
    (values[.name], values[.home]) = (.text(shop.name), .card(home))
    values[OwnSlot.was] = Was.shop.value
    if isShaped { values[.template] = OwnTemplate.shop.value }
    book.set(shop.id.uuidString, values)
  }
  private static func values(of shop: KeptItem.Shop) -> [Slot: Cards.Value?] {
    var values: [Slot: Cards.Value?] = [
      AppLabel.area.slot: shop.area.map { .text($0) },
      AppLabel.address.slot: shop.address.map { .text($0) },
      AppLabel.station.slot: shop.station.map { .text($0) },
      AppLabel.sure.slot: .flag(shop.isSure),
    ]
    if let latitude = shop.latitude, let longitude = shop.longitude {
      values[AppLabel.place.slot] = .place(latitude: latitude, longitude: longitude)
    }
    return values
  }

  private mutating func move(_ entry: Entry, _ index: Int, in notebook: Notebook?) {
    let home = entry.notebook.uuidString
    var values: [Slot: Cards.Value?] = [
      .home: .card(home), OwnSlot.was: Was.entry.value, .template: .text(home),
      OwnSlot.at: .instant(entry.at), .order: place(index, entry.id.uuidString),
      AppLabel.picture.slot(Self.key(0)): entry.picture.map { .picture($0) },
      AppLabel.words.slot: entry.wordsInPicture.map { .text($0) },
      AppLabel.asked.slot: entry.request.map { .text($0) },
    ]
    if let project = entry.project { values[.shown(in: project.uuidString)] = .flag(true) }
    var currency: String?
    let types = (notebook?.fields ?? []).map { ($0.id, $0.type.kind) }
    let kinds = Dictionary(types, uniquingKeysWith: { a, _ in a })
    for field in notebook?.fields ?? [] where currency == nil && field.type == .money {
      currency = entry.values[field.id].flatMap { Money($0.text) }?.currency
    }
    for (field, value) in entry.values.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
      let slot = Slot(field.uuidString)
      let kind = kinds[field] ?? .text
      values[slot] = kind == .person ? person(value.text) : Self.value(value.text, kind)
      values[.source(of: slot)] = .text(value.source.rawValue)
    }
    // The app shows them in yen where the entry says no currency.
    let money = { (amount: Decimal) in Cards.Value.money(amount, currency: currency ?? "JPY") }
    for (order, item) in (entry.items ?? []).enumerated() {
      let row = CardTable.Row(
        id: Self.row(order, item.id), order: Decimal(order),
        cells: [
          AppLabel.item.id: ["": .text(item.name)], AppLabel.price.id: ["": money(item.price)],
        ])
      values.merge(CardTable.written(row, under: AppLabel.items.id).mapValues(Optional.some)) { $1 }
    }
    for (order, share) in (entry.split ?? []).enumerated() {
      let row = CardTable.Row(
        id: Self.key(order), order: Decimal(order),
        cells: [
          AppLabel.who.id: ["": person(share.name)], AppLabel.share.id: ["": money(share.amount)],
        ])
      values.merge(CardTable.written(row, under: AppLabel.split.id).mapValues(Optional.some)) { $1 }
    }
    book.set(entry.id.uuidString, values)
  }

  private mutating func move(_ arrival: Arrival, _ index: Int) throws {
    let id = arrival.id.uuidString
    let isTodo = arrival.starts == nil
    book.set(
      id,
      [
        .name: .text(arrival.title), .home: arrival.project.map { .card($0.uuidString) },
        OwnSlot.was: (isTodo ? Was.todo : .plan).value, .order: place(index, id),
        .template: isShaped ? (isTodo ? OwnTemplate.todo : .plan).value : nil,
        AppLabel.starts.slot: arrival.starts.map { .instant($0) },
        // The app takes a thing to do as done whichever way it was answered.
        AppLabel.done.slot: isTodo ? .flag(arrival.answer != nil) : nil,
        AppLabel.answer.slot: arrival.answer.map { .text($0.rawValue) },
        AppLabel.answeredAt.slot: arrival.answered.map { .instant($0) },
        AppLabel.about.slot: arrival.kept.map { .card($0.uuidString) },
        AppLabel.link.slot: arrival.link.map { .link($0) },
      ])
    try put(
      CallRecord(
        cue: arrival.cue, place: arrival.place.map { Carried.card(ofPlace: $0, of: me) },
        at: arrival.at, event: arrival.event, wish: arrival.wish, wishAt: arrival.wishAt),
      id, on: .call)
  }

  // MARK: One value

  private func place(_ index: Int, _ id: Card.ID) -> Cards.Value {
    .number(orders[id] ?? Decimal(index), unit: nil)
  }
  /// Keys are put in order as words are.
  private static func key(_ index: Int) -> String { String(format: "%04d", index) }
  /// The ids of what was read off a receipt may be there twice.
  private static func row(_ index: Int, _ id: String) -> String { "\(key(index)).\(id)" }

  /// What was written down of a thing in a project may be an amount in one and words in another, so each kind has a
  /// label of its own under the same name.
  private mutating func label(ofFact name: String, _ kind: ValueKind) -> CardLabel.ID {
    let id = "fact/\(kind.rawValue)/\(name)"
    if catalog.replica.items[id] == nil {
      catalog.set(CardLabel(id: id, name: name, kind: kind))
    }
    return id
  }
  private static func ofFact(_ id: String) -> CardLabel? {
    let parts = id.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0] == "fact", let kind = ValueKind(rawValue: String(parts[1]))
    else { return nil }
    return CardLabel(id: id, name: String(parts[2]), kind: kind)
  }
  private static func value(ofFact text: String) -> Cards.Value {
    [ValueKind.money, .when].lazy.map { value(text, $0) }.first { $0.kind != .text } ?? .text(text)
  }
  /// Words that are not of the kind stay as they are, for the person to look at.
  static func value(_ text: String, _ kind: ValueKind) -> Cards.Value {
    switch kind {
    case .money:
      if let money = Money(text) { return .money(money.amount, currency: money.currency) }
    case .number:
      if text.wholeMatch(of: /-?(0|[1-9][0-9]*)(\.[0-9]+)?/) != nil,
        case .number(let number, _) = Cards.Value(written: "number|\(text)|")
      {
        return .number(number, unit: nil)
      }
    case .when:
      let kind = text.utf8.count == 10 ? "day" : "moment"
      let found = Cards.Value(written: "\(kind)|\(text)")
      // What follows a line would be taken for the clocks a time is on.
      if found.kind == .when, !text.contains("|") { return found }
    case .place: if !text.isEmpty { return .spot(text) }
    default: break
    }
    return .text(text)
  }
}

extension FieldType {
  var kind: ValueKind {
    switch self {
    case .text: .text
    case .number: .number
    case .money: .money
    case .moment: .when
    case .place: .place
    case .person: .person
    }
  }
  init?(_ kind: ValueKind) {
    guard let type = Self.allCases.first(where: { $0.kind == kind }) else { return nil }
    self = type
  }
}
