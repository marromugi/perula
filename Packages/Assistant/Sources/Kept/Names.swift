import Foundation

/// Whether two names are of the same shop, told by the names alone.
public enum Names {
  public static func isSame(_ one: String?, _ other: String?) -> Bool {
    let (one, other) = (bare(one), bare(other))
    let shorter = min(one.count, other.count)
    guard shorter >= 2 else { return one == other && !one.isEmpty }
    return one == other || likeness(one, other) >= 0.85
      || (shorter >= 3 && (one.contains(other) || other.contains(one)))
  }

  /// Enough in common to be worth asking about.
  public static func isAlike(_ one: String?, _ other: String?) -> Bool {
    likeness(bare(one), bare(other)) >= 0.4
  }

  /// Whether the shop stands where the words say, by its address and station.
  public static func isAt(_ area: String, _ shop: KeptItem.Shop) -> Bool {
    let known = bare([shop.address, shop.station].compactMap(\.self).joined())
    return area.split { !$0.isLetter && !$0.isNumber }.contains { part in
      let word = bare(String(part)).replacing(/(?:駅前|駅|周辺|エリア|近く)$/, with: "")
      return word.count >= 2 && known.contains(word)
    }
  }

  /// Those on a map that could be the one named, in the town it is said to stand in.
  /// A name that leaves out the branch asked for may be another branch.
  public static func fitting(
    _ name: String, in area: String, among found: [(name: String?, address: String?)]
  ) -> [Int] {
    let asked = parts(name), town = parts(area)
    guard !asked.isEmpty, !town.isEmpty else { return [] }
    return found.indices.filter { index in
      let (known, address) = (bare(found[index].name), bare(found[index].address))
      return asked.allSatisfy { known.contains($0) } && town.allSatisfy { address.contains($0) }
    }
  }
  /// Which of the names that fit is surely the one. Nothing when another could be meant.
  public static func only(_ name: String, of fitting: [String?]) -> Int? {
    let asked = bare(name), same = fitting.indices.filter { bare(fitting[$0]) == asked }
    if same.count == 1, !fitting.contains(where: { isBranch($0, of: asked) }) { return same[0] }
    // 「まる 港店」 says which branch, so the map may write the rest of the name its own way.
    let words = parts(name)
    return fitting.count == 1 && words.count > 1 && words.last?.hasSuffix("店") == true ? 0 : nil
  }
  /// 「まる食堂 港店」 is a branch of 「まる食堂」. 「まる食堂寿し 支店」 and 「まる食堂 駐車場」 are not.
  private static func isBranch(_ known: String?, of name: String) -> Bool {
    let words = parts(known ?? "")
    var start = ""
    for (index, word) in words.enumerated() {
      start += word
      guard start.count >= name.count else { continue }
      guard start.hasPrefix(name) else { return false }
      if start != name { return start.hasSuffix("店") }
      let rest = words[(index + 1)...]
      return rest.last.map { $0.hasSuffix("店") || rest.joined().allSatisfy(\.isASCII) } ?? false
    }
    return false
  }
  private static func parts(_ words: String) -> [String] {
    words.split { !$0.isLetter && !$0.isNumber }.map { bare(String($0)) }
  }

  /// Its letters and digits alone, in one width and case.
  static func bare(_ name: String?) -> String {
    (name ?? "").folding(
      options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: nil
    ).filter { $0.isLetter || $0.isNumber }
  }

  /// The part of the shorter name's letter pairs that the other has too.
  private static func likeness(_ one: String, _ other: String) -> Double {
    guard one.count > 1, other.count > 1 else { return 0 }
    let pairs = { (name: String) in Set(zip(name, name.dropFirst()).map { "\($0)\($1)" }) }
    let shared = pairs(one).intersection(pairs(other)).count
    return Double(shared) / Double(min(pairs(one).count, pairs(other).count))
  }
}

