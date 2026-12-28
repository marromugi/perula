import Assistant
import Foundation

public nonisolated struct Field: Codable, Identifiable, Equatable, Sendable {
  public var id: UUID
  public var name: String
  public var type: FieldType
  /// Taken off by the person. What was written under it stays.
  public var isHidden: Bool

  public init(id: UUID = UUID(), name: String, type: FieldType, isHidden: Bool = false) {
    (self.id, self.name, self.type, self.isHidden) = (id, name, type, isHidden)
  }
}

public nonisolated struct Value: Codable, Equatable, Sendable {
  public enum Source: String, Codable, Sendable { case written, said, guessed }
  public var text: String
  public var source: Source

  public init(text: String, source: Source) { (self.text, self.source) = (text, source) }
}

/// Keeps entries of one kind.
public nonisolated struct Notebook: Codable, Identifiable, Equatable, Sendable {
  public var id: UUID
  public var at: Date
  public var name: String
  public var isMoney: Bool
  public var fields: [Field]

  public init(
    id: UUID = UUID(), at: Date = .now, name: String, isMoney: Bool, fields: [Field] = []
  ) {
    (self.id, self.at, self.name) = (id, at, name)
    (self.isMoney, self.fields) = (isMoney, fields)
  }
  public init(_ shape: NotebookShape) {
    self.init(
      name: shape.name, isMoney: shape.isMoney,
      fields: shape.fields.map { Field(name: $0.name, type: $0.type) })
  }

  public var shown: [Field] { fields.filter { !$0.isHidden } }
  public var shape: NotebookShape {
    .init(name: name, isMoney: isMoney, fields: shown.map { .init(name: $0.name, type: $0.type) })
  }
  public func first(_ type: FieldType) -> Field? { shown.first { $0.type == type } }
}

public nonisolated struct Entry: Codable, Identifiable, Equatable, Sendable {
  /// A line of a receipt, as it was read. The lines may not add up to the total.
  public struct Item: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var price: Decimal

    public init(id: String, name: String, price: Decimal) {
      (self.id, self.name, self.price) = (id, name, price)
    }
  }
  public struct Share: Codable, Equatable, Sendable {
    public var name: String
    public var amount: Decimal

    public init(name: String, amount: Decimal) { (self.name, self.amount) = (name, amount) }
  }

  public var id: UUID
  public var at: Date
  public var notebook: Notebook.ID
  public var values: [Field.ID: Value]
  /// What it was read from.
  public var picture: String?
  public var wordsInPicture: String?
  public var request: String?
  public var items: [Item]?
  /// Who pays how much of the total.
  public var split: [Share]?
  /// The project it is shown in as well. It stays in its notebook, whose people alone see it.
  public var project: Project.ID?

  public init(
    id: UUID = UUID(), at: Date = .now, notebook: Notebook.ID, values: [Field.ID: Value] = [:],
    picture: String? = nil, wordsInPicture: String? = nil, request: String? = nil,
    items: [Item]? = nil, split: [Share]? = nil, project: Project.ID? = nil
  ) {
    (self.id, self.at, self.notebook, self.values) = (id, at, notebook, values)
    (self.picture, self.wordsInPicture, self.request) = (picture, wordsInPicture, request)
    (self.items, self.split, self.project) = (items, split, project)
  }
}

/// `notebooks.json`.
public nonisolated struct NotebooksFile: Codable, Sendable {
  public var books: [Notebook]
  public var entries: [Entry]

  public init(books: [Notebook] = [], entries: [Entry] = []) {
    (self.books, self.entries) = (books, entries)
  }
}
