import Assistant
import Cards
import Foundation
import Together

/// The files the app keeps things in, as they are at one moment.
public nonisolated struct KeptFiles: Sendable {
  public var items: [KeptItem]
  public var projects: ProjectsFile
  public var notebooks: NotebooksFile
  public var arrivals: [Arrival]
  public var places: [Place]

  public init(
    items: [KeptItem] = [], projects: ProjectsFile = ProjectsFile(),
    notebooks: NotebooksFile = NotebooksFile(), arrivals: [Arrival] = [], places: [Place] = []
  ) {
    (self.items, self.projects, self.notebooks) = (items, projects, notebooks)
    (self.arrivals, self.places) = (arrivals, places)
  }
}

/// `book.json`: what the files hold, brought into one book. The files are what counts, and the app reads only them.
public nonisolated struct Carried: Codable, Equatable, Sendable {
  /// How far the reading of something shared is, and what was read. It is this iPhone's own work, and no one's to see.
  public struct Look: Codable, Equatable, Sendable {
    public var state: KeptItem.State
    public var tries: Int
    public var next: Date?
    public var preview: PagePreview?
    public var finding: SharedFinding?
    public var wordsInPicture: String?
    public var shape: Double?
    public var isPictured: Bool?
  }
  /// What brings a card up. Two people who share a card each have their own.
  public struct Call: Codable, Equatable, Sendable {
    public var cue: Cue
    /// The card of a place.
    public var place: Card.ID?
    public var at: Date?
    public var event: String?
    public var wish: String?
    public var wishAt: Date?
  }

  public private(set) var book: Book
  public private(set) var looks: [Card.ID: Look] = [:]
  public private(set) var calls: [Card.ID: Call] = [:]
  /// The places the person was in or out of last.
  public private(set) var isInside: [Card.ID: Bool] = [:]
  public private(set) var deeds: [Deed] = []

  public init(me: String = freshID()) { book = Book(me: me) }
  public init(_ files: KeptFiles, me: String) {
    self.init(me: me)
    update(files)
  }

  /// Writes down what is different from last time. A card the files no longer have goes with all that was on it, which
  /// is right only as long as nobody is told of these cards.
  public mutating func update(_ files: KeptFiles) {
    let old = book.reading().cards
    var new = Wanted(me: book.me, old: old)
    new.carry(files)
    (looks, calls, isInside, deeds) = (new.looks, new.calls, new.isInside, files.projects.deeds)
    // One that moved is written anew, or the book would work out for each who sees it.
    let moved = new.values.filter { id, values in
      old[id].map { $0[.home] != values[.home] } ?? false
    }
    book.discard(Set(old.keys.filter { new.values[$0] == nil }).union(moved.keys))
    for (id, values) in new.values.sorted(by: { $0.key < $1.key }) {
      let before = moved[id] == nil ? old[id]?.values ?? [:] : [:]
      var changes = values.filter { before[$0.key] != $0.value }.mapValues(Optional.some)
      for slot in before.keys where values[slot] == nil { changes[slot] = .some(nil) }
      if !changes.isEmpty { book.set(id, changes) }
    }
  }

  /// Everyone has a place called `home`. Of two people who show each other cards, each keeps their own.
  static func card(ofPlace id: String, of me: String) -> Card.ID {
    [Place.home, Place.car].contains(id) ? "\(id)@\(me)" : id
  }

  /// A name of someone's own is a key, so that it is never taken for one of the app's fields.
  static func slot(ofFact name: String) -> Slot {
    Filed.names.contains(name) ? Slot(name) : Slot("こと", name)
  }

  /// Keys are put in order as words are.
  static func key(_ index: Int) -> String { String(format: "%04d", index) }

  /// The words as an amount, a number, a day or a time, where they are nothing but that. Any others stay as they are.
  static func read(_ words: String, isNumber: Bool = false) -> Cards.Value {
    // Of a day only the whole one, since 1200 is no year.
    let kinds =
      ["money", "moment"] + (words.utf8.count == 10 ? ["day"] : [])
      + (isNumber && words.wholeMatch(of: /-?(0|[1-9][0-9]*)(\.[0-9]+)?/) != nil ? ["number"] : [])
    for kind in kinds {
      // An amount has its currency after a space.
      let text = kind == "money" ? words.replacing(" ", with: "|") : words
      if kind == "money", Money(words) == nil { continue }
      let found = Cards.Value(written: "\(kind)|\(text)")
      if case .unknown = found { continue }
      return found
    }
    return .text(words)
  }
  static func words(_ value: Cards.Value) -> String? {
    switch value {
    case .text(let words), .day(let words), .moment(let words, _): words
    case .money(let amount, let currency): "\(amount) \(currency)"
    case .number(let number, nil): "\(number)"
    default: nil
    }
  }
}

