import Assistant
import Cards
import Foundation
import Vault

extension KeptFiles {
  /// The files again, made from the new form alone, to see that nothing was lost on the way. What lacks something that
  /// a file asks for is left out, and so shows as missing.
  public init(_ contents: Vault.Contents) throws {
    self = try MovingBack(contents).files()
  }

  /// The same, with what says the same written in one way: an amount or a number without the zeros around it, no list
  /// for one with nothing in it, and the day of a project without the time, which was never the person's to choose.
  public var evened: KeptFiles {
    var files = self
    for index in items.indices {
      files.items[index].filed?.facts = (items[index].filed?.facts ?? []).map {
        Fact(name: $0.name, text: Self.even($0.text), source: $0.source)
      }
    }
    for (index, project) in projects.projects.enumerated() {
      files.projects.projects[index].day = project.day.map {
        KeptItem.calendar.startOfDay(for: $0)
      }
    }
    let types = Dictionary(
      notebooks.books.flatMap(\.fields).map { ($0.id, $0.type) }, uniquingKeysWith: { a, _ in a })
    for (index, entry) in notebooks.entries.enumerated() {
      if entry.items == [] { files.notebooks.entries[index].items = nil }
      if entry.split == [] { files.notebooks.entries[index].split = nil }
      for (field, value) in entry.values {
        let text =
          switch types[field] {
          case .money: Self.even(value.text)
          case .number: Self.evenNumber(value.text)
          default: value.text
          }
        files.notebooks.entries[index].values[field]?.text = text
      }
    }
    return files
  }
  private static func even(_ text: String) -> String {
    Money(text).map { "\($0.amount) \($0.currency)" } ?? text
  }
  private static func evenNumber(_ text: String) -> String {
    guard text.wholeMatch(of: /-?(0|[1-9][0-9]*)(\.[0-9]+)?/) != nil,
      case .number(let number, _) = Cards.Value(written: "number|\(text)|")
    else { return text }
    return "\(number)"
  }
}

private struct MovingBack {
  private let now: Book.Reading
  private let listed: Catalog.Reading
  private let shelves: [Vault.Shelf: [Vault.Record]]
  private let me: String
  /// The cards that came from each file, in the order they were in there.
  private let kinds: [String: [Card]]

  init(_ contents: Vault.Contents) {
    (now, listed) = (contents.book.reading(), contents.catalog.reading())
    (shelves, me) = (contents.shelves, contents.book.replica.me)
    kinds = Dictionary(grouping: now.cards.values) { Self.words($0[OwnSlot.was]) ?? "" }
      .mapValues { cards in
        cards.map { (Self.number($0[.order]) ?? 0, $0) }
          .sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map(\.1)
      }
  }

  func files() throws -> KeptFiles {
    let readings: [String: ReadingRecord] = try records(.reading)
    let calls: [String: CallRecord] = try records(.call)
    let insides: [String: InsideRecord] = try records(.place)
    var files = KeptFiles(
      items: of(.item).compactMap { item($0, readings[$0.id]) },
      projects: ProjectsFile(
        projects: of(.project).compactMap(project), deeds: try list(.deed).map(\.1)),
      notebooks: NotebooksFile(
        books: of(.notebook).compactMap(notebook), entries: of(.entry).compactMap(entry)),
      arrivals: (of(.todo) + of(.plan)).sorted {
        (Self.number($0[.order]) ?? 0) < (Self.number($1[.order]) ?? 0)
      }.compactMap { arrival($0, calls[$0.id]) },
      places: of(.place).compactMap { place($0, insides[$0.id]) },
      days: DaysFile(pages: try list(.day).map(\.1)),
      remembered: Remembered(
        memories: try list(.memory).map(\.1), forms: try list(.form).map(\.1)))
    let groups = Dictionary(uniqueKeysWithValues: of(.shelf).map { ($0.id, $0.name ?? "") })
    for card in of(.shelf) {
      for usual in card.all("gathers").keys { files.called[usual] = card.name }
    }
    for (id, record) in try list(.pocket) as [(String, PocketRecord)] {
      let old = groups[id].map { PocketsFile.shelf + $0 } ?? id
      files.pockets.looks[old] = record.look
      files.pockets.lays[old] = record.lay
      files.pockets.screens[old] = record.screens
      files.pockets.laid[old] = record.parts
      files.pockets.tallies[old] = record.tally
    }
    return files
  }

