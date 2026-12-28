import Cards
import Foundation

/// The cards as an agent is told them: only of the kinds the person let go, and of each only what is named here.
/// Claude's scripts can reach all that is in it, so what must stay on the iPhone is left out rather than marked.
public struct Telling {
  public let cards: [Told]
  public let memories: [Memory]
  public let spots: Spots

  /// One card. What it points to is always told as well.
  public struct Told: Encodable, Equatable {
    public var id: Card.ID
    public var kind: String
    public var name: String?
    public var `in`: Card.ID?
    public var shown: [Card.ID]?
    public var fields: [String: Worth]
    public var columns: [Column]?
    public struct Column: Encodable, Equatable { public var name: String, type: String }
  }
  public struct Memory: Encodable, Equatable { public var id: String, about: String, text: String }
  public init(_ carried: Carried, _ memories: [Remembered.Memory], permits: Permits) {
    self.init(carried.book.reading(), memories, permits: permits)
  }
  init(
    _ book: Book.Reading, _ memories: [Remembered.Memory], permits: Permits,
    in zone: TimeZone = .current
  ) {
    let told = book.cards.values.filter { card in
      Self.permit(for: card).map { permits.may($0) == true } ?? false
    }
    let ids = Set(told.map(\.id))
    // The newest first, since what is too long is cut at its end.
    cards = told.sorted { (Self.made($0), $1.id) > (Self.made($1), $0.id) }.map { card in
      Self.tell(card, book, ids, mayWordsInPictures: permits.may(.pictures) == true, zone)
    }
    self.memories = memories.compactMap { memory in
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

  /// What is not among the cards, so that Claude doesn't say that there is none.
  public static func unseen(_ permits: Permits) -> String {
    let kinds: [(Permits.Kind, String)] = [(.records, "ノートの記録"), (.todos, "頼みごとと、その予定")]
    let closed = kinds.filter { permits.may($0.0) != true }.map(\.1)
    return "カレンダーと、行った所は、この会話からは見えない。設定を変えても、まだ見えない。"
      + (closed.isEmpty ? "" : "本人が見せていないもの: \(closed.joined(separator: "、"))。")
      + "見えないものは、ないとは言わずに、見えないと言う。"
  }

  /// As the scripts take it.
  public var given: String {
    struct Given: Encodable { var cards: [Told], memories: [Memory] }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let written = try? encoder.encode(Given(cards: cards, memories: memories))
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

  private static func made(_ card: Card) -> Date {
    if case .instant(let at) = card["作った時"] { at } else { .distantPast }
  }

  private static func tell(
    _ card: Card, _ book: Book.Reading, _ ids: Set<Card.ID>, mayWordsInPictures: Bool,
    _ zone: TimeZone
  ) -> Told {
    let worth = { (value: Cards.Value) in Self.worth(value, book, ids, zone) }
    var fields: [String: Worth] = [:]
    for name in Self.fields + (mayWordsInPictures ? ["写真の文字"] : []) {
      fields[name] = card[name].flatMap(worth)
    }
    // Of a name that two have, the one that comes first is told.
    let home = book.home(of: card.id)
    for column in (home.map(book.columns) ?? []).reversed() where !column.isHidden {
      if let value = card[column.id].flatMap(worth) { fields[column.name] = value }
    }
    for (name, value) in card.all("こと") where fields[name] == nil { fields[name] = worth(value) }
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
      columns: own.isEmpty ? nil : own.map { .init(name: $0.name, type: $0.type) })
  }

  private static func worth(
    _ value: Cards.Value, _ book: Book.Reading, _ ids: Set<Card.ID>, _ zone: TimeZone
  ) -> Worth? {
    switch value {
    case .text(let words), .day(let words), .moment(let words, _): .words(words)
    case .number(let number, _): .number(number)
    case .money(let amount, let currency): .money(amount, currency)
    case .instant(let at): .words(written(at, zone))
    case .link(let link): .words(link.absoluteString)
    case .flag(let isOn): .flag(isOn)
    case .card(let to): book.card(to).flatMap { ids.contains($0.id) ? .card($0.id) : nil }
    case .place, .picture, .unknown: nil
    }
  }
  /// On the clock and the calendar the days are written in, whichever the iPhone shows.
  private static func written(_ at: Date, _ zone: TimeZone) -> String {
    var calendar = KeptItem.calendar
    calendar.timeZone = zone
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: at)
    return String(
      format: "%04d-%02d-%02dT%02d:%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
      parts.hour ?? 0, parts.minute ?? 0)
  }
}