/// The cards as the files say they are to be.
private nonisolated struct Wanted {
  let me: String
  let old: [Card.ID: Card]
  var values: [Card.ID: [Slot: Cards.Value]] = [:]
  var looks: [Card.ID: Carried.Look] = [:]
  var calls: [Card.ID: Carried.Call] = [:]
  var isInside: [Card.ID: Bool] = [:]

  init(me: String, old: [Card.ID: Card]) { (self.me, self.old) = (me, old) }

  mutating func carry(_ files: KeptFiles) {
    for (index, place) in files.places.enumerated() { carry(place, Decimal(index), of: me) }
    for project in files.projects.projects { carry(project) }
    for notebook in files.notebooks.books { carry(notebook) }
    for item in files.items { carry(item) }
    let types = Dictionary(
      files.notebooks.books.flatMap(\.fields).map { ($0.id, $0.type) }, uniquingKeysWith: { $1 })
    for entry in files.notebooks.entries { carry(entry, types) }
    for arrival in files.arrivals { carry(arrival, of: me) }
    for list in [
      files.projects.projects.map(\.id), files.notebooks.books.map(\.id), files.items.map(\.id),
      files.notebooks.entries.map(\.id), files.arrivals.map(\.id),
    ] { putInOrder(list.map(\.uuidString)) }
  }

  private mutating func set(_ id: Card.ID, _ new: [Slot: Cards.Value?]) {
    values[id, default: [:]].merge(new.compactMapValues(\.self)) { $1 }
  }
  private mutating func set(_ column: Column, in note: Card.ID) { set(note, column.written) }

  /// Those that already stand in order keep their place, so that one put in is one word and not one on every card.
  private mutating func putInOrder(_ ids: [Card.ID]) {
    var places: [Decimal?] = ids.map {
      if case .number(let place, _) = old[$0]?["order"] { place } else { nil }
    }
    var next: Decimal?
    for index in places.indices.reversed() {
      if let place = places[index], next.map({ place < $0 }) ?? true {
        next = place
      } else {
        places[index] = nil
      }
    }
    // The first one that has a place after each.
    var after: [Decimal?] = []
    next = nil
    for place in places.reversed() {
      after.append(next)
      next = place ?? next
    }
    after.reverse()
    var last: Decimal?
    for index in places.indices {
      let place =
        places[index]
        ?? {
          switch (last, after[index]) {
          case (let last?, let next?): (last + next) / 2
          case (let last?, nil): last + 1
          case (nil, let next?): next - 1
          case (nil, nil): 0
          }
        }()
      // There is no room left between two, or only with more digits than can be written down.
      let isWritable =
        Cards.Value(written: Cards.Value.number(place, unit: nil).written)
        == .number(place, unit: nil)
      if !isWritable || last.map({ place <= $0 }) ?? false
        || places[index] == nil && after[index].map({ place >= $0 }) ?? false
      {
        return number(ids)
      }
      (places[index], last) = (place, place)
    }
    for (id, place) in zip(ids, places) {
      values[id]?[Slot("order")] = place.map { .number($0, unit: nil) }
    }
  }
  private mutating func number(_ ids: [Card.ID]) {
    for (index, id) in ids.enumerated() {
      values[id]?[Slot("order")] = .number(Decimal(index), unit: nil)
    }
  }

  private mutating func carry(_ place: Place, _ order: Decimal, of me: String) {
    let id = Carried.card(ofPlace: place.id, of: me)
    set(
      id,
      [
        .name: .text(place.name), .kind: .text("場所"),
        Slot("order"): .number(order, unit: nil),
        Slot("位置"): .place(latitude: place.latitude, longitude: place.longitude),
      ])
    isInside[id] = place.inside
  }

  private mutating func carry(_ project: Project) {
    set(
      project.id.uuidString,
      [
        .name: .text(project.name), .kind: .text("ノート"), Slot("作った時"): .instant(project.at),
        Slot("日付"): project.day.map { .day(KeptItem.written($0)) },
        Slot("しまった"): .flag(project.isPutAway),
      ])
  }

  private mutating func carry(_ notebook: Notebook) {
    let id = notebook.id.uuidString
    set(
      id,
      [
        .name: .text(notebook.name), .kind: .text("ノート"), Slot("作った時"): .instant(notebook.at),
        Slot("お金"): .flag(notebook.isMoney),
      ])
    for (index, field) in notebook.fields.enumerated() {
      set(
        Column(
          id: field.id.uuidString, name: field.name, type: field.type.rawValue,
          isHidden: field.isHidden, order: Decimal(index)), in: id)
    }
  }

  private mutating func carry(_ item: KeptItem) {
    let id = item.id.uuidString
    var values: [Slot: Cards.Value?] = [
      .name: item.name.map { .text($0) }, .kind: .text("もの"), Slot("作った時"): .instant(item.at),
      .home: item.filed.map { .card($0.project.uuidString) },
      Slot("分類"): item.filed?.kind.map { .text($0) }, Slot("棚"): item.shelf.map { .text($0) },
      Slot("リンク"): item.link.map { .link($0) }, Slot("本文"): item.text.map { .text($0) },
      Slot("メモ"): item.note.map { .text($0) },
      Slot("要約"): item.finding?.summary.map { .text($0) },
      Slot("始まり"): item.finding?.starts.map { Carried.read($0) },
      Slot("終わり"): item.finding?.ends.map { Carried.read($0) },
      Slot("営業時間"): item.finding?.hours.map { .text($0) },
      Slot("行った"): item.wasThere.map { .flag($0) },
      Slot("行ったと言った時"): item.said.map { .instant($0) },
      Slot("行った時"): item.went.map { .instant($0) },
    ]
    // What the companion read is no word of the person's, and says so.
    for name in ["要約", "始まり", "終わり", "営業時間"] where (values[Slot(name)] ?? nil) != nil {
      values[.source(of: Slot(name))] = .text(Fact.Source.guessed.rawValue)
    }
    for (index, fact) in (item.filed?.facts ?? []).enumerated() {
      let slot = Carried.slot(ofFact: fact.name)
      if slot.key != "" { values[Slot("ことの順", slot.key)] = .number(Decimal(index), unit: nil) }
      values[slot] = Carried.read(fact.text)
      values[.source(of: slot)] = .text(fact.source.rawValue)
    }
    for (index, file) in item.pictures.enumerated() {
      values[Slot("写真", Carried.key(index))] = .picture(file)
    }
    set(id, values)
    for (index, shop) in item.shops.enumerated() { carry(shop, Decimal(index), in: id) }
    looks[id] = Carried.Look(
      state: item.state, tries: item.tries, next: item.next, preview: item.preview,
      finding: item.finding, wordsInPicture: item.wordsInPicture, shape: item.shape,
      isPictured: item.isPictured)
  }

  private mutating func carry(_ shop: KeptItem.Shop, _ order: Decimal, in item: Card.ID) {
    var values: [Slot: Cards.Value?] = [
      .name: .text(shop.name), .kind: .text("店"), .home: .card(item),
      Slot("order"): .number(order, unit: nil), Slot("地域"): shop.area.map { .text($0) },
      Slot("住所"): shop.address.map { .text($0) }, Slot("駅"): shop.station.map { .text($0) },
      Slot("確か"): .flag(shop.isSure),
    ]
    if let latitude = shop.latitude, let longitude = shop.longitude {
      values[Slot("位置")] = .place(latitude: latitude, longitude: longitude)
    }
    set(shop.id.uuidString, values)
  }

  private mutating func carry(_ entry: Entry, _ types: [Field.ID: FieldType]) {
    var values: [Slot: Cards.Value?] = [
      .kind: .text("記録"), .home: .card(entry.notebook.uuidString),
      Slot("作った時"): .instant(entry.at),
      Slot("写真", Carried.key(0)): entry.picture.map { .picture($0) },
      Slot("写真の文字"): entry.wordsInPicture.map { .text($0) },
      Slot("頼んだ言葉"): entry.request.map { .text($0) },
    ]
    if let project = entry.project { values[.shown(in: project.uuidString)] = .flag(true) }
    for (field, value) in entry.values {
      let slot = Slot(field.uuidString)
      values[slot] = Carried.read(value.text, isNumber: types[field] == .number)
      values[.source(of: slot)] = .text(value.source.rawValue)
    }
    for (index, item) in (entry.items ?? []).enumerated() {
      let key = Carried.key(index)
      values[Slot("明細の番号", key)] = .text(item.id)
      values[Slot("明細の名前", key)] = .text(item.name)
      values[Slot("明細の額", key)] = .number(item.price, unit: nil)
    }
    for (index, share) in (entry.split ?? []).enumerated() {
      let key = Carried.key(index)
      values[Slot("分担の人", key)] = .text(share.name)
      values[Slot("分担の額", key)] = .number(share.amount, unit: nil)
    }
    set(entry.id.uuidString, values)
  }

  private mutating func carry(_ arrival: Arrival, of me: String) {
    let id = arrival.id.uuidString
    set(
      id,
      [
        .name: .text(arrival.title), .kind: .text(arrival.starts == nil ? "やること" : "予定"),
        .home: arrival.project.map { .card($0.uuidString) },
        Slot("始まる時"): arrival.starts.map { .instant($0) },
        Slot("について"): arrival.kept.map { .card($0.uuidString) },
        Slot("答え"): arrival.answer.map { .text($0.rawValue) },
        Slot("答えた時"): arrival.answered.map { .instant($0) },
      ])
    calls[id] = Carried.Call(
      cue: arrival.cue, place: arrival.place.map { Carried.card(ofPlace: $0, of: me) },
      at: arrival.at,
      event: arrival.event,
      wish: arrival.wish, wishAt: arrival.wishAt)
  }
}