  private func of(_ was: Was) -> [Card] { kinds[was.rawValue] ?? [] }
  private func list<T: Decodable>(_ shelf: Vault.Shelf) throws -> [(String, T)] {
    try (shelves[shelf] ?? []).map {
      ($0.id, try JSONDecoder().decode(T.self, from: Data($0.body.utf8)))
    }
  }
  private func records<T: Decodable>(_ shelf: Vault.Shelf) throws -> [String: T] {
    Dictionary(try list(shelf), uniquingKeysWith: { a, _ in a })
  }

  // MARK: One of each

  private func project(_ card: Card) -> Project? {
    guard let id = UUID(uuidString: card.id), let at = date(card[OwnSlot.at]), let name = card.name,
      let isPutAway = flag(card[OwnSlot.away])
    else { return nil }
    let day = pointed(card[.date]).flatMap(now.card).flatMap {
      words($0[AppLabel.day.slot])
    }
    return Project(
      id: id, at: at, name: name, day: day.flatMap { KeptItem.day($0)?.date }, isPutAway: isPutAway)
  }

  private func notebook(_ card: Card) -> Notebook? {
    guard let id = UUID(uuidString: card.id), let at = date(card[OwnSlot.at]), let name = card.name,
      let isMoney = flag(card[OwnSlot.isMoney]), let template = listed.templates[card.id]
    else { return nil }
    let fields = template.fields.compactMap { field -> Field? in
      guard let id = UUID(uuidString: field.path.label), field.path.column == nil,
        let name = listed.ownName(of: field.path.label),
        let type = listed.label(field.path.label).flatMap({ FieldType($0.kind) })
      else { return nil }
      return Field(id: id, name: name, type: type, isHidden: field.isHidden)
    }
    return Notebook(id: id, at: at, name: name, isMoney: isMoney, fields: fields)
  }

  private func place(_ card: Card, _ record: InsideRecord?) -> Place? {
    guard let name = card.name, let spot = spot(card[AppLabel.place.slot]), let record else {
      return nil
    }
    return Place(
      id: place(card.id), name: name, latitude: spot.0, longitude: spot.1, inside: record.inside)
  }
  /// The id as the files have it, where everyone's home is `home`.
  private func place(_ id: Card.ID) -> String {
    [Place.home, Place.car].first { id == Carried.card(ofPlace: $0, of: me) } ?? id
  }

  private func item(_ card: Card, _ record: ReadingRecord?) -> KeptItem? {
    // A shop that became a thing of its own was never read.
    let record =
      record
      ?? (card[OwnSlot.shop] == nil
        ? nil : ReadingRecord(state: .found, tries: 0, shape: nil, isPictured: nil))
    guard let id = UUID(uuidString: card.id), let at = date(card[OwnSlot.at]), let record,
      let home = pointed(card[.home])
    else { return nil }
    var item = KeptItem(
      id: id, at: at, link: link(card[AppLabel.link.slot]), text: words(card[AppLabel.text.slot]),
      note: words(card[AppLabel.note.slot]), preview: record.preview, pictures: pictures(card),
      state: record.state, finding: record.finding,
      shops: ownShop(card).map { [$0] }
        ?? inOrder(card, .shops).compactMap { pointed($0).flatMap(now.card).flatMap(shop) })
    if now.card(home)?[OwnSlot.was] != Was.shelf.value, let project = UUID(uuidString: home) {
      item.filed = Filed(
        project: project, kind: words(card[AppLabel.sort.slot]), facts: facts(card))
    }
    (item.tries, item.next, item.shape) = (record.tries, record.next, record.shape)
    (item.wordsInPicture, item.isPictured) = (record.wordsInPicture, record.isPictured)
    (item.shelf, item.wasThere) = (record.shelf, flag(card[AppLabel.went.slot]))
    (item.said, item.went) = (
      date(card[AppLabel.saidAt.slot]), date(card[AppLabel.wentAt.slot])
    )
    return item
  }
  private func facts(_ card: Card) -> [Fact] {
    CardField.all(in: card.values).compactMap { field in
      let slot = Slot(field.path.label)
      guard let name = listed.ownName(of: field.path.label), let text = words(card[slot]),
        let source = words(card[.source(of: slot)]).flatMap(Fact.Source.init)
      else { return nil }
      return Fact(name: name, text: text, source: source)
    }
  }
  /// The only shop of a thing, which is on the thing itself.
  private func ownShop(_ card: Card) -> KeptItem.Shop? {
    guard let id = words(card[OwnSlot.shop]), let name = words(card[AppLabel.shop.slot]) else {
      return nil
    }
    return shop(card, id, name)
  }
  private func shop(_ card: Card) -> KeptItem.Shop? {
    card.name.flatMap { shop(card, card.id, $0) }
  }
  private func shop(_ card: Card, _ id: String, _ name: String) -> KeptItem.Shop? {
    guard let id = UUID(uuidString: id),
      let isSure = flag(card[AppLabel.sure.slot])
    else { return nil }
    let spot = spot(card[AppLabel.place.slot])
    return KeptItem.Shop(
      id: id, name: name, area: words(card[AppLabel.area.slot]),
      address: words(card[AppLabel.address.slot]), station: words(card[AppLabel.station.slot]),
      latitude: spot?.0, longitude: spot?.1, isSure: isSure)
  }

