import Assistant
import Cards
import Foundation
import Vault

/// What a script would have of a pocket or a record, or that something kept goes. It is done to the cards themselves.
public nonisolated struct Rework: Equatable, Sendable {
  public enum Deed: Equatable, Sendable {
    /// Of the day, nothing at all when it stays, and nothing inside when it is taken away.
    case changePocket(name: String?, day: String??, isAway: Bool?)
    /// By the names of the columns. Nothing in one is written `.nothing`.
    case changeRecord([String: Worth])
    case remove
    case addPocket(name: String, day: String?)
    case addRecord(home: Card.ID, [String: Worth])
  }
  public static let (pocket, record, thing) = ("ノート", "記録", "もの")

  public var id: Card.ID
  public var kind: String
  public var deed: Deed
  public init(id: Card.ID, kind: String, deed: Deed) {
    (self.id, self.kind, self.deed) = (id, kind, deed)
  }
  var isNew: Bool {
    switch deed {
    case .addPocket, .addRecord: true
    default: false
    }
  }
}

nonisolated extension CardEdits {
  /// Something new to keep. With no name it is read to find one, as what the person shares is.
  public struct Thing: Equatable, Sendable {
    public var id: Card.ID
    public var name: String?
    public var home: Card.ID?
    public var link: URL?
    public var fields: [String: Worth]
    public init(
      id: Card.ID, name: String? = nil, home: Card.ID? = nil, link: URL? = nil,
      fields: [String: Worth] = [:]
    ) {
      (self.id, self.name, self.home) = (id, name, home)
      (self.link, self.fields) = (link, fields)
    }
  }
}

extension KeptItem {
  public init(_ new: CardEdits.Thing, id: UUID) {
    self.init(id: id, link: new.link)
    go(to: new.home.flatMap(UUID.init))
    take(.init(id: new.id, name: new.name, fields: new.fields))
  }
}

/// What the reworks of one question come to for what is kept now. What is no longer there is passed over.
public struct Reworking {
  private let files: KeptFiles
  private let contents: Vault.Contents
  private let made: [Card.ID: UUID]
  private let reworks: [Rework]

  public init(_ edits: CardEdits, in keeper: Keeper) {
    self.init(edits, keeper.files, keeper.contents)
  }
  init(_ edits: CardEdits, _ files: KeptFiles, _ contents: Vault.Contents) {
    (self.files, self.contents, made, reworks) = (files, contents, edits.made, edits.reworks)
  }

  /// A pocket that is made by them, as it will be.
  public func made(_ id: UUID) -> Project? {
    for rework in reworks where made[rework.id] == id {
      guard case .addPocket(let name, let day) = rework.deed else { continue }
      return Project(id: id, name: name, day: KeptItem.day(day)?.date)
    }
    return nil
  }

  // MARK: What is there

  private func project(_ id: Card.ID) -> Project? {
    files.projects.projects.first { $0.id.uuidString == id }
  }
  private func notebook(_ id: Card.ID) -> Notebook? {
    files.notebooks.books.first { $0.id.uuidString == id }
  }
  private func record(_ id: Card.ID) -> (entry: Entry, book: Notebook)? {
    files.notebooks.entries.first { $0.id.uuidString == id }.flatMap { entry in
      notebook(entry.notebook.uuidString).map { (entry, $0) }
    }
  }
  private func item(_ id: Card.ID) -> KeptItem? { files.items.first { $0.id.uuidString == id } }
  /// In the order of the notebook.
  private static func fields(
    _ said: [String: Worth], of book: Notebook
  ) -> [(field: Field, words: String?)] {
    var names: Set<String> = []
    return book.shown.compactMap { field in
      guard let worth = said[field.name], names.insert(field.name).inserted else { return nil }
      return (field, worth.written)
    }
  }

  // MARK: For the person to see

  /// Only what is not so already. `titleOf` tells what the app calls something kept.
  public func rows(_ titleOf: (KeptItem) -> String) -> [Block.Changes.Row] {
    reworks.flatMap { rows($0, titleOf) }
  }

  private func rows(_ rework: Rework, _ titleOf: (KeptItem) -> String) -> [Block.Changes.Row] {
    var rows: [Block.Changes.Row] = []
    func add(_ name: String, _ what: String, _ was: Worth?, _ now: Worth?) {
      guard was != now else { return }
      rows.append(.init(card: rework.id, name: name, what: what, was: was, now: now))
    }
    let words = { (text: String?) in text.map { Worth(written: $0) } }
    switch rework.deed {
    case .changePocket(let name, let day, let isAway):
      let project = project(rework.id)
      guard let old = project?.name ?? notebook(rework.id)?.name else { return [] }
      if let name { add(old, Block.Changes.name, .words(old), .words(name)) }
      guard let project else { return rows }
      if let day { add(old, Self.day, words(project.day.map(KeptItem.written)), words(day)) }
      if let isAway { add(old, Self.away, .flag(project.isPutAway), .flag(isAway)) }
    case .changeRecord(let said):
      guard let (entry, book) = record(rework.id) else { return [] }
      let title = Self.title(entry, book)
      for (field, text) in Self.fields(said, of: book) {
        add(title, field.name, words(entry.values[field.id]?.text), words(text))
      }
    case .remove:
      if let (entry, book) = record(rework.id) {
        rows = [
          .init(
            card: rework.id, name: Self.title(entry, book), what: Block.Changes.removedRecord,
            was: entry.money(book).map { .money($0.amount, $0.currency) }, home: book.name)
        ]
      } else if let item = item(rework.id) {
        rows = [
          .init(
            card: rework.id, name: titleOf(item), what: Block.Changes.removedThing,
            home: (item.filed?.project.uuidString).flatMap(project)?.name)
        ]
      }
    case .addPocket(let name, let day):
      rows = [.init(card: rework.id, name: name, what: Block.Changes.pocket)]
      add(name, Self.day, nil, words(day))
    case .addRecord(let home, let said):
      guard let book = notebook(home) else { return [] }
      let entry = entry(rework, said, book), title = Self.title(entry, book)
      rows = [.init(card: rework.id, name: title, what: Block.Changes.record, home: book.name)]
      for (field, text) in Self.fields(said, of: book) { add(title, field.name, nil, words(text)) }
    }
    return rows
  }
  static let day = "日付", away = "しまった"
  private static func title(_ entry: Entry, _ book: Notebook) -> String {
    entry.name(book) ?? book.name
  }
  private func entry(_ rework: Rework, _ said: [String: Worth], _ book: Notebook) -> Entry {
    Entry(
      id: made[rework.id] ?? UUID(), notebook: book.id,
      values: Dictionary(
        Self.fields(said, of: book).compactMap { field, words in
          words.map { (field.id, Kept.Value(text: $0, source: .said)) }
        }, uniquingKeysWith: { a, _ in a }))
  }

