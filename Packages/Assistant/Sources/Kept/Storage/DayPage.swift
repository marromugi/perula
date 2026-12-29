import Foundation

/// One day, written up to be read like a short article.
public struct DayPage: Codable, Identifiable, Equatable {
  /// Something on this iPhone that the page tells of.
  public struct Subject: Codable, Hashable {
    public enum Kind: String, Codable { case item, entry, arrival, deed }
    public var kind: Kind
    public var id: UUID
    public init(_ kind: Kind, _ id: UUID) { (self.kind, self.id) = (kind, id) }
  }
  public struct Part: Codable, Equatable {
    public var heading: String
    public var words: String
    /// Stands in the words, and matters most there.
    public var strong: String?
    public var of: [Subject]
    public init(heading: String, words: String, strong: String? = nil, of: [Subject]) {
      (self.heading, self.words, self.strong, self.of) = (heading, words, strong, of)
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
  public var lead: String?
  public var parts: [Part]
  public var rest: [Rest]
  public var isRead: Bool
  public var id: String { day }

  public init(
    day: String, title: String, lead: String? = nil, parts: [Part], rest: [Rest] = [],
    isRead: Bool = false
  ) {
    (self.day, self.title, self.lead) = (day, title, lead)
    (self.parts, self.rest, self.isRead) = (parts, rest, isRead)
  }
}

/// `days.json`.
public struct DaysFile: Codable, Equatable {
  public var pages: [DayPage]
  public init(pages: [DayPage] = []) { self.pages = pages }

  public func page(_ day: String) -> DayPage? { pages.first { $0.day == day } }
  public mutating func put(_ page: DayPage) {
    pages = (pages.filter { $0.day != page.day } + [page]).sorted { $0.day > $1.day }
  }
  public mutating func read(_ day: String) {
    for index in pages.indices where pages[index].day == day { pages[index].isRead = true }
  }
}
