import Foundation

/// The colour and the sign a pocket is known by.
public nonisolated struct PocketLook: Codable, Equatable, Sendable {
  /// Written down, so the names stay as they are. `cards.mjs` tells Claude of the same ones.
  public enum Icon: String, Codable, CaseIterable, Sendable {
    case inn, travel, flight, train, car, boat, bicycle, tent, mountain, sea, bath, place, map,
      world
    case meal, noodles, fish, burger, pizza, cafe, cake, ice, bread, wine, beer, cooking
    case bag, cart, shop, clothes, shoes, handbag, gift, jewel, parcel, furniture
    case paper, wallet, savings, bank, work, laptop, calendar, idea, chart, letter
    case home, room, laundry, tools, health, hospital, tooth, hair, baby, people, dog, cat, leaf,
      key
    case book, film, music, live, ticket, art, photo, game, gym, sport, swim, study
    case wedding, party, flower, tree, snow, sun, heart, pencil, goal, star
  }
  /// Where the colours lie on the wheel, from orange around to purple.
  public static let hues = [18, 345, 44, 100, 160, 200, 230, 278]
  /// What `cards.mjs` and the server call them.
  public static let colors = [
    "orange", "pink", "yellow", "leaf", "green", "sky", "blue", "purple",
  ]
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

/// The parts of a pocket as they were laid before `LaidPart`, and what was taken off. By their names, so that one of a newer version stays.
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
}

/// Things of different heights in columns, each put where there is more room.
public nonisolated enum Album {
  public static func columns(_ heights: [Double], _ count: Int = 2) -> [[Int]] {
    var columns = [[Int]](repeating: [], count: max(count, 1)), tall = columns.map { _ in 0.0 }
    for (index, height) in heights.enumerated() {
      let column = tall.indices.min { tall[$0] < tall[$1] } ?? 0
      columns[column].append(index)
      tall[column] += height
    }
    return columns
  }
}

/// `pockets.json`. Only what the person picked, by the id of what the pocket holds.
public struct PocketsFile: Codable, Equatable {
  /// What goes before the name of a group of things in no project, which has no id.
  public static let shelf = "shelf:"
  public var looks: [String: PocketLook]
  public var screens: [String: [PocketScreen]]
  public var lays: [String: PocketLay]
  /// The one list of what a pocket shows, from the top, once anything of it was changed.
  public var laid: [String: [LaidPart]]
  /// The number at the head of a pocket, as `cards.mjs` keeps it, where it isn't the one the app puts there.
  public var tallies: [String: String]
  public init(
    looks: [String: PocketLook] = [:], screens: [String: [PocketScreen]] = [:],
    lays: [String: PocketLay] = [:], laid: [String: [LaidPart]] = [:],
    tallies: [String: String] = [:]
  ) {
    (self.looks, self.screens, self.lays, self.laid) = (looks, screens, lays, laid)
    self.tallies = tallies
  }
  /// Every pocket that something was picked for.
  var pockets: Set<String> {
    Set(looks.keys).union(lays.keys).union(screens.keys).union(laid.keys)
      .union(tallies.keys)
  }
  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: CodingKeys.self)
    looks = try box.decodeIfPresent([String: PocketLook].self, forKey: .looks) ?? [:]
    screens = try box.decodeIfPresent([String: [PocketScreen]].self, forKey: .screens) ?? [:]
    lays = try box.decodeIfPresent([String: PocketLay].self, forKey: .lays) ?? [:]
    laid = try box.decodeIfPresent([String: [LaidPart]].self, forKey: .laid) ?? [:]
    tallies = try box.decodeIfPresent([String: String].self, forKey: .tallies) ?? [:]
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
  /// Forgets a pocket that is gone.
  public mutating func forget(_ id: String) {
    (looks[id], screens[id], lays[id], laid[id]) = (nil, nil, nil, nil)
    tallies[id] = nil
  }

  public func look(_ id: String, named name: String) -> PocketLook { looks[id] ?? .usual(name) }
  /// Whether neither the person nor its name says how it looks, so that Claude may.
  public func isPlain(_ id: String, named name: String) -> Bool {
    looks[id] == nil && PocketLook.named(name) == nil
  }
  /// A pocket known by its name keeps what it has under the new one.
  public mutating func follow(_ old: String, to new: String) {
    guard old != new else { return }
    if let look = looks.removeValue(forKey: old) { looks[new] = look }
    if let lay = lays.removeValue(forKey: old) { lays[new] = lay }
    if let parts = laid.removeValue(forKey: old) { laid[new] = parts }
    if let tally = tallies.removeValue(forKey: old) { tallies[new] = tally }
    if let own = screens.removeValue(forKey: old) { screens[new] = own + (screens[new] ?? []) }
  }
}
