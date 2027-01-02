import Cards
import Foundation
import Together

/// The one file that holds what the person keeps. Everything is read from it once, and after that only what changed is
/// written. Whoever opened it uses it alone, and has each write behind them when it returns, as with a file.
public final class Vault {
  /// What is this iPhone's own and is told to nobody. The names are written down, so they stay as they are.
  public enum Shelf: String, CaseIterable, Sendable {
    /// What the person had the agent remember.
    case memory
    /// The looks of screens that the agent keeps to fill again.
    case form
    /// The pages of the diary that builds before wrote.
    case day
    /// What the companion did, for the person to read.
    case deed
    /// How a pocket looks and what is laid out in it.
    case pocket
    /// How far the reading of something shared is.
    case reading
    /// What brings a card up.
    case call
    /// Whether the person was at a place last.
    case place
  }
  /// One thing on a shelf, in a form its owner knows how to read.
  public struct Record: Equatable, Sendable {
    public var id: String
    public var body: String
    public init(id: String, body: String) { (self.id, self.body) = (id, body) }
  }
  public struct Contents: Sendable {
    public var book: Book
    public var catalog: Catalog
    /// In the order they were put.
    public var shelves: [Shelf: [Record]]
    public init(book: Book, catalog: Catalog, shelves: [Shelf: [Record]] = [:]) {
      (self.book, self.catalog, self.shelves) = (book, catalog, shelves)
    }
  }
  /// What changed, to be written together.
  public struct Changes: Sendable {
    public var cards: [Change] = []
    public var listed: [Change] = []
    /// Shelves that are written anew, in their order.
    public var whole: [Shelf: [Record]] = [:]
    /// What is put on a shelf whose order says nothing, in place of what goes by the same id.
    public var put: [Shelf: [Record]] = [:]
    public var gone: [Shelf: [String]] = [:]
    public init() {}
    public var isEmpty: Bool {
      cards.isEmpty && listed.isEmpty && whole.isEmpty && put.isEmpty && gone.isEmpty
    }
  }
  private enum Side: String { case cards, catalog }

  /// The form this version writes. Each step from one to the next stays here, for whoever comes from an older one.
  private static let steps: [[String]] = [
    [
      // Whose words are whose, on this iPhone.
      "CREATE TABLE side (name TEXT PRIMARY KEY, me TEXT NOT NULL) WITHOUT ROWID",
      """
      CREATE TABLE word (
        side TEXT NOT NULL, item TEXT NOT NULL, field TEXT NOT NULL,
        text TEXT, count INTEGER NOT NULL, by TEXT NOT NULL, at REAL NOT NULL, unsaid INTEGER NOT NULL,
        PRIMARY KEY (side, item, field)) WITHOUT ROWID
      """,
    ]
      + ["memory", "day", "deed", "pocket", "reading", "call", "place"].map {
        "CREATE TABLE \($0) (id TEXT PRIMARY KEY, place INTEGER NOT NULL, body TEXT NOT NULL) WITHOUT ROWID"
      },
    [
      "CREATE TABLE form (id TEXT PRIMARY KEY, place INTEGER NOT NULL, body TEXT NOT NULL) WITHOUT ROWID"
    ],
  ]

  private let database: Database

  /// The folder has to be there. The file is made when it is not.
  public init(at file: URL) throws {
    database = try Database(file.path(percentEncoded: false))
    // A write that is cut off, as when the battery runs out, leaves what was there before.
    try database.run("PRAGMA journal_mode = WAL")
    try database.run("PRAGMA synchronous = FULL")
    try Self.bringUp(database)
  }

  private static func bringUp(_ database: Database) throws {
    try database.together {
      let version = try database.run("PRAGMA user_version").first?.first?.whole ?? 0
      guard version <= steps.count else {
        throw VaultError(
          kind: .newer, description: "Form \(version), and this knows \(steps.count)")
      }
      for step in steps[version...] { for words in step { try database.run(words) } }
      if version < steps.count { try database.run("PRAGMA user_version = \(steps.count)") }
    }
  }

  /// Nothing before `replace` was called for the first time.
  public func contents() throws -> Contents? {
    // Read as of one moment, whatever is being written.
    try database.together {
      guard let book = try replica(.cards), let catalog = try replica(.catalog) else { return nil }
      var shelves: [Shelf: [Record]] = [:]
      for shelf in Shelf.allCases {
        let rows = try database.run("SELECT id, body FROM \(shelf.rawValue) ORDER BY place, id")
        shelves[shelf] = rows.map { Record(id: $0[0].text ?? "", body: $0[1].text ?? "") }
      }
      return Contents(book: Book(book), catalog: Catalog(catalog), shelves: shelves)
    }
  }

