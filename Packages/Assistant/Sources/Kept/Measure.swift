import Foundation

/// Numbers inside what was written, so that things can be put side by side. Nothing leaves the iPhone.
public enum Measure {
  public enum Kind { case cost, people, walk }
  /// What was asked for, for the screen to say in its own words.
  public enum Question: Equatable {
    case upTo(yen: Double), seats(Int)
    /// The sizes are those the prices are for, when they are not for the same number of people.
    case cheapest(sizes: [Int])
    case nearest
    case kind(String)
    case holding(String)
  }
  public struct Answer {
    public var question: Question
    public var items: [KeptItem]
    /// Those that would belong but do not say it, and what they do not say.
    public var unknown = 0
    public var kind: Kind?
  }

  static func plain(_ text: String) -> String {
    var out = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
    while let match = out.firstMatch(of: /([0-9]),([0-9]{3})/) {
      out.replaceSubrange(match.range, with: "\(match.1)\(match.2)")
    }
    return out
  }

  public static func yen(_ text: String?) -> Double? {
    guard let text = text.map(plain) else { return nil }
    if let match = text.firstMatch(of: /([0-9]+(?:\.[0-9]+)?)\s*(万)?\s*円/),
      let number = Double(match.1)
    {
      return match.2 == nil ? number : number * 10_000
    }
    if let match = text.firstMatch(of: /([0-9]+(?:\.[0-9]+)?)\s*万/), let number = Double(match.1) {
      return number * 10_000
    }
    return text.firstMatch(of: /[¥￥]\s*([0-9]+)/).flatMap { Double($0.1) }
  }

  public static func people(_ text: String?) -> Int? {
    text.map(plain)?.matches(of: /([0-9]+)\s*(?:名|人)/).compactMap { Int($0.1) }.max()
  }

  /// In minutes, 80 metres to each.
  public static func walk(_ text: String?) -> Int? {
    guard let text = text.map(plain) else { return nil }
    if let match = text.firstMatch(of: /(?:徒歩|歩いて|歩き|歩)\s*(?:約\s*)?([0-9]+)\s*分/) {
      return Int(match.1)
    }
    // Written by this app in either language, and with a comma from a thousand up.
    return text.firstMatch(of: /(?:約|[Aa]bout)\s*([0-9,]+)\s*m/)
      .flatMap { Int($0.1.replacing(",", with: "")) }.map { max(1, $0 / 80) }
  }

  static func value(_ kind: Kind, of item: KeptItem) -> Double? {
    switch kind {
    case .cost: yen(item.filed?.text(Filed.cost))
    case .people: people(item.filed?.text(Filed.people)).map(Double.init)
    case .walk: walk(item.filed?.text(Filed.place)).map(Double.init)
    }
  }

  /// Nothing when it is no question that can be answered from what is there.
  public static func answer(_ asked: String, among all: [KeptItem]) -> Answer? {
    let words = plain(asked)
    let kind = Set(all.compactMap { $0.filed?.kind }).filter { words.contains($0) }
      .max { $0.count < $1.count }
    let items = all.filter { item in
      if let kind { item.filed?.kind == kind } else { item.filed?.kind != Filed.memo }
    }
    if let match = words.firstMatch(of: /([0-9]+)\s*(万)?\s*円?\s*(?:まで|以下|以内|くらい|ぐらい|より安)/),
      let number = Double(match.1), match.2 != nil || words.contains("円")
    {
      let most = match.2 == nil ? number : number * 10_000
      return filtered(.upTo(yen: most), .cost, items) { $0 <= most }
    }
    if let match = words.firstMatch(of: /([0-9]+)\s*(?:人|名)/), let number = Int(match.1) {
      return filtered(.seats(number), .people, items) { $0 >= Double(number) }
    }
    if words.contains(/安い|値段|費用順/) {
      let sizes = Set(items.compactMap { people($0.filed?.text(Filed.cost)) })
      return ordered(.cheapest(sizes: sizes.count > 1 ? sizes.sorted() : []), .cost, items)
    }
    if words.contains(/駅.*近|近い順|歩か/) { return ordered(.nearest, .walk, items) }
    let isQuestion = words.contains(/[?？]|だけ|順|どれ|どこ|いくら|ある$|あった|だっけ|[はって]$/)
    guard isQuestion || words == kind else { return nil }
    if let kind { return Answer(question: .kind(kind), items: items) }
    let asking =
      /[?？。]|だけ|(?:は|って|が|の)?(?:どれ|どこ|いくら|ある|あった|だっけ).*$|(?:見せて|教えて).*$|[はがのを]$/
    let sought = words.replacing(asking, with: "").trimmingCharacters(in: .whitespaces)
    guard !sought.isEmpty else { return nil }
    let found = all.filter { $0.words.localizedCaseInsensitiveContains(sought) }
    return Answer(question: .holding(sought), items: found)
  }

  private static func filtered(
    _ question: Question, _ kind: Kind, _ items: [KeptItem], _ fits: (Double) -> Bool
  ) -> Answer {
    let found = items.filter { value(kind, of: $0).map(fits) == true }
    return Answer(question: question, items: found, unknown: unknown(kind, items), kind: kind)
  }

  /// Those that do not say it come last. Nothing at all when none does.
  private static func ordered(_ question: Question, _ kind: Kind, _ items: [KeptItem]) -> Answer {
    let known = items.compactMap { item in value(kind, of: item).map { (item, $0) } }
      .sorted { $0.1 < $1.1 }.map(\.0)
    let rest = known.isEmpty ? [] : items.filter { value(kind, of: $0) == nil }
    return Answer(
      question: question, items: known + rest, unknown: unknown(kind, items), kind: kind)
  }

  /// A dress has no number of seats, so leaving it out goes without saying.
  private static func unknown(_ kind: Kind, _ items: [KeptItem]) -> Int {
    let kinds = Set(items.filter { value(kind, of: $0) != nil }.map { $0.filed?.kind })
    return items.filter { value(kind, of: $0) == nil && kinds.contains($0.filed?.kind) }.count
  }
}
