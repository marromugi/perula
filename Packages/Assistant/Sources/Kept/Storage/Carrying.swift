import Assistant
import Cards
import Foundation

/// What was kept in a file for each kind of thing, brought into one book. Nothing in the app uses it yet.
public struct Carried: Equatable {
  /// How far the reading of something shared is, and what was read. It is this iPhone's own work, and no one's to see.
  public struct Look: Equatable {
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
  public struct Call: Equatable {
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

  public init(
    _ items: [KeptItem], _ projects: ProjectsFile, _ notebooks: NotebooksFile,
    _ arrivals: [Arrival], _ places: [Place], me: String
  ) {
    book = Book(me: me)
    for place in places { carry(place, of: me) }
    for project in projects.projects { carry(project) }
    for notebook in notebooks.books { carry(notebook) }
    for item in items { carry(item) }
    for entry in notebooks.entries { carry(entry) }
    for arrival in arrivals { carry(arrival, of: me) }
    deeds = projects.deeds
  }

  /// Everyone has a place called `home`. Of two people who show each other cards, each keeps their own.
  static func card(ofPlace id: String, of me: String) -> Card.ID {
    [Place.home, Place.car].contains(id) ? "\(id)@\(me)" : id
  }

  private mutating func carry(_ place: Place, of me: String) {
    let id = Self.card(ofPlace: place.id, of: me)
    book.set(
      id,
      [
        .name: .text(place.name), .kind: .text("場所"),
        Slot("位置"): .place(latitude: place.latitude, longitude: place.longitude),
      ])
    isInside[id] = place.inside
  }

  private mutating func carry(_ project: Project) {
    book.set(
      project.id.uuidString,
      [
        .name: .text(project.name), .kind: .text("ノート"), Slot("作った時"): .instant(project.at),
        Slot("日付"): project.day.map { .day(KeptItem.written($0)) },
        Slot("しまった"): .flag(project.isPutAway),
      ])
  }

  private mutating func carry(_ notebook: Notebook) {
    let id = notebook.id.uuidString
    book.set(
      id,
      [
        .name: .text(notebook.name), .kind: .text("ノート"), Slot("作った時"): .instant(notebook.at),
        Slot("お金"): .flag(notebook.isMoney),
      ])
    for (index, field) in notebook.fields.enumerated() {
      book.set(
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
      Slot("始まり"): item.finding?.starts.map(Self.read),
      Slot("終わり"): item.finding?.ends.map(Self.read),
      Slot("営業時間"): item.finding?.hours.map { .text($0) },
      Slot("行った"): item.wasThere.map { .flag($0) },
      Slot("行ったと言った時"): item.said.map { .instant($0) },
      Slot("行った時"): item.went.map { .instant($0) },
    ]
    for fact in item.filed?.facts ?? [] {
      let slot = Self.slot(ofFact: fact.name)
      values[slot] = Self.read(fact.text)
      values[.source(of: slot)] = .text(fact.source.rawValue)
    }
    for (index, file) in item.pictures.enumerated() {
      values[Slot("写真", Self.key(index))] = .picture(file)
    }
    book.set(id, values)
    for (index, shop) in item.shops.enumerated() { carry(shop, Decimal(index), in: id) }
    looks[id] = Look(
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
    book.set(shop.id.uuidString, values)
  }

  private mutating func carry(_ entry: Entry) {
    var values: [Slot: Cards.Value?] = [
      .kind: .text("記録"), .home: .card(entry.notebook.uuidString),
      Slot("作った時"): .instant(entry.at), Slot("写真", Self.key(0)): entry.picture.map { .picture($0) },
      Slot("写真の文字"): entry.wordsInPicture.map { .text($0) },
      Slot("頼んだ言葉"): entry.request.map { .text($0) },
    ]
    if let project = entry.project { values[.shown(in: project.uuidString)] = .flag(true) }
    for (field, value) in entry.values {
      let slot = Slot(field.uuidString)
      values[slot] = Self.read(value.text)
      values[.source(of: slot)] = .text(value.source.rawValue)
    }
    for (index, item) in (entry.items ?? []).enumerated() {
      let key = Self.key(index)
      values[Slot("明細の番号", key)] = .text(item.id)
      values[Slot("明細の名前", key)] = .text(item.name)
      values[Slot("明細の額", key)] = .number(item.price, unit: nil)
    }
    for (index, share) in (entry.split ?? []).enumerated() {
      let key = Self.key(index)
      values[Slot("分担の人", key)] = .text(share.name)
      values[Slot("分担の額", key)] = .number(share.amount, unit: nil)
    }
    book.set(entry.id.uuidString, values)
  }

  private mutating func carry(_ arrival: Arrival, of me: String) {
    let id = arrival.id.uuidString
    book.set(
      id,
      [
        .name: .text(arrival.title), .kind: .text(arrival.starts == nil ? "やること" : "予定"),
        .home: arrival.project.map { .card($0.uuidString) },
        Slot("始まる時"): arrival.starts.map { .instant($0) },
        Slot("について"): arrival.kept.map { .card($0.uuidString) },
        Slot("答え"): arrival.answer.map { .text($0.rawValue) },
        Slot("答えた時"): arrival.answered.map { .instant($0) },
      ])
    calls[id] = Call(
      cue: arrival.cue, place: arrival.place.map { Self.card(ofPlace: $0, of: me) }, at: arrival.at,
      event: arrival.event,
      wish: arrival.wish, wishAt: arrival.wishAt)
  }

  /// A name of someone's own is a key, so that it is never taken for one of the app's fields.
  static func slot(ofFact name: String) -> Slot {
    Filed.names.contains(name) ? Slot(name) : Slot("こと", name)
  }

  /// Keys are put in order as words are.
  private static func key(_ index: Int) -> String { String(format: "%04d", index) }

  /// The words as an amount, a day or a time, where they are nothing but that. Any others stay as they are.
  static func read(_ words: String) -> Cards.Value {
    let found: Cards.Value? =
      if let money = Money(words) {
        .money(money.amount, currency: money.currency)
      } else if words.contains("T") { .moment(words, zone: nil) } else { .day(words) }
    guard let found, Cards.Value(written: found.written) == found, Self.words(found) == words else {
      return .text(words)
    }
    return found
  }
  static func words(_ value: Cards.Value) -> String? {
    switch value {
    case .text(let words), .day(let words), .moment(let words, _): words
    case .money(let amount, let currency): "\(amount) \(currency)"
    default: nil
    }
  }
}