extension [KeptItem] {
  /// The kept shop a plan names. Nothing when none or more than one could be meant.
  public func about(_ title: String, at place: String?) -> KeptItem? {
    let plan = Names.bare(title), spot = Names.bare(place)
    func isIn(_ words: String, _ name: String) -> Bool { name.count >= 3 && words.contains(name) }
    let sure = filter { $0.finding?.kind != .article && $0.finding?.kind != .product }
      .map { (item: $0, names: $0.shops.filter(\.isSure).map(\.name)) }
    let whole = sure.filter { each in
      each.names.map(Names.bare).contains { isIn(plan, $0) || isIn(spot, $0) }
    }
    if !whole.isEmpty { return whole.count == 1 ? whole[0].item : nil }
    // 「まい泉でランチ」 leaves the branch out. A plan that says where must then say this shop there as well.
    let part = sure.filter { each in
      each.names.contains { name in
        let first = Names.bare(name.split(whereSeparator: \.isWhitespace).first.map(String.init))
        return !Self.common.contains(first) && isIn(plan, first)
          && (spot.isEmpty || spot.contains(first))
      }
    }
    return part.count == 1 ? part[0].item : nil
  }

  /// First words that name no shop.
  private static var common: Set<String> {
    [
      "カフェ", "cafe", "coffee", "コーヒー", "珈琲", "レストラン", "restaurant", "とんかつ", "ラーメン", "らーめん",
      "らぁ麺", "うどん", "そば処", "すし処", "カレー", "スパイスカレー", "ベーカリー", "bakery", "パン屋", "ホテル", "hotel",
      "the", "居酒屋", "焼肉", "焼き肉", "喫茶店", "美術館", "博物館", "ギャラリー", "gallery", "bar", "イタリアン", "ビストロ",
      "bistro",
    ]
  }

  /// Those that hold every word.
  public func matching(_ asked: String) -> [KeptItem] {
    let parts = asked.split { $0.isWhitespace || "、,の".contains($0) }
      .map { Names.bare(stem(String($0))) }.filter { !$0.isEmpty }
    guard !parts.isEmpty else { return self }
    return filter { item in
      let words = Names.bare(item.words)
      return parts.allSatisfy { words.contains($0) }
    }
  }

  /// 「カレー屋」 also finds what only says 「カレー」.
  private func stem(_ word: String) -> String {
    for end in ["屋さん", "屋", "店", "さん"] where word.hasSuffix(end) && word.count > end.count {
      return String(word.dropLast(end.count))
    }
    return word
  }
}

extension KeptItem {
  /// What a sentence looks for, when it asks where or what something was.
  public static func sought(in sentence: String) -> String? {
    let ending =
      /^(.+?)[はってっけ、\s]*(?:どこ|何|なん|なに|どれ)(?:だっけ|だった|かな|でしたっけ|ですか|だったっけ)?[?？。]*$/
    guard let match = sentence.firstMatch(of: ending) else { return nil }
    let words = String(match.1).trimmingCharacters(in: .whitespaces)
    return words.isEmpty ? nil : words
  }

  /// A place on the web that is told by its own name rather than by its address.
  public enum Source: String, CaseIterable {
    case instagram, x, tiktok, youtube, tabelog, googleMaps

    var hosts: [String] {
      switch self {
      case .instagram: ["instagram.com"]
      case .x: ["x.com", "twitter.com"]
      case .tiktok: ["tiktok.com"]
      case .youtube: ["youtube.com", "youtu.be"]
      case .tabelog: ["tabelog.com"]
      case .googleMaps: ["maps.app.goo.gl"]
      }
    }
    /// What it is looked for by. Sentences are read in Japanese alone.
    var words: String {
      switch self {
      case .instagram: "Instagram の投稿"
      case .x: "X の投稿"
      case .tiktok: "TikTok の動画"
      case .youtube: "YouTube の動画"
      case .tabelog: "食べログのページ"
      case .googleMaps: "Google マップのリンク"
      }
    }
  }
  public var source: Source? {
    guard let host = link?.host() else { return nil }
    return Source.allCases.first {
      $0.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }
  }

  /// Every word it can be found by.
  public var words: String {
    let facts = filed?.facts.map(\.text) ?? []
    let read = [
      name ?? "写真", note, text, preview?.title, preview?.words, finding?.summary, wordsInPicture,
      source?.words, link?.host(), filed?.kind,
    ]
    let places = shops.flatMap { [$0.name, $0.area, $0.address, $0.station] }
    return (facts + (read + places).compactMap(\.self)).joined(separator: " ")
  }
}
