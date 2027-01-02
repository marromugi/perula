import Foundation

/// Gathers whatever belongs to one undertaking, such as a wedding, until it is over.
public struct Project: Codable, Identifiable, Equatable {
  public var id: UUID
  public var at: Date
  public var name: String
  public var day: Date?
  public var isPutAway: Bool

  public init(
    id: UUID = UUID(), at: Date = .now, name: String, day: Date? = nil, isPutAway: Bool = false
  ) {
    (self.id, self.at, self.name, self.day, self.isPutAway) = (id, at, name, day, isPutAway)
  }
}

/// One thing known about something, and how it is known.
public struct Fact: Codable, Equatable, Identifiable {
  public enum Source: String, Codable { case written, said, guessed, looked, theirs, agent, told }
  public var name: String
  public var text: String
  public var source: Source
  public var id: String { name }
  /// Written by someone, and not read from what was shared.
  var isPersons: Bool { [.said, .told, .theirs, .agent].contains(source) }

  public init(name: String, text: String, source: Source) {
    (self.name, self.text, self.source) = (name, text, source)
  }
}

/// Where something kept was put, and what was read for it.
///
/// The names of the facts and the two kinds below are written down, sent to others, and known to the server. They stay
/// as they are in every language, and a screen shows its own words for them.
public struct Filed: Codable, Equatable {
  public static let cost = "費用"
  public static let people = "人数"
  public static let when = "日時"
  public static let place = "場所"
  public static let remark = "ひとこと"
  public static let names = [cost, people, when, place, remark]
  public static let other = "そのほか"
  public static let memo = "メモ"

  public var project: Project.ID
  public var kind: String?
  public var facts: [Fact]

  public init(project: Project.ID, kind: String? = nil, facts: [Fact] = []) {
    (self.project, self.kind, self.facts) = (project, kind, facts)
  }

  public func text(_ name: String) -> String? { facts.first { $0.name == name }?.text }

  public mutating func set(_ name: String, _ text: String?, _ source: Fact.Source) {
    let words = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let old = facts.firstIndex { $0.name == name }
    switch (words.isEmpty, old) {
    case (true, let old?): facts.remove(at: old)
    case (true, nil): break
    case (false, let old?): facts[old] = Fact(name: name, text: words, source: source)
    case (false, nil): facts.append(Fact(name: name, text: words, source: source))
    }
    facts.sort { Self.place(of: $0) < Self.place(of: $1) }
  }

  private static func place(of fact: Fact) -> Int { names.firstIndex(of: fact.name) ?? names.count }
}

/// Something the companion did, for the person to read.
public struct Deed: Codable, Identifiable, Equatable {
  /// What it was before and what the agent made of it. Nothing before, for something it put in.
  public struct Undo: Codable, Equatable {
    public var before: [String: String]?
    public var changed: [String]
    public var after: [String: String]?

    public init(
      before: [String: String]? = nil, changed: [String] = [], after: [String: String]? = nil
    ) {
      (self.before, self.changed, self.after) = (before, changed, after)
    }
  }
  /// What kind of news it is, for the face that brings it.
  public enum Sign: String, Codable { case added, like, day, done, near, time, met, gone }

  public var id: UUID
  public var at: Date
  public var project: Project.ID
  public var item: KeptItem.ID?
  public var words: String
  public var facts: [Fact]
  public var missing: [String]
  public var isSeen: Bool
  public var note: String?
  /// Who did it, when it was someone the project is shared with.
  public var by: String?
  /// A day someone else decided, which is not on this person's calendar.
  public var plan: UUID?
  /// Something new, put in by the other.
  public var isGift: Bool?
  /// The day it is about, when a day was decided.
  public var day: Date?
  /// How to take back what an outside agent did.
  public var undo: Undo?
  public var sign: Sign?

  public init(
    id: UUID = UUID(), at: Date = .now, project: Project.ID, item: KeptItem.ID? = nil,
    words: String, facts: [Fact] = [], missing: [String] = [], isSeen: Bool = false,
    note: String? = nil, by: String? = nil, plan: UUID? = nil, isGift: Bool? = nil,
    day: Date? = nil, undo: Undo? = nil, sign: Sign? = nil
  ) {
    (self.id, self.at, self.project, self.item) = (id, at, project, item)
    (self.words, self.facts, self.missing, self.isSeen) = (words, facts, missing, isSeen)
    (self.note, self.by, self.plan, self.isGift) = (note, by, plan, isGift)
    (self.day, self.undo, self.sign) = (day, undo, sign)
  }
}

/// `projects.json`.
public struct ProjectsFile: Codable, Equatable {
  public var projects: [Project]
  public var deeds: [Deed]

  public init(projects: [Project] = [], deeds: [Deed] = []) {
    (self.projects, self.deeds) = (projects, deeds)
  }
}
