import Cards
import Foundation
import Vault

/// The cards as an agent is told them: only of the kinds the person let go, and of each only what is named here.
/// Claude's scripts can reach all that is in it, so what must stay on the iPhone is left out rather than marked.
public struct Telling {
  public private(set) var cards: [Told]
  public let memories: [Memory]
  public private(set) var forms: [Form] = []
  public let spots: Spots
  public private(set) var layouts: [Layout] = []
  private let today: String

  /// One card. What it points to is always told as well.
  public struct Told: Encodable, Equatable {
    public var id: Card.ID
    public var kind: String
    public var name: String?
    public var `in`: Card.ID?
    public var shown: [Card.ID]?
    public var fields: [String: Worth]
    public var columns: [Column]?
    /// The kinds that may be put in it.
    public var takes: [String]?
    /// Whether the words every version has for it are someone else's, and so not to be changed.
    public var isNoteTheirs: Bool?
    public struct Column: Encodable, Equatable { public var name: String, type: String }
  }
  public struct Memory: Encodable, Equatable { public var id: String, about: String, text: String }
  /// The look of a screen that is kept, which holds nothing of any card.
  public struct Form: Encodable, Equatable {
    public var id: String, name: String, when: String, design: String
  }
  /// What the page of a pocket shows, and what else it could. `ids` is the note, or the loose things in the pocket.
  public struct Layout: Encodable, Equatable {
    public struct Part: Encodable, Equatable {
      public var id: String, part: String, size: String
      public var card: Card.ID?
      public var label: String?
    }
    public var ids: [Card.ID], parts: [Part], more: [String]
    /// The number at the head of the pocket, where one was asked for.
    public var tally: String?
  }
  /// A plan of the iPhone's calendar that nothing of the app stands for.
  public struct CalendarPlan {
    public var id: String, title: String, start: Date, end: Date, isAllDay: Bool
    public var place: String?, calendar: String
    /// What the id of its card begins with.
    public static let mark = "calendar "
    public init(
      id: String, title: String, start: Date, end: Date, isAllDay: Bool, place: String?,
      calendar: String
    ) {
      (self.id, self.title, self.start, self.end) = (id, title, start, end)
      (self.isAllDay, self.place, self.calendar) = (isAllDay, place, calendar)
    }
  }
  public init(
    _ carried: Carried, _ memories: [Remembered.Memory], calendar: [CalendarPlan] = [],
    permits: Permits, among seen: Set<Card.ID>? = nil
  ) {
    self.init(carried.book.reading(), memories, calendar: calendar, permits: permits, among: seen)
  }
  /// `seen` is there in a conversation with others, and is what all of them can see. Nothing else is told then: what is
  /// remembered, the calendar, and what others aren't given of a card stay out.
  init(
    _ book: Book.Reading, _ memories: [Remembered.Memory], calendar: [CalendarPlan] = [],
    permits: Permits, among seen: Set<Card.ID>? = nil, in zone: TimeZone = .current
  ) {
    let told = book.cards.values.filter { card in
      seen?.contains(card.id) != false
        && Self.permit(for: card).map { permits.may($0) == true } ?? false
    }
    let ids = Set(told.map(\.id))
    today = String(KeptItem.moment(.now, in: zone).prefix(10))
    // The newest first, since what is too long is cut at its end.
    let plans = permits.may(.plans) == true && seen == nil ? calendar : []
    cards =
      told.sorted { (Self.made($0), $1.id) > (Self.made($1), $0.id) }.map { card in
        Self.tell(
          card, book, ids, mayWordsInPictures: permits.may(.pictures) == true, isAmong: seen != nil,
          zone)
      } + plans.map { Self.tell($0, zone) }
    self.memories = (seen == nil ? memories : []).compactMap { memory in
      let about = memory.about == Remembered.me ? memory.about : book.card(memory.about)?.id
      guard let about, about == Remembered.me || ids.contains(about) else { return nil }
      return Memory(id: memory.id, about: about, text: memory.text)
    }
    var spots: [Card.ID: Position] = [:]
    for card in told {
      // Something kept is where its shop is, unless it has several.
      let shops = book.cards(in: card.id).filter { $0[.kind] == .text("店") }
      let spot = card["位置"] ?? (shops.count == 1 ? shops[0]["位置"] : nil)
      if case .place(let latitude, let longitude) = spot {
        spots[card.id] = Position(latitude: latitude, longitude: longitude)
      }
    }
    self.spots = Spots(all: spots)
  }

  /// Not for a conversation with others, where no screen is shown.
  public mutating func tell(_ kept: [Remembered.Form]) {
    forms = kept.map { Form(id: $0.id, name: $0.name, when: $0.when, design: $0.design) }
  }

