import Foundation

/// When something was said, so that both iPhones agree on which word is the later one, whatever their clocks show.
public struct Stamp: Codable, Comparable, Hashable, Sendable {
  public var count: Int
  public var by: String
  public init(count: Int, by: String) { (self.count, self.by) = (count, by) }
  public static func < (a: Stamp, b: Stamp) -> Bool { (a.count, a.by) < (b.count, b.by) }
}

/// What someone changed about one thing.
public struct Change: Codable, Equatable, Sendable {
  public var item: String
  /// Nothing where a field was emptied.
  public var fields: [String: String?]
  public var stamp: Stamp
  public var at: Date
  public init(item: String, fields: [String: String?], stamp: Stamp, at: Date) {
    (self.item, self.fields, self.stamp, self.at) = (item, fields, stamp, at)
  }
}

/// What two people keep together, as this iPhone knows it. Whatever order changes come in, both end up with the same.
public struct Replica: Codable, Equatable, Sendable {
  public struct Word: Codable, Equatable, Sendable {
    public var text: String?
    public var stamp: Stamp
    public var at: Date
    public init(text: String?, stamp: Stamp, at: Date) {
      (self.text, self.stamp, self.at) = (text, stamp, at)
    }
  }
  public static let gone = "gone"
  /// What `gone` says when the thing is still there and only kept from the other.
  public static let withheld = "withheld"
  /// This iPhone, among the two.
  public let me: String
  private var clock = 0
  /// More than two people could ever say. A higher count is no honest one, and is not counted on from.
  private static let most = 1 << 53
  public private(set) var items: [String: [String: Word]] = [:]
  /// Words the other may have and this iPhone took back unsent, to be told again, empty or not.
  private var unsaid: [String: Set<String>]?
  public init(me: String = freshID()) { self.me = me }
  /// As it was written down in another form.
  public init(me: String, items: [String: [String: Word]], unsaid: [String: Set<String>]) {
    (self.me, self.items) = (me, items)
    self.unsaid = unsaid.isEmpty ? nil : unsaid
    // No word has a stamp above the clock, and the last one of all is never written over by an earlier.
    clock = items.values.lazy.flatMap(\.values).map(\.stamp.count).max() ?? 0
  }

  public func unsaid(_ item: String) -> Set<String> { unsaid?[item] ?? [] }

  public func text(_ item: String, _ field: String) -> String? { items[item]?[field]?.text }
  public func isGone(_ item: String) -> Bool { text(item, Self.gone) != nil }
  /// Taken away by the other, and not by this person.
  public func isGoneByOther(_ item: String) -> Bool {
    isGone(item) && items[item]?[Self.gone]?.stamp.by != me
  }
  /// Told of by the other alone.
  public func isOnlyByOther(_ item: String) -> Bool {
    items[item]?.values.allSatisfy { $0.stamp.by != me } ?? false
  }
  /// The fields the other emptied.
  public func emptiedByOther(_ item: String) -> Set<String> {
    Set((items[item] ?? [:]).filter { $0.value.text == nil && $0.value.stamp.by != me }.keys)
  }
  /// Everything known of one thing, without what was emptied.
  public func fields(_ item: String) -> [String: String] {
    (items[item] ?? [:]).compactMapValues(\.text)
  }

  /// Writes down what is different from what was known, for the other to hear. Nothing when nothing is.
  public mutating func set(_ item: String, _ fields: [String: String?], at: Date = .now) -> Change?
  {
    let new = fields.filter { text(item, $0.key) != $0.value || unsaid(item).contains($0.key) }
    guard !new.isEmpty else { return nil }
    clock += 1
    let change = Change(item: item, fields: new, stamp: Stamp(count: clock, by: me), at: at)
    write(change)
    return change
  }
  /// Forgets the words of a change that will not be sent after all. The thing itself stays known, since an earlier
  /// change may have told of it. What nothing but this knows is only marked as not told, for `isKept`.
  public mutating func unsay(_ change: Change, keeping isKept: (String) -> Bool = { _ in false }) {
    for field in change.fields.keys where items[change.item]?[field]?.stamp == change.stamp {
      if !isKept(field) { items[change.item]?[field]?.text = nil }
      unsaid = unsaid ?? [:]
      unsaid?[change.item, default: []].insert(field)
    }
  }
  /// The fields that are not as they were before.
  @discardableResult public mutating func take(_ change: Change) -> Set<String> {
    change.stamp.count <= Self.most ? write(change) : []
  }
  @discardableResult private mutating func write(_ change: Change) -> Set<String> {
    clock = max(clock, change.stamp.count)
    var changed: Set<String> = []
    for (field, text) in change.fields
    where (items[change.item]?[field]?.stamp).map({ $0 < change.stamp }) ?? true {
      if self.text(change.item, field) != text { changed.insert(field) }
      items[change.item, default: [:]][field] = Word(text: text, stamp: change.stamp, at: change.at)
      unsaid?[change.item]?.remove(field)
    }
    return changed
  }
}
