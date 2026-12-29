import Assistant
import Foundation

/// What of a notebook others are given, field by field. Fields the person took off are not among them, and neither are
/// a receipt's words or what was asked for with it. Its picture is told of by `Outgoing`.
extension Notebook {
  public var shared: [String: String?] { shared(knowing: [:]) }
  /// `known` is what is known of it between the two. A field keeps its number as long as the order is the same: this
  /// version may not know every field that is numbered.
  func shared(knowing known: [String: String]) -> [String: String?] {
    var all: [String: String?] = ["name": name, "isMoney": isMoney ? "1" : nil], last = -1
    for (index, field) in fields.enumerated() where !field.isHidden {
      let key = "field.\(field.id)"
      let number = known[key]?.split(separator: "|").first.flatMap { Int($0) } ?? index
      // No honest number is that high, and one could not count on from it.
      last = max(number < 1 << 32 ? number : index, last + 1)
      all[key] = "\(last)|\(field.type.rawValue)|\(field.name)"
    }
    return all
  }

  /// Makes it what the fields say. What this person took off stays as it is.
  public mutating func become(_ all: [String: String]) {
    name = all["name"] ?? name
    isMoney = all["isMoney"] != nil
    let theirs = all.compactMap { key, text -> (Int, Field)? in
      guard let field = Field(key, shared: text),
        let index = text.split(separator: "|").first.flatMap({ Int($0) })
      else { return nil }
      return (index, field)
    }.sorted { ($0.0, $0.1.id.uuidString) < ($1.0, $1.1.id.uuidString) }.map { _, field in
      var field = field
      field.isHidden = fields.contains { $0.id == field.id && $0.isHidden }
      return field
    }
    fields =
      theirs + fields.filter { mine in mine.isHidden && !theirs.contains { $0.id == mine.id } }
  }
}

extension Entry {
  /// `mine` are the words this iPhone writes for the person themself, and `name` is what the others know them by.
  public func shared(in book: Notebook, mine: Set<String>, name: String) -> [String: String?] {
    var all: [String: String?] = [
      "at": at.formatted(.iso8601), "items": items?.shared,
      "split": split.flatMap { shares in
        shares.map { Share(name: mine.contains($0.name) ? name : $0.name, amount: $0.amount) }
          .shared
      },
    ]
    for field in book.shown {
      all.updateValue(
        values[field.id]?.shared, forKey: "value.\(field.id)")
    }
    return all
  }

  /// Makes it what the two have. Someone it is used with may have put a field away, and what comes in it is kept all
  /// the same, or it would be emptied for both once the field is back.
  public mutating func become(
    _ item: String, of space: SharedProject, in book: Notebook, me: String, name: String
  ) {
    let all = space.replica.fields(item)
    become(all, in: book, me: me, name: name)
    if space.isHosted { return }
    let emptied = space.replica.emptiedByOther(item)
    for field in book.fields where field.isHidden {
      let key = "value.\(field.id)"
      if all[key] != nil || emptied.contains(key) {
        values[field.id] = all[key].flatMap(Value.init)
      }
    }
  }
  /// `me` is the word this iPhone writes for the person known as `name`.
  mutating func become(_ all: [String: String], in book: Notebook, me: String, name: String) {
    at = all["at"].flatMap { try? Date($0, strategy: .iso8601) } ?? at
    items = all["items"].flatMap([Item].init)
    split = all["split"].flatMap([Share].init)?.map {
      Share(name: $0.name == name ? me : $0.name, amount: $0.amount)
    }
    for field in book.shown { values[field.id] = all["value.\(field.id)"].flatMap(Value.init) }
  }
}

extension Field {
  /// Nothing where the word is none this version knows.
  init?(_ key: String, shared word: String) {
    let parts = word.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
    guard key.hasPrefix("field."), let id = UUID(uuidString: String(key.dropFirst(6))),
      parts.count == 3, Int(parts[0]) != nil, let type = FieldType(rawValue: String(parts[1]))
    else { return nil }
    self.init(id: id, name: String(parts[2]), type: type)
  }
}

extension Value {
  var shared: String { "\(source.rawValue)|\(text)" }
  init?(shared word: String) {
    let parts = word.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2 else { return nil }
    self.init(text: String(parts[1]), source: .init(rawValue: String(parts[0])) ?? .guessed)
  }
}

extension Array where Element: Codable {
  var shared: String? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) }
  }
  init?(shared word: String) {
    guard let all = try? JSONDecoder().decode([Element].self, from: Data(word.utf8)) else {
      return nil
    }
    self = all
  }
}

extension Arrival {
  /// Only a page on the web, since a link comes from Claude or from someone else.
  public nonisolated static func page(_ words: String) -> URL? {
    guard let link = URL(string: words), ["http", "https"].contains(link.scheme?.lowercased()),
      link.host()?.isEmpty == false
    else { return nil }
    return link
  }
  /// Makes it what the fields say. A day someone else decided is brought up an hour before.
  public mutating func become(_ all: [String: String], in project: Project.ID, isNew: Bool) {
    (title, self.project) = (all["title"] ?? "", project)
    kept = all["item"].flatMap { UUID(uuidString: $0) }
    link = all["link"].flatMap(Self.page)
    let starts = all["starts"].flatMap { try? Date($0, strategy: .iso8601) }
    let isOwnCue = !isNew && self.starts == starts && [.leaving, .home].contains(cue)
    if self.starts != starts {
      // Done once, and planned again.
      if starts != nil { (answer, answered) = (nil, nil) }
      (self.starts, at) = (starts, starts?.addingTimeInterval(-3600))
    }
    if isNew, starts == nil {
      at = all["at"].flatMap { try? Date($0, strategy: .iso8601) }
    }
    if !isOwnCue { cue = at == nil ? .undecided : .time }
    if starts == nil {
      (answer, answered) = all["done"] == nil ? (nil, nil) : (.yes, answered ?? .now)
    }
  }
}