  /// Tells of a page as well, as far as its cards are told. `nameOf` tells what a label is called.
  public mutating func tell(
    _ ids: [Card.ID], shows page: [LaidPart], more: [PocketPart], tally: String? = nil,
    _ nameOf: (CardLabel.ID) -> String?
  ) {
    let told = Set(cards.map(\.id)), ids = ids.filter(told.contains)
    guard !ids.isEmpty else { return }
    layouts.append(
      Layout(
        ids: ids,
        parts: page.compactMap { part in
          // What stands for a card that is not told of stays where it is, and nothing is said of it.
          let isTold = part.card.map(told.contains) ?? true
          return Layout.Part(
            id: part.id, part: part.part, size: part.drawn.rawValue,
            card: isTold ? part.card : nil, label: isTold ? part.label.flatMap(nameOf) : nil)
        }, more: more.map(\.rawValue), tally: tally))
  }

  /// Tells of what is written on the cards that are told of. The files they are carried from know nothing of it.
  /// `isTheirs` tells whether someone else wrote a memo, and `mayTell` whether whoever listens may hear of it.
  public mutating func tell(
    articlesIn contents: Vault.Contents,
    isTheirs: (Article.Piece.ID) -> Bool = { _ in false },
    mayTell: (Card.ID, Article.Piece.ID) -> Bool = { _, _ in true }
  ) {
    let told = Set(cards.map(\.id))
    for index in cards.indices {
      guard let card = contents.book.withMemos(cards[index].id) else { continue }
      let pieces = Article(on: card).pieces.filter { mayTell(card.id, $0.id) }
      guard !pieces.isEmpty else { continue }
      cards[index].fields["記事"] = .list(
        pieces.map { piece in
          var parts: [String: Worth] = ["id": .words(piece.id)]
          if let at = piece.at { parts["書いた時"] = .words(KeptItem.moment(at, in: .current)) }
          if isTheirs(piece.id) { parts["相手が書いた"] = .flag(true) }
          switch piece.what {
          case .heading(let words): parts["見出し"] = .words(words)
          case .words(let words): parts["文章"] = .words(words)
          case .picture: parts["写真"] = .flag(true)
          case .card(let id): if told.contains(id) { parts["見せるもの"] = .card(id) }
          case .unknown: break
          }
          return .parts(parts)
        })
    }
  }

  public mutating func tell(whoseNotes isTheirs: (_ note: String, Card.ID) -> Bool) {
    for index in cards.indices {
      if case .words(let note)? = cards[index].fields[CardEdits.note],
        isTheirs(note, cards[index].id)
      {
        cards[index].isNoteTheirs = true
      }
    }
  }

  /// Where the cards are, which is not told. Only how far apart they are can be asked.
  public nonisolated struct Spots: Sendable {
    fileprivate let all: [Card.ID: Position]
    /// In metres.
    public func distance(_ one: Card.ID, _ other: Card.ID) -> Int? {
      guard let one = all[one], let other = all[other] else { return nil }
      return Int(one.distance(to: other).rounded())
    }
  }

  /// What the scripts call a card, which has to be the same as `cards.mjs` has it.
  public func shortID(of id: Card.ID) -> String? {
    cards.firstIndex { $0.id == id }.map { "c\($0 + 1)" }
  }

  public static let daysBack = 31, daysAhead = 365

  /// What is not among the cards, so that Claude doesn't say that there is none.
  /// `isOpen` is whether iOS lets the calendar be read.
  public static func unseen(_ permits: Permits, isCalendarOpen isOpen: Bool) -> String {
    let kinds: [(Permits.Kind, String)] = [
      (.records, "ノートの記録"), (.todos, "頼みごとと、その予定"), (.plans, "カレンダー"),
    ]
    let closed = kinds.filter { permits.may($0.0) != true }.map(\.1)
    let calendar =
      permits.may(.plans) != true
      ? ""
      : isOpen
        ? "カレンダーは、本人が見せているものの、\(daysBack) 日前から \(daysAhead) 日先までだけが見える。"
        : "カレンダーは、iPhone の設定で許可されていないので見えない。"
    return "行った所は、この会話からは見えない。設定を変えても、まだ見えない。" + calendar
      + (closed.isEmpty ? "" : "本人が見せていないもの: \(closed.joined(separator: "、"))。")
      + "見えないもののことを聞かれたら、ないとは言わずに、見えないと言う。聞かれていない時は、見えないことに触れない。"
  }

  /// The same in a conversation with others.
  public static let unseenAmongOthers =
    "見えるのは、この会話にいる全員に、もう見えているカードだけ。覚えていること、カレンダー、行った所、ほかのカードは見えない。それらを聞かれたら、ないとは言わずに、ここでは見えないと言う。聞かれていない時は、見えないことに触れない。"

