import Assistant
import Foundation

/// What of a kept thing others are given, field by field. Another iPhone reads what this one writes, whichever of the
/// two is older.
extension KeptItem {
  /// Its name, link, kind, facts, place and note. Its picture is told of by `Outgoing`, and nothing of when the person was there.
  ///
  /// Every field is there, with nothing in it when it is empty: one left out would stay on the other iPhone. What has
  /// no name of its own goes by `nameless`.
  public func shared(nameless: String) -> [String: String?] {
    var all: [String: String?] = [
      "name": shownName ?? nameless, "link": link?.absoluteString, "note": note,
      "kind": filed?.kind,
      "about": (finding?.kind ?? .other).rawValue, "summary": finding?.summary,
      "shops": shops.isEmpty ? nil : shops.shared,
    ]
    for name in Filed.names {
      let fact = filed?.facts.first { $0.name == name }
      all.updateValue(fact?.shared, forKey: "fact.\(name)")
    }
    return all
  }

  /// Makes it what the fields say. `isTheirs` tells whether the other person was the last to write a field, and `own`
  /// are the names of the person's own that the fields speak of. A fact under any other such name stays.
  public mutating func become(
    _ fields: [String: String], in project: Project.ID, nameless: String, own: Set<String> = [],
    isTheirs: (String) -> Bool
  ) {
    var filed =
      if let filed = self.filed, filed.project == project { filed } else {
        Filed(project: project)
      }
    filed.kind = fields["kind"]
    filed.take(Filed.names + own.sorted(), fields, isTheirs: isTheirs)
    let wasMemo = self.filed?.kind == Filed.memo
    // What the others were told, also where that was only that it has no name.
    let own = names.isEmpty ? nil : shownName ?? nameless
    self.filed = filed
    (link, note) = (fields["link"].flatMap(Arrival.page), fields["note"])
    shops = fields["shops"].flatMap([Shop].init) ?? []
    // Without one, it goes on being called what the others were told.
    let told = fields["name"].flatMap(Self.unlessBlank)
    let name = told ?? own ?? nameless
    let isMemo = filed.kind == Filed.memo
    if isMemo {
      // The others are told the whole text of a memo, so one that went by another name takes that for its text. Only
      // where they made a memo of the start of a long text is the text kept.
      if wasMemo || told == nil || text.map({ String($0.prefix(60)) != name }) ?? true {
        text = name
      }
      state = .settled
    }
    let about = fields["about"].flatMap(SharedFinding.Kind.init) ?? .other
    guard
      (shownName ?? nameless) != name || (finding?.kind ?? .other) != about
        || finding?.summary != fields["summary"]
    else { return }
    finding = .init(
      kind: about, name: isMemo ? nil : told ?? own, summary: fields["summary"],
      places: finding?.places ?? [], starts: finding?.starts, ends: finding?.ends,
      hours: finding?.hours)
  }
}

extension Filed {
  /// Makes the facts under these names what the fields say.
  public mutating func take(
    _ names: [String], _ fields: [String: String], isTheirs: (String) -> Bool
  ) {
    for name in names {
      let fact = fields["fact.\(name)"].flatMap { Fact(name, shared: $0) }
      let isTold = fact?.source == .said && isTheirs("fact.\(name)")
      set(name, fact?.text, isTold ? .theirs : fact?.source ?? .guessed)
    }
  }
}

extension Fact {
  var shared: String { "\((source == .theirs ? .said : source).rawValue)|\(text)" }
  /// Nothing where the word has no text.
  fileprivate init?(_ name: String, shared word: String) {
    let parts = word.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    let text = (parts.last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    self.init(
      name: name, text: text,
      source: parts.first.flatMap { .init(rawValue: String($0)) } ?? .guessed)
  }
}

/// What this version would tell of a field when all it knows is what `word` said. A newer version may have written
/// something that this one reads only in part, and telling that back would take the rest away from both.
func retold(_ field: String, _ word: String) -> String? {
  let name = field.split(separator: ".", maxSplits: 1).first.map(String.init)
  return switch name {
  case "about": (SharedFinding.Kind(rawValue: word) ?? .other).rawValue
  case "fact": Fact("", shared: word)?.shared
  case "shops": [KeptItem.Shop](shared: word).flatMap { $0.isEmpty ? nil : $0.shared }
  case "field": Field(field, shared: word) == nil ? nil : word
  case "value": Value(shared: word)?.shared
  case "items": [Entry.Item](shared: word)?.shared
  case "split": [Entry.Share](shared: word)?.shared
  default: word
  }
}

extension Arrival {
  /// When it is told stays each person's own, apart from the first time.
  public var shared: [String: String?] {
    [
      "title": title, "starts": starts.map { $0.formatted(.iso8601) }, "item": kept?.uuidString,
      "done": starts == nil && answer == .yes ? "1" : nil, "link": link?.absoluteString,
    ]
  }
}
