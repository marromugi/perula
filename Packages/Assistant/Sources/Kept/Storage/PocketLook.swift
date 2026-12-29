import Foundation

/// The colour and the sign a pocket is known by.
public struct PocketLook: Codable, Equatable, Sendable {
  public enum Icon: String, Codable, CaseIterable, Sendable {
    case place, bag, book, paper, travel, gift, pencil, meal, star, home, music, leaf
  }
  /// Where the colours lie on the wheel, from orange around to purple.
  public static let hues = [18, 345, 44, 100, 160, 200, 230, 278]
  /// Which of `hues`.
  public var hue: Int
  public var icon: Icon

  public init(hue: Int, icon: Icon) {
    self.hue = Self.hues.indices.contains(hue) ? hue : 0
    self.icon = icon
  }
  /// One from a later build may have a sign that isn't here.
  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      hue: try box.decode(Int.self, forKey: .hue),
      icon: Icon(rawValue: try box.decode(String.self, forKey: .icon)) ?? .star)
  }

  /// What a pocket of this name has until the person picks another. It is the same each time.
  public static func usual(_ name: String) -> PocketLook {
    let words: [(String, Icon, Int)] = [
      ("旅|旅行|温泉|trip|travel", .travel, 6),
      ("プレゼント|誕生日|贈|gift|birthday", .gift, 7),
      ("結婚|wedding", .gift, 1),
      ("レシート|会計|家計|費|支払|明細|receipt|expense|budget", .paper, 4),
      ("レストラン|ごはん|食|ランチ|カフェ|喫茶|料理|restaurant|food|lunch|cafe", .meal, 2),
      ("本|読|書籍|book|read", .book, 5), ("メモ|日記|memo|note", .pencil, 3),
      ("欲し|買|服|wish|shop|buy", .bag, 1), ("行きたい|場所|店|place|visit", .place, 0),
      ("家|部屋|引っ越|引越|住|home|house|move", .home, 2),
      ("音楽|ライブ|曲|music|concert", .music, 7), ("花|庭|植物|garden|plant", .leaf, 4),
    ]
    for (pattern, icon, hue) in words
    where name.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
      return PocketLook(hue: hue, icon: icon)
    }
    // Swift's own hash changes each time the app starts.
    let sum = name.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 }
    return PocketLook(hue: sum % hues.count, icon: .star)
  }
}

/// `pockets.json`. Only what the person picked, by the id of what the pocket holds.
public struct PocketsFile: Codable, Equatable {
  public var looks: [String: PocketLook]
  public init(looks: [String: PocketLook] = [:]) { self.looks = looks }

  public func look(_ id: String, named name: String) -> PocketLook { looks[id] ?? .usual(name) }
  /// A pocket known by its name keeps its look under the new one.
  public mutating func follow(_ old: String, to new: String) {
    guard old != new, let look = looks.removeValue(forKey: old) else { return }
    looks[new] = look
  }
}