  /// As the scripts take it.
  public var given: String {
    struct Given: Encodable {
      var today: String, cards: [Told], memories: [Memory], forms: [Form], layouts: [Layout]
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let written = try? encoder.encode(
      Given(today: today, cards: cards, memories: memories, forms: forms, layouts: layouts))
    guard let written else { preconditionFailure("Words and numbers can always be written") }
    return String(decoding: written, as: UTF8.self)
  }

  // MARK: What is told

  /// Nothing for what no one was asked about: the places the person added, and any kind that is new.
  private static func permit(for card: Card) -> Permits.Kind? {
    guard case .text(let kind) = card[.kind] else { return nil }
    return switch kind {
    case "もの", "店": .collected
    case "ノート": card["お金"] == nil ? .collected : .records
    case "記録": .records
    case "予定", "やること": .todos
    default: nil
    }
  }
  /// Whether and when the person was somewhere is not among them, and neither is where something is.
  static let fields =
    [
      "作った時", "日付", "しまった", "分類", "棚", "リンク", "本文", "メモ", "要約", "始まり", "終わり", "営業時間", "地域", "駅",
      "確か", "頼んだ言葉", "始まる時", "について", "答え", "答えた時",
    ] + Filed.names

  /// Of them, those that others are given as well, as `SharedFields` has it.
  static let given =
    ["分類", "リンク", "メモ", "要約", "地域", "駅", "確か", "始まる時", "について"] + Filed.names

  private static func made(_ card: Card) -> Date {
    if case .instant(let at) = card["作った時"] { at } else { .distantPast }
  }

  private static func tell(_ plan: CalendarPlan, _ zone: TimeZone) -> Told {
    let moment = { KeptItem.moment($0, in: zone) }
    let day = { (at: Date) in Worth.words(String(moment(at).prefix(10))) }
    var fields: [String: Worth] = ["カレンダー": .words(plan.calendar)]
    if plan.isAllDay {
      fields["日付"] = day(plan.start)
      // It ends as its last day does.
      let last = day(max(plan.start, plan.end.addingTimeInterval(-1)))
      if last != fields["日付"] { fields["最後の日"] = last }
    } else {
      fields["始まる時"] = .words(moment(plan.start))
      fields["終わる時"] = .words(moment(plan.end))
    }
    if let place = plan.place, !place.isEmpty { fields["場所"] = .words(place) }
    return Told(
      id: CalendarPlan.mark + plan.id, kind: "カレンダーの予定", name: plan.title, fields: fields)
  }

  private static func tell(
    _ card: Card, _ book: Book.Reading, _ ids: Set<Card.ID>, mayWordsInPictures: Bool,
    isAmong: Bool, _ zone: TimeZone
  ) -> Told {
    let worth = { (value: Cards.Value) in Self.worth(value, book, ids, zone) }
    var fields: [String: Worth] = [:]
    let open = isAmong ? Self.given : Self.fields + (mayWordsInPictures ? ["写真の文字"] : [])
    for name in open {
      fields[name] = card[name].flatMap(worth)
    }
    // Of a name that two have, the one that comes first is told.
    let home = book.home(of: card.id)
    for column in (home.map(book.columns) ?? []).reversed() where !column.isHidden {
      if let value = card[column.id].flatMap(worth) { fields[column.name] = value }
    }
    if isAmong {
      // Others hear only that a to-do is done.
      if card[.kind] == .text("やること"), card["答え"] == .text(Arrival.Answer.yes.rawValue) {
        fields["答え"] = .words(Arrival.Answer.yes.rawValue)
      }
    } else {
      for (name, value) in card.all("こと") where fields[name] == nil { fields[name] = worth(value) }
    }
    for (name, parts) in [
      ("明細", [("名前", "明細の名前"), ("額", "明細の額")]), ("分担", [("人", "分担の人"), ("額", "分担の額")]),
    ] {
      let rows = card.all(parts[0].1).keys.sorted().map { key in
        Worth.parts(
          Dictionary(
            uniqueKeysWithValues: parts.compactMap { part, field in
              card[Slot(field, key)].flatMap(worth).map { (part, $0) }
            }))
      }
      if !rows.isEmpty { fields[name] = .list(rows) }
    }
    let shown = card.all("shown").keys.compactMap { book.card($0)?.id }.filter(ids.contains)
    let isNote = card[.kind] == .text("ノート")
    let own = isNote ? book.columns(in: card.id).filter { !$0.isHidden } : []
    let kind = if case .text(let kind) = card[.kind] { kind } else { "" }
    return Told(
      id: card.id, kind: kind, name: card.name, in: home.flatMap { ids.contains($0) ? $0 : nil },
      shown: shown.isEmpty ? nil : shown.sorted(), fields: fields,
      columns: own.isEmpty ? nil : own.map { .init(name: $0.name, type: $0.type) },
      takes: !isNote || card["しまった"] == .flag(true)
        ? nil : card["お金"] == nil ? ["もの", "やること", "予定"] : ["記録"])
  }

  static func worth(
    _ value: Cards.Value, _ book: Book.Reading, _ ids: Set<Card.ID>, _ zone: TimeZone
  ) -> Worth? {
    switch value {
    case .text(let words), .day(let words), .moment(let words, _): .words(words)
    case .number(let number, _): .number(number)
    case .money(let amount, let currency): .money(amount, currency)
    case .instant(let at): .words(KeptItem.moment(at, in: zone))
    case .link(let link): .words(link.absoluteString)
    case .flag(let isOn): .flag(isOn)
    case .card(let to): book.card(to).flatMap { ids.contains($0.id) ? .card($0.id) : nil }
    // Nothing kept is written as these yet, so the agent has not been told of them.
    case .clock, .span, .spot, .person, .place, .picture, .unknown: nil
    }
  }
}