  private func replica(_ side: Side) throws -> Replica? {
    guard
      let me = try database.run("SELECT me FROM side WHERE name = ?", [.text(side.rawValue)])
        .first?.first?.text
    else { return nil }
    var items: [String: [String: Replica.Word]] = [:]
    var unsaid: [String: Set<String>] = [:]
    try database.each(
      "SELECT item, field, text, count, by, at, unsaid FROM word WHERE side = ?",
      [[.text(side.rawValue)]]
    ) { row in
      guard let item = row[0].text, let field = row[1].text, let count = row[3].whole,
        let by = row[4].text, let at = row[5].real
      else { throw VaultError(kind: .broken, description: "A word is not whole") }
      items[item, default: [:]][field] = Replica.Word(
        text: row[2].text, stamp: Stamp(count: count, by: by),
        at: Date(timeIntervalSinceReferenceDate: at))
      if row[6] == .whole(1) { unsaid[item, default: []].insert(field) }
    }
    return Replica(me: me, items: items, unsaid: unsaid)
  }

  /// Everything anew, in place of what was there.
  public func replace(with contents: Contents) throws {
    try database.together {
      for table in ["side", "word"] + Shelf.allCases.map(\.rawValue) {
        try database.run("DELETE FROM \(table)")
      }
      for (side, replica) in [
        (Side.cards, contents.book.replica), (.catalog, contents.catalog.replica),
      ] {
        try database.run(
          "INSERT INTO side VALUES (?, ?)", [.text(side.rawValue), .text(replica.me)])
        try write(side, replica, replica.items.mapValues { Set($0.keys) })
      }
      for (shelf, records) in contents.shelves { try insert(records, on: shelf) }
    }
  }

  /// What the changes made of the cards and the catalog, all of it or none.
  public func write(
    _ cards: [Change], in book: Book, _ listed: [Change] = [], in catalog: Catalog? = nil
  ) throws {
    try database.together {
      try write(.cards, book.replica, Self.touched(cards))
      if let catalog { try write(.catalog, catalog.replica, Self.touched(listed)) }
    }
  }
  /// All of it or none. The contents are as they are with the changes made.
  public func write(_ changes: Changes, in contents: Contents) throws {
    try database.together {
      try write(.cards, contents.book.replica, Self.touched(changes.cards))
      try write(.catalog, contents.catalog.replica, Self.touched(changes.listed))
      for (shelf, records) in changes.whole {
        try database.run("DELETE FROM \(shelf.rawValue)")
        try insert(records, on: shelf)
      }
      for (shelf, ids) in changes.gone {
        try database.each("DELETE FROM \(shelf.rawValue) WHERE id = ?", ids.map { [.text($0)] })
      }
      for (shelf, records) in changes.put {
        try database.each(
          """
          INSERT INTO \(shelf.rawValue)
          VALUES (?, (SELECT COALESCE(MAX(place) + 1, 0) FROM \(shelf.rawValue)), ?)
          ON CONFLICT (id) DO UPDATE SET body = excluded.body
          """, records.map { [.text($0.id), .text($0.body)] })
      }
    }
  }
  /// All of a shelf anew.
  public func write(_ records: [Record], on shelf: Shelf) throws {
    try database.together {
      try database.run("DELETE FROM \(shelf.rawValue)")
      try insert(records, on: shelf)
    }
  }

  private static func touched(_ changes: [Change]) -> [String: Set<String>] {
    changes.reduce(into: [:]) { $0[$1.item, default: []].formUnion($1.fields.keys) }
  }
  /// The words as they stand now. Which of two is the later is for `Replica` alone to say.
  private func write(_ side: Side, _ replica: Replica, _ touched: [String: Set<String>]) throws {
    var rows: [[Database.Cell]] = []
    for (item, fields) in touched {
      let unsaid = replica.unsaid(item)
      for field in fields {
        guard let word = replica.items[item]?[field] else { continue }
        rows.append([
          .text(side.rawValue), .text(item), .text(field), word.text.map { .text($0) } ?? .nothing,
          .whole(word.stamp.count), .text(word.stamp.by),
          .real(word.at.timeIntervalSinceReferenceDate), .whole(unsaid.contains(field) ? 1 : 0),
        ])
      }
    }
    try database.each("INSERT OR REPLACE INTO word VALUES (?, ?, ?, ?, ?, ?, ?, ?)", rows)
  }
  private func insert(_ records: [Record], on shelf: Shelf) throws {
    try database.each(
      "INSERT INTO \(shelf.rawValue) VALUES (?, ?, ?)",
      records.enumerated().map { [.text($1.id), .whole($0), .text($1.body)] })
  }
}
