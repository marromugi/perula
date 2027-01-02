import Foundation

/// One day, as builds before wrote it up in a diary. No page is written or shown any more, and those the person has stay.
public struct DayPage: Codable, Identifiable, Equatable {
  /// Something on this iPhone that the page tells of.
  public struct Subject: Codable, Hashable {
    public enum Kind: String, Codable { case item, entry, arrival, deed }
    public var kind: Kind
    public var id: UUID
    public init(_ kind: Kind, _ id: UUID) { (self.kind, self.id) = (kind, id) }
  }
  public struct Source: Codable, Equatable {
    public var title: String
    public var link: URL
    public init(title: String, link: URL) { (self.title, self.link) = (title, link) }
  }
  public struct Part: Codable, Equatable {
    /// None where the title says it.
    public var heading: String?
    public var words: String
    public var of: [Subject]
    /// Where it was found, on a day nothing came about.
    public var sources: [Source]?
    public init(
      heading: String?, words: String, of: [Subject] = [], sources: [Source]? = nil
    ) {
      (self.heading, self.words, self.of, self.sources) = (heading, words, of, sources)
    }
  }
  /// What no part tells of, by its name.
  public struct Rest: Codable, Equatable {
    public var name: String
    public var subject: Subject
    public init(name: String, subject: Subject) { (self.name, self.subject) = (name, subject) }
  }

  /// Like 2026-12-24.
  public var day: String
  public var title: String
  public var parts: [Part]
  public var rest: [Rest]
  public var isRead: Bool
  public var id: String { day }

  public init(
    day: String, title: String, parts: [Part], rest: [Rest] = [], isRead: Bool = false
  ) {
    (self.day, self.title) = (day, title)
    (self.parts, self.rest, self.isRead) = (parts, rest, isRead)
  }
}

/// `days.json`.
public struct DaysFile: Codable, Equatable {
  public var pages: [DayPage]
  public init(pages: [DayPage] = []) { self.pages = pages }
}
