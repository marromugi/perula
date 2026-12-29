import Assistant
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
    /// None where the title says it.
    public var heading: String?
    public var words: String
    public var of: [Subject]
    /// Where it was found, on a day nothing came about.
    public var sources: [FoundPiece.Source]?
    public init(
      heading: String?, words: String, of: [Subject] = [], sources: [FoundPiece.Source]? = nil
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
  public init(day: String, _ found: FoundPiece) {
    self.init(
      day: day, title: found.title,
      parts: found.parts.map { .init(heading: $0.heading, words: $0.words, sources: $0.sources) })
  }

  /// It tells of what was found, since nothing came about.
  public var isQuiet: Bool { parts.contains { $0.sources != nil } }
  /// How long it takes to read, at 500 letters a minute.
  public var minutes: Int {
    let letters = parts.reduce(title.count) { $0 + ($1.heading?.count ?? 0) + $1.words.count }
    return max(1, (letters + 499) / 500)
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
  /// Those of the last quiet days, the newest first.
  public var foundTitles: [String] { pages.filter(\.isQuiet).prefix(14).map(\.title) }
  public mutating func read(_ day: String) {
    for index in pages.indices where pages[index].day == day { pages[index].isRead = true }
  }
}
