import Assistant
import Foundation

extension Project {
  /// What Claude is asked to fill in, by way of the server's reading for a notebook.
  public var shape: NotebookShape {
    .init(
      name: String(name.prefix(60)), isMoney: false,
      fields: [.init(name: Filed.name, type: .text), .init(name: Filed.sort, type: .text)]
        + Filed.names.map { .init(name: $0, type: $0 == Filed.when ? .moment : .text) })
  }
  /// `isKnown` is whether what is on the card already goes along, as `KeptItem.known` has it.
  public func request(kinds: [String], note: String?, isKnown: Bool = false) -> String {
    let known = kinds.filter { $0 != Filed.other && $0 != Filed.memo }.prefix(10).map { "「\($0)」" }
      .joined()
    return """
      これを「\(shape.name)」に 1 件足して。書き方:
      種類: それが何か。短い名詞\(known.isEmpty ? "" : "。合うなら\(known)のどれか、なければ新しく")(例: 式場、衣装、宿、行く所、業者)
      費用: 一番代表的な値段を、何の値段かも含めて、書いてあるとおりに短く。例: 60 名で 380 万円から
      人数: 着席で入れる人数の上限だけ。例: 120 名
      日時: 開催日や締切が決まっている時の初日だけ
      場所: 最寄り駅と歩く時間、または住所
      ひとこと: ほかと比べる時に役立つこと 1 つ\(isKnown ? "\n写真の文字の「\(KeptItem.knownTitle)」は、前から分かっていること。上の書き方に合う項目へ移して。住所、値段、日付は変えずに写して" : "")\(note.map { "\n本人のメモ: \($0.prefix(200))" } ?? "")
      """
  }
}

extension KeptItem {
  static let knownTitle = "今のカードの中身"
  /// What is on the card already, in words. A place that may be another one is left out, and so are the positions.
  var known: String? {
    guard filed?.kind != Filed.memo else { return nil }
    let named = { (name: String, words: String?) in
      words.flatMap(Self.unlessBlank).map { "\(name): \($0)" }
    }
    let places = shops.filter(\.isSure).prefix(10).compactMap { shop in
      named(
        Filed.place,
        [shop.name, shop.area, shop.shownAddress, shop.station].compactMap(\.self)
          .joined(separator: "、"))
    }
    let known =
      [
        named("要約", finding?.summary), named("始まり", finding?.starts),
        named("終わり", finding?.ends), named("営業時間", finding?.hours),
      ].compactMap(\.self)
      + (filed?.facts ?? []).compactMap { named($0.name, $0.text) } + places
    let called = named(Filed.name, finding?.name)
    // What it is by itself tells no more than where it is.
    guard !known.isEmpty || called != nil else { return nil }
    let head = [Self.knownTitle + ":", called, named(Filed.sort, filed?.kind)]
    return (head.compactMap(\.self) + known).joined(separator: "\n")
  }
}

extension Filed {
  /// What the reading is asked for besides the facts.
  public static let name = "名前"
  static let sort = "種類"

  /// Takes what Claude read, apart from what can be shown to be wrong.
  public init(
    _ project: Project.ID, _ values: [HandedReading.Value], page: String, now: Date = .now
  ) {
    self.init(project: project)
    let numbers = Handed.anyNumbers(in: page)
    for value in values {
      guard value.field != Self.name, value.field != Self.sort else { continue }
      // What was hidden before it was sent is not what it says.
      if value.value.contains("■") { continue }
      // A number the page does not have was made up.
      if value.field != Self.when, !Handed.numbers(in: value.value).isSubset(of: numbers) {
        continue
      }
      if value.field == Self.when,
        KeptItem.day(value.value).map({ $0.date < Calendar.current.startOfDay(for: now) }) != false
      {
        continue
      }
      set(value.field, value.value, .init(rawValue: value.source.rawValue) ?? .guessed)
    }
    kind = values.first { $0.field == Self.sort }.map { String($0.value.prefix(20)) }
  }
}