  private func entry(_ card: Card) -> Entry? {
    guard let id = UUID(uuidString: card.id), let at = date(card[OwnSlot.at]),
      let notebook = pointed(card[.home]).flatMap(UUID.init)
    else { return nil }
    var values: [Field.ID: Kept.Value] = [:]
    for (written, source) in card.all("source") {
      guard let field = UUID(uuidString: written), let text = words(card[written]),
        let source = words(source).flatMap(Kept.Value.Source.init)
      else { continue }
      values[field] = Kept.Value(text: text, source: source)
    }
    let items = card.table(AppLabel.items.id).rows.compactMap { row -> Entry.Item? in
      // Before the first dot is only its place.
      guard let dot = row.id.unicodeScalars.firstIndex(of: "."),
        let name = words(row.cells[AppLabel.item.id]?[""]),
        let price = Self.number(row.cells[AppLabel.price.id]?[""])
      else { return nil }
      let id = row.id.unicodeScalars[row.id.unicodeScalars.index(after: dot)...]
      return Entry.Item(id: String(Substring(id)), name: name, price: price)
    }
    let split = card.table(AppLabel.split.id).rows.compactMap { row -> Entry.Share? in
      guard let name = words(row.cells[AppLabel.who.id]?[""]),
        let amount = Self.number(row.cells[AppLabel.share.id]?[""])
      else { return nil }
      return Entry.Share(name: name, amount: amount)
    }
    return Entry(
      id: id, at: at, notebook: notebook, values: values, picture: pictures(card).first,
      wordsInPicture: words(card[AppLabel.words.slot]), request: words(card[AppLabel.asked.slot]),
      items: items.isEmpty ? nil : items, split: split.isEmpty ? nil : split,
      project: card.all("shown").keys.min().flatMap { UUID(uuidString: $0) })
  }

  private func arrival(_ card: Card, _ record: CallRecord?) -> Arrival? {
    guard let id = UUID(uuidString: card.id), let title = card.name, let record else { return nil }
    return Arrival(
      id: id, title: title, cue: record.cue, place: record.place.map(place), at: record.at,
      event: record.event, starts: date(card[AppLabel.starts.slot]),
      answer: words(card[AppLabel.answer.slot]).flatMap(Arrival.Answer.init),
      answered: date(card[AppLabel.answeredAt.slot]),
      kept: pointed(card[AppLabel.about.slot]).flatMap(UUID.init), wish: record.wish,
      wishAt: record.wishAt, project: pointed(card[.home]).flatMap(UUID.init),
      link: link(card[AppLabel.link.slot]))
  }

  // MARK: One value

  private func words(_ value: Cards.Value?) -> String? {
    if case .person(let who) = value { listed.ownName(of: who) } else { Self.words(value) }
  }
  private static func words(_ value: Cards.Value?) -> String? {
    if case .spot(let name) = value { name } else { value.flatMap(Carried.words) }
  }
  private static func number(_ value: Cards.Value?) -> Decimal? {
    switch value {
    case .number(let number, _), .money(let number, _): number
    default: nil
    }
  }
  private func date(_ value: Cards.Value?) -> Date? {
    if case .instant(let date) = value { date } else { nil }
  }
  private func flag(_ value: Cards.Value?) -> Bool? {
    if case .flag(let isOn) = value { isOn } else { nil }
  }
  private func link(_ value: Cards.Value?) -> URL? {
    if case .link(let link) = value { link } else { nil }
  }
  private func pointed(_ value: Cards.Value?) -> Card.ID? {
    if case .card(let id) = value { id } else { nil }
  }
  private func spot(_ value: Cards.Value?) -> (Double, Double)? {
    if case .place(let latitude, let longitude) = value { (latitude, longitude) } else { nil }
  }
  private func inOrder(_ card: Card, _ label: AppLabel) -> [Cards.Value] {
    card.all(label.id).sorted { $0.key < $1.key }.map(\.value)
  }
  private func pictures(_ card: Card) -> [String] {
    inOrder(card, .picture).compactMap { if case .picture(let file) = $0 { file } else { nil } }
  }
}
