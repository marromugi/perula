import Foundation

extension KeptFiles {
  /// How many times each kind of difference is there, by the file and what of it differs, such as `kept.shelf`. It
  /// tells nothing of what was kept. What says the same in other words is no difference.
  public nonisolated func differences(from other: KeptFiles) -> [String: Int] {
    let (a, b) = (evened, other.evened)
    let all = [
      Self.differences(a.items, b.items, "kept"),
      Self.differences(a.projects.projects, b.projects.projects, "projects"),
      Self.differences(a.projects.deeds, b.projects.deeds, "deeds"),
      Self.differences(a.notebooks.books, b.notebooks.books, "notebooks"),
      Self.differences(a.notebooks.entries, b.notebooks.entries, "entries"),
      Self.differences(a.arrivals, b.arrivals, "arrivals"),
      Self.differences(a.places, b.places, "places"),
    ]
    return all.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: +) }
  }

  private nonisolated static func differences<T: Equatable & Identifiable>(
    _ a: [T], _ b: [T], _ file: String
  ) -> [String: Int] {
    guard a != b else { return [:] }
    let (old, new) = (Dictionary(grouping: a, by: \.id), Dictionary(grouping: b, by: \.id))
    var found: [String: Int] = [:]
    for (id, these) in old {
      let those = new[id] ?? []
      if those.count < these.count {
        found["\(file).missing", default: 0] += these.count - those.count
      }
      for (this, that) in zip(these, those) where this != that {
        for field in fields(this, that) { found["\(file).\(field)", default: 0] += 1 }
      }
    }
    let extra = new.reduce(0) { $0 + max(0, $1.value.count - (old[$1.key]?.count ?? 0)) }
    if extra > 0 { found["\(file).extra"] = extra }
    if found["\(file).missing"] == nil, extra == 0, a.map(\.id) != b.map(\.id) {
      found["\(file).order"] = 1
    }
    return found
  }
  /// The names of the fields that differ.
  private nonisolated static func fields<T>(_ a: T, _ b: T) -> [String] {
    zip(Mirror(reflecting: a).children, Mirror(reflecting: b).children).filter {
      !isSame($0.value, $1.value)
    }.map { $0.0.label ?? "" }
  }
  private nonisolated static func isSame(_ a: Any, _ b: Any) -> Bool {
    func isSame<T: Equatable>(_ a: T) -> Bool { b as? T == a }
    return (a as? any Equatable).map { isSame($0) } ?? false
  }

  /// An amount or a number says the same without the zeros around it, a list with nothing in it no more than no list, and of the
  /// day of a project only the day was ever the person's to choose.
  private nonisolated var evened: KeptFiles {
    var files = self
    for index in items.indices {
      files.items[index].filed?.facts = (items[index].filed?.facts ?? []).map {
        Fact(name: $0.name, text: Self.evened($0.text), source: $0.source)
      }
    }
    files.projects.projects = projects.projects.map { project in
      var project = project
      project.day = project.day.map { KeptItem.calendar.startOfDay(for: $0) }
      return project
    }
    let numbers = Set(notebooks.books.flatMap(\.fields).filter { $0.type == .number }.map(\.id))
    files.notebooks.entries = notebooks.entries.map { entry in
      var entry = entry
      if entry.items == [] { entry.items = nil }
      if entry.split == [] { entry.split = nil }
      for (field, value) in entry.values {
        entry.values[field]?.text = Self.evened(value.text, isNumber: numbers.contains(field))
      }
      return entry
    }
    return files
  }
  private nonisolated static func evened(_ text: String, isNumber: Bool = false) -> String {
    if isNumber, case .number(let number, _) = Carried.read(text, isNumber: true) {
      return "\(number)"
    }
    return Money(text).map { "\($0.amount) \($0.currency)" } ?? text
  }
}