  // MARK: For the cards

  /// The things kept that go.
  private var removed: [Card.ID] {
    var seen: Set<Card.ID> = []
    return reworks.filter {
      $0.deed == .remove && item($0.id) != nil && seen.insert($0.id).inserted
    }.map(\.id)
  }
  /// What those that go point to, which goes along only when the person says so.
  public func others(_ titleOf: (KeptItem) -> String) -> Others {
    Others(of: Set(removed), files, contents, titleOf)
  }

  public func edits(at: Date = .now, withOthers: Bool = false) -> [CardEdit] {
    let removed = removed
    var isRemoved = false
    var people: [String: Person.ID] = [:]
    for (id, name) in contents.catalog.reading().everyone.sorted(by: { $0.key > $1.key }) {
      people[name] = id
    }
    var last = contents.book.reading().cards.values.reduce(Decimal(0)) { most, card in
      if case .number(let number, _) = card[.order] { max(most, number) } else { most }
    }
    var all: [CardEdit] = []
    let order = { () -> Cards.Value in
      last += 1
      return .number(last, unit: nil)
    }
    let write = { (said: [String: Worth], book: Notebook) -> [Slot: Cards.Value?] in
      var values: [Slot: Cards.Value?] = [:]
      for (field, words) in Self.fields(said, of: book) {
        let slot = Slot(field.id.uuidString)
        guard let words else {
          values[slot] = .some(nil)
          continue
        }
        if field.type == .person {
          let who = people[words] ?? UUID().uuidString
          if people.updateValue(who, forKey: words) == nil {
            all.append(.person(Person(id: who, name: words)))
          }
          values[slot] = .person(who)
        } else {
          values[slot] = Moving.value(words, field.type.kind)
        }
        values[.source(of: slot)] = .text(Kept.Value.Source.said.rawValue)
      }
      return values
    }
    let date = { (id: Card.ID, day: String?) in
      CardEdit.date(id, day.map { .day($0) }, under: AppLabel.day.id)
    }

    for rework in reworks {
      switch rework.deed {
      case .changePocket(let name, let day, let isAway):
        let isProject = project(rework.id) != nil
        guard isProject || notebook(rework.id) != nil else { continue }
        if let name {
          all.append(.set(rework.id, [.name: .text(name)]))
          if var template = contents.catalog.reading().templates[rework.id] {
            template.name = name
            all.append(.template(template))
          }
        }
        guard isProject else { continue }
        if let day { all.append(date(rework.id, day)) }
        if let isAway { all.append(.set(rework.id, [OwnSlot.away: .flag(isAway)])) }
      case .changeRecord(let said):
        guard let (entry, book) = record(rework.id) else { continue }
        let values = write(said, book)
        if !values.isEmpty { all.append(.set(rework.id, values)) }
        var after = entry
        for (field, words) in Self.fields(said, of: book) {
          after.values[field.id] = words.map { .init(text: $0, source: .said) }
        }
        after.dropOldSplit(book)
        if entry.split != nil, after.split == nil {
          for row in contents.book.own(rework.id)?.table(AppLabel.split.id).rows ?? [] {
            all.append(.removeRow(rework.id, AppLabel.split.id, row: row.id))
          }
        }
      case .remove:
        guard record(rework.id) != nil || item(rework.id) != nil else { continue }
        if record(rework.id) != nil {
          all.append(.remove(rework.id, withContents: false))
        } else if !isRemoved {
          isRemoved = true
          let others = Others(of: Set(removed), files, contents) { $0.name ?? "" }
          all += others.removal(of: removed, withOthers: withOthers, files, contents)
        }
      case .addPocket(let name, let day):
        guard let id = made[rework.id]?.uuidString else { continue }
        all.append(.addPocket(id, to: nil, name: name))
        all.append(
          .set(
            id,
            [
              OwnSlot.was: Was.project.value, OwnSlot.at: .instant(at), .order: order(),
              OwnSlot.away: .flag(false),
            ]))
        if let day { all.append(date(id, day)) }
      case .addRecord(let home, let said):
        guard let id = made[rework.id]?.uuidString, let book = notebook(home) else { continue }
        var values = write(said, book).compactMapValues(\.self)
        values.merge([
          OwnSlot.was: Was.entry.value, .template: .text(home), OwnSlot.at: .instant(at),
          .order: order(),
        ]) { $1 }
        all.append(.add(id, to: home, values))
      }
    }
    return all
  }
}
