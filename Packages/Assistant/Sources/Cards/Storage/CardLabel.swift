import Foundation

/// What the values on cards go by. Every pocket takes its labels from the same list, so that what is alike is added up
/// and found together. A card points to the id, so that a label can be renamed.
public struct CardLabel: Equatable, Identifiable, Sendable {
  public typealias ID = String
  public let id: ID
  public var name: String
  public var kind: ValueKind
  /// Other words it goes by.
  public var otherNames: Set<String>

  public init(
    id: ID = UUID().uuidString, name: String, kind: ValueKind, otherNames: Set<String> = []
  ) {
    (self.id, self.name, self.kind, self.otherNames) = (id, name, kind, otherNames)
  }
}

/// Someone a value can point to, whether or not they use the app. Not a card, since they are in every pocket.
public struct Person: Equatable, Identifiable, Sendable {
  public typealias ID = String
  public let id: ID
  public var name: String
  public var otherNames: Set<String>
  /// The number they go by on every iPhone, once they use the app.
  public var user: String?
  /// The one whose iPhone this is. It is not told to others, for whom it is someone else.
  public var isMe: Bool
  /// Taken off the list. What points to them still shows their name.
  public var isHidden: Bool

  public init(
    id: ID = UUID().uuidString, name: String, otherNames: Set<String> = [], user: String? = nil,
    isMe: Bool = false, isHidden: Bool = false
  ) {
    (self.id, self.name, self.otherNames) = (id, name, otherNames)
    (self.user, self.isMe, self.isHidden) = (user, isMe, isHidden)
  }
}

extension CardLabel: Listed {
  static let what = "label"
  var written: [Slot: Value] {
    [.name: .text(name), Slot("kind"): .text(kind.rawValue)].merging(also(otherNames)) { a, _ in a }
  }
  init?(id: ID, _ values: [Slot: Value]) {
    // One of a kind that only a newer version knows is left to it.
    guard let name = values[.name]?.words, let kind = values[Slot("kind")]?.words,
      let kind = ValueKind(rawValue: kind)
    else { return nil }
    self.init(id: id, name: name, kind: kind, otherNames: Self.also(in: values))
  }
}

extension Person: Listed {
  static let what = "person"
  var written: [Slot: Value] {
    var all: [Slot: Value] = [.name: .text(name), Slot("hidden"): .flag(isHidden)]
    if isMe { all[Slot("me")] = .flag(true) }
    all[Slot("user")] = user.map { .text($0) }
    return all.merging(also(otherNames)) { a, _ in a }
  }
  init?(id: ID, _ values: [Slot: Value]) {
    guard let name = values[.name]?.words else { return nil }
    self.init(
      id: id, name: name, otherNames: Self.also(in: values), user: values[Slot("user")]?.words,
      isMe: values[Slot("me")] == .flag(true),
      isHidden: values[Slot("hidden")] == .flag(true))
  }
}

/// One thing in the `Catalog`. It is written in parts, so that two people can change different parts of it.
protocol Listed: Identifiable, Sendable where ID == String {
  static var what: String { get }
  var written: [Slot: Value] { get }
  init?(id: String, _ values: [Slot: Value])
}

extension Listed {
  func also(_ names: Set<String>) -> [Slot: Value] {
    Dictionary(uniqueKeysWithValues: names.map { (Slot("also", $0), .flag(true)) })
  }
  static func also(in values: [Slot: Value]) -> Set<String> {
    Set(values.filter { $0.key.field == "also" && $0.value == .flag(true) }.map(\.key.key))
  }
}
