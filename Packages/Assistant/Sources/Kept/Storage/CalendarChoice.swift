/// `calendars.json`: which of the iPhone's calendars are looked at, and which one takes the new plans.
public nonisolated struct CalendarChoice: Codable, Equatable, Sendable {
  public struct Name: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var account: String
    public init(id: String, title: String, account: String) {
      (self.id, self.title, self.account) = (id, title, account)
    }
  }
  /// One that is new on the iPhone is looked at, so only the others are kept.
  private var hidden: [Name] = []
  private var target: Name?

  public init() {}

  /// Nothing when none was chosen, or the chosen one is gone or takes nothing any more. The iPhone's own then takes them.
  public func target(among writable: [Name]) -> Name? {
    let found = target.map { Self.matches($0, writable) } ?? []
    return found.count == 1 ? found[0] : nil
  }
  public mutating func setTarget(_ name: Name?) { target = name }

  /// The one that takes the new plans is always looked at, or a plan would be gone as soon as it is made.
  public func hiddenIDs(among all: [Name], target: String?) -> Set<String> {
    Set(hidden.flatMap { Self.matches($0, all) }.map(\.id)).subtracting([target].compactMap(\.self))
  }
  public mutating func show(_ name: Name, _ isShown: Bool, among all: [Name]) {
    update(among: all)
    hidden.removeAll { $0.id == name.id }
    if !isShown { hidden.append(name) }
  }
  /// Writes down what each is called now, as that is all it can be known by once its id changes.
  public mutating func update(among all: [Name]) {
    let ids = hiddenIDs(among: all, target: nil)
    hidden = hidden.filter { Self.matches($0, all).isEmpty } + all.filter { ids.contains($0.id) }
    if let found = target(among: all) { target = found }
  }

  /// A full sync gives calendars new ids, so one whose id is gone is known by its names.
  private static func matches(_ kept: Name, _ all: [Name]) -> [Name] {
    if let same = all.first(where: { $0.id == kept.id }) { return [same] }
    return all.filter { $0.title == kept.title && $0.account == kept.account }
  }
}
