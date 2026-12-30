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

/// A screen that was put together in a talk and laid in a pocket. It is drawn from the cards as they are each time.
public struct PocketScreen: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  /// Both as in a block of a talk.
  public var design: String
  public var state: String?
  public init(id: UUID = UUID(), design: String, state: String? = nil) {
    (self.id, self.design, self.state) = (id, design, state)
  }
}

/// What the insides of a pocket are laid out as.
public enum PocketPart: String, CaseIterable, Sendable {
  case date, check, total, album, notes, map
}

/// The parts of one pocket as the person laid them. By their names, so that one of a newer version stays.
public struct PocketLay: Codable, Equatable, Sendable {
  public var order: [String]
  /// Taken off, and so not back by itself.
  public var off: [String]
  public init(order: [String] = [], off: [String] = []) { (self.order, self.off) = (order, off) }

  /// Of what there is something for, the parts that are shown. What came to be since goes below the others.
  public func parts(having: Set<PocketPart>) -> [PocketPart] {
    let own = order.compactMap(PocketPart.init)
    // Asked for in a talk, a map is there at once; here only when the person wants it.
    let new = PocketPart.allCases.filter {
      $0 != .map && !own.contains($0) && !off.contains($0.rawValue)
    }
    return (own + new).filter(having.contains)
  }
  public mutating func raise(_ part: PocketPart, having: Set<PocketPart>) {
    var shown = parts(having: having)
    guard let index = shown.firstIndex(of: part), index > 0 else { return }
    shown.swapAt(index, index - 1)
    settle(shown)
  }
  public mutating func takeOff(_ part: PocketPart) {
    order.removeAll { $0 == part.rawValue }
    if !off.contains(part.rawValue) { off.append(part.rawValue) }
  }
  public mutating func add(_ part: PocketPart, having: Set<PocketPart>) {
    let shown = parts(having: having)
    off.removeAll { $0 == part.rawValue }
    settle(shown.filter { $0 != part } + [part])
  }
  private mutating func settle(_ shown: [PocketPart]) {
    let names = shown.map(\.rawValue)
    order = names + order.filter { !names.contains($0) }
  }
}

/// Things of different heights in two columns, each put where there is more room.
public nonisolated enum Album {
  public static func columns(_ heights: [Double]) -> [[Int]] {
    var columns: [[Int]] = [[], []], tall = [0.0, 0.0]
    for (index, height) in heights.enumerated() {
      let column = tall[0] <= tall[1] ? 0 : 1
      columns[column].append(index)
      tall[column] += height
    }
    return columns
  }
}

/// `pockets.json`. Only what the person picked, by the id of what the pocket holds.
public struct PocketsFile: Codable, Equatable {
  public var looks: [String: PocketLook]
  public var screens: [String: [PocketScreen]]
  public var lays: [String: PocketLay]
  /// When each was last opened from the list.
  public var opened: [String: Date]
  public init(
    looks: [String: PocketLook] = [:], screens: [String: [PocketScreen]] = [:],
    lays: [String: PocketLay] = [:], opened: [String: Date] = [:]
  ) {
    (self.looks, self.screens, self.lays, self.opened) = (looks, screens, lays, opened)
  }
  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: CodingKeys.self)
    looks = try box.decodeIfPresent([String: PocketLook].self, forKey: .looks) ?? [:]
    screens = try box.decodeIfPresent([String: [PocketScreen]].self, forKey: .screens) ?? [:]
    lays = try box.decodeIfPresent([String: PocketLay].self, forKey: .lays) ?? [:]
    opened = try box.decodeIfPresent([String: Date].self, forKey: .opened) ?? [:]
  }

  /// The newest above the others. The same one is there once.
  public mutating func lay(_ design: String, _ state: String?, in id: String) {
    let others = (screens[id] ?? []).filter { $0.design != design }
    screens[id] = [PocketScreen(design: design, state: state)] + others
  }
  public mutating func hold(_ state: String, of screen: PocketScreen.ID, in id: String) {
    guard let index = screens[id]?.firstIndex(where: { $0.id == screen }) else { return }
    screens[id]?[index].state = state
  }
  public mutating func raise(_ screen: PocketScreen.ID, in id: String) {
    guard let index = screens[id]?.firstIndex(where: { $0.id == screen }), index > 0 else { return }
    screens[id]?.swapAt(index, index - 1)
  }
  public mutating func takeOff(_ screen: PocketScreen.ID, in id: String) {
    screens[id]?.removeAll { $0.id == screen }
    if screens[id]?.isEmpty == true { screens[id] = nil }
  }
  /// Forgets a pocket that is gone.
  public mutating func forget(_ id: String) {
    (looks[id], screens[id], lays[id], opened[id]) = (nil, nil, nil, nil)
  }

  /// The few opened last, and the others. Both keep the order they came in, so that nothing moves about.
  public func split(_ ids: [String]) -> (few: [String], others: [String]) {
    // A button that brings out only one takes as much room as that one.
    guard ids.count > Self.few + 1 else { return (ids, []) }
    let latest = ids.enumerated().sorted {
      let (one, other) = (opened[$0.element] ?? .distantPast, opened[$1.element] ?? .distantPast)
      return one == other ? $0.offset < $1.offset : one > other
    }
    let few = Set(latest.prefix(Self.few).map(\.element))
    return (ids.filter(few.contains), ids.filter { !few.contains($0) })
  }
  private static let few = 4

  public func look(_ id: String, named name: String) -> PocketLook { looks[id] ?? .usual(name) }
  /// A pocket known by its name keeps what it has under the new one.
  public mutating func follow(_ old: String, to new: String) {
    guard old != new else { return }
    if let look = looks.removeValue(forKey: old) { looks[new] = look }
    if let lay = lays.removeValue(forKey: old) { lays[new] = lay }
    if let last = opened.removeValue(forKey: old) { opened[new] = last }
    if let own = screens.removeValue(forKey: old) { screens[new] = own + (screens[new] ?? []) }
  }
}
