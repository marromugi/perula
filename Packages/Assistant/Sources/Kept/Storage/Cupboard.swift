import Cards
import Foundation
import Together
import Vault

/// The one form that everything is kept in, seen as the files it was before. Of a file that changed, only what became
/// different is said in the new form, and what the files know nothing of stays as it is.
public struct Cupboard {
  /// What the app calls the group that a thing in no project is in, with what the person calls the groups.
  public typealias Group = (KeptItem, [String: String]) -> String

  public private(set) var contents: Vault.Contents
  public private(set) var files: KeptFiles
  private let group: Group

  public init(_ contents: Vault.Contents, group: @escaping Group) throws {
    (self.contents, files, self.group) = (contents, try KeptFiles(contents), group)
  }

  /// Makes it so, and says what has to be written.
  public mutating func change(to new: KeptFiles, at: Date = .now) throws -> Vault.Changes {
    var changes = Vault.Changes()
    guard new != files else { return changes }
    let book = contents.book
    let (known, renamed) = groups(called: new.called)
    var orders = Orders(book)
    orders.put(
      new.projects.projects.map(\.id.uuidString), files.projects.projects.map(\.id.uuidString))
    orders.put(new.notebooks.books.map(\.id.uuidString), files.notebooks.books.map(\.id.uuidString))
    orders.put(new.items.map(\.id.uuidString), files.items.map(\.id.uuidString))
    orders.put(
      new.notebooks.entries.map(\.id.uuidString), files.notebooks.entries.map(\.id.uuidString))
    orders.put(new.arrivals.map(\.id.uuidString), files.arrivals.map(\.id.uuidString))
    let place = { (id: String) in Carried.card(ofPlace: id, of: book.replica.me) }
    orders.put(new.places.map { place($0.id) }, files.places.map { place($0.id) })

    var (was, now) = (KeptFiles(called: files.called), KeptFiles(called: new.called))
    let moved = orders.moved
    let isMoved = { (id: UUID) in moved.contains(id.uuidString) }
    (was.projects.projects, now.projects.projects) = Self.different(
      files.projects.projects, new.projects.projects
    ) { isMoved($0.id) }
    (was.notebooks.books, now.notebooks.books) = Self.different(
      files.notebooks.books, new.notebooks.books
    ) { isMoved($0.id) }
    // What a value comes to depends on what its field holds.
    let books = Set((was.notebooks.books + now.notebooks.books).map(\.id))
    (was.notebooks.entries, now.notebooks.entries) = Self.different(
      files.notebooks.entries, new.notebooks.entries
    ) { isMoved($0.id) || books.contains($0.notebook) }
    let isCalledAnew = files.called != new.called
    (was.items, now.items) = Self.different(files.items, new.items) {
      isMoved($0.id) || (isCalledAnew && $0.filed == nil)
    }
    (was.arrivals, now.arrivals) = Self.different(files.arrivals, new.arrivals) { isMoved($0.id) }
    (was.places, now.places) = Self.different(files.places, new.places) {
      moved.contains(place($0.id))
    }

    var old = Moving(contents, known, orders.before)
    var next = Moving(contents, renamed, orders.after)
    for (name, id) in renamed where known[name] != id {
      if let before = known.first(where: { $0.value == id })?.key { old.name(before, id) }
      next.name(name, id)
    }
    try old.move(was, books: files.notebooks.books) { [group, files] in group($0, files.called) }
    try next.move(now, books: new.notebooks.books) { [group] in group($0, new.called) }

    var after = contents
    changes.cards = after.book.follow(old.book, to: next.book, keeping: Self.isGroup, at: at)
    let gone = Set(was.items.map(\.id)).subtracting(now.items.map(\.id))
    changes.cards += Self.clear(gone.flatMap { book.memos(on: $0.uuidString) }, in: &after.book, at)
    // A group stays when nothing is in it. Only what goes to it by itself is no longer said.
    for (_, id) in known where next.book.own(id) == nil {
      let gathers = (old.book.own(id)?.values ?? [:]).keys.filter {
        $0.field == OwnSlot.gathers("").field
      }
      if !gathers.isEmpty {
        changes.cards += after.book.set(
          id, Dictionary(uniqueKeysWithValues: gathers.map { ($0, nil) }), at: at)
      }
    }
    changes.listed = after.catalog.follow(old.catalog, to: next.catalog, at: at)
    changes.listed += rejoin(&after.catalog, new.notebooks.books, at)

    for shelf in [Vault.Shelf.reading, .call, .place] {
      let before = Dictionary(
        (old.shelves[shelf] ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      let there = next.shelves[shelf] ?? []
      let put = there.filter { before[$0.id] != $0 }
      let gone = Set(before.keys).subtracting(there.map(\.id))
      if !put.isEmpty { changes.put[shelf] = put }
      if !gone.isEmpty { changes.gone[shelf] = gone.sorted() }
      after.shelves[shelf] = Self.shelf(after.shelves[shelf] ?? [], put, gone)
    }
    if files.pockets != new.pockets { try next.shelve(new.pockets) }
    if files.projects.deeds != new.projects.deeds { try next.shelve(new.projects.deeds) }
    if files.days != new.days { try next.shelve(new.days) }
    if files.remembered != new.remembered { try next.shelve(new.remembered) }
    for (shelf, isNew) in [
      (Vault.Shelf.pocket, files.pockets != new.pockets),
      (.deed, files.projects.deeds != new.projects.deeds), (.day, files.days != new.days),
      (.memory, files.remembered.memories != new.remembered.memories),
      (.form, files.remembered.forms != new.remembered.forms),
    ] where isNew {
      changes.whole[shelf] = next.shelves[shelf] ?? []
      after.shelves[shelf] = changes.whole[shelf]
    }
    (contents, files) = (after, new)
    return changes
  }

  /// Puts the only shop of a thing on the thing itself, and gives the cards their templates. Nothing when that was done.
  /// The files are the same after it as before.
  mutating func reshape(at: Date = .now) throws -> Vault.Changes? {
    guard !contents.isShaped else { return nil }
    var orders = Orders(contents.book)
    let me = contents.book.replica.me
    for ids in [
      files.projects.projects.map(\.id.uuidString), files.notebooks.books.map(\.id.uuidString),
      files.items.map(\.id.uuidString), files.notebooks.entries.map(\.id.uuidString),
      files.arrivals.map(\.id.uuidString),
      files.places.map { Carried.card(ofPlace: $0.id, of: me) },
    ] { orders.put(ids, ids) }
    let (known, _) = groups(called: files.called)
    var old = Moving(contents, known, orders.before, isShaped: false)
    var next = Moving(contents, known, orders.before, isShaped: true)
    let called = files.called
    try old.move(files, books: files.notebooks.books) { [group] in group($0, called) }
    try next.move(files, books: files.notebooks.books) { [group] in group($0, called) }

    var (after, changes) = (contents, Vault.Changes())
    changes.cards = after.book.follow(old.book, to: next.book, keeping: Self.isGroup, at: at)
    // What pointed to a shop points to the thing it is on now.
    let homes = Dictionary(
      files.items.filter { $0.shops.count == 1 }.map {
        ($0.shops[0].id.uuidString, $0.id.uuidString)
      }, uniquingKeysWith: { a, _ in a })
    for id in after.book.replica.items.keys.sorted() {
      let moved = (after.book.own(id)?.values ?? [:]).compactMapValues { value -> Cards.Value?? in
        if case .card(let to) = value, let home = homes[to] { .some(.card(home)) } else { nil }
      }
      if !moved.isEmpty { changes.cards += after.book.set(id, moved, at: at) }
      // The files know nothing of what is written on a card.
      if let card = after.book.own(id), card[.template] == nil, !Article(on: card).pieces.isEmpty {
        changes.cards += after.book.set(id, [.template: OwnTemplate.article.value], at: at)
      }
    }

    changes.listed = after.catalog.follow(old.catalog, to: next.catalog, at: at)
    // Only the labels that are new can have made any others one.
    let new = Set(AppLabel.ofTemplates.map(\.id))
    let sames = Moving.sames(files.notebooks.books, after.catalog).filter { new.contains($0.value) }
    for (from, to) in sames.sorted(by: { $0.key < $1.key }) {
      changes.listed += after.catalog.separate(from, at: at)
      changes.listed += after.catalog.merge(from, into: to, at: at)
    }
    let seen = try KeptFiles(after)
    let other = seen.evened.different(from: files.evened)
    guard other.isEmpty else { throw Unlike(names: other) }
    (contents, files) = (after, seen)
    return changes
  }
  struct Unlike: Error { var names: [String] }

  private static func clear(_ ids: [Card.ID], in book: inout Book, _ at: Date) -> [Change] {
    guard !ids.isEmpty else { return [] }
    var old = Book(me: book.replica.me)
    for id in ids { old.set(id, [OwnSlot.was: Was.memo.value]) }
    return book.follow(old, to: Book(me: book.replica.me), at: at)
  }

  /// Makes a card of every memo that is a row yet. Nothing when there is none.
  mutating func partMemos(at: Date = .now) throws -> Vault.Changes? {
    var (after, changes) = (contents, Vault.Changes())
    let label = AppLabel.body.id
    for id in contents.book.replica.items.keys.sorted() {
      guard let card = contents.book.own(id) else { continue }
      var left: [Slot: Cards.Value?] = [:]
      for row in card.table(label).rows {
        let what = Article.Piece(row).what
        guard let memo = Article.memo(what, of: row.id, at: row.order, on: id),
          // One that went stays gone, and no other is written over.
          after.book.replica.items[memo.id] == nil
        else { continue }
        changes.cards += after.book.set(memo.id, memo.values.mapValues(Optional.some), at: at)
        left.merge(CardTable.removing(row.id, under: label, on: card)) { $1 }
        left[OwnSlot.memo(row.id)] = .card(memo.id)
      }
      if !left.isEmpty { changes.cards += after.book.set(id, left, at: at) }
    }
    guard !changes.cards.isEmpty else { return nil }
    let seen = try KeptFiles(after)
    var other = seen.different(from: files)
    if after.articles != contents.articles { other.append("articles") }
    guard other.isEmpty else { throw Unlike(names: other) }
    (contents, files) = (after, seen)
    return changes
  }

  /// Does edits to the cards themselves, and sees the files anew. All of them, or none.
  public mutating func apply(
    _ edits: [CardEdit], at: Date = .now
  ) throws -> (done: Cabinet.Done, changes: Vault.Changes) {
    var cabinet = Cabinet(book: contents.book, catalog: contents.catalog)
    let own = OwnSlot.written
    // The person said yes to what the app showed them, which it made of the same edits.
    let plan = try cabinet.plan(edits, at: at, own: own)
    let done = try cabinet.apply(edits, shown: plan, at: at, own: own).done
    return (done, try take(cabinet, done))
  }
  /// Puts back what was written over, and nothing that was changed since.
  public mutating func undo(_ done: Cabinet.Done, at: Date = .now) throws -> Vault.Changes {
    var cabinet = Cabinet(book: contents.book, catalog: contents.catalog)
    let back = cabinet.undo(done, at: at)
    return try take(cabinet, back)
  }
  private mutating func take(_ new: Cabinet, _ done: Cabinet.Done) throws -> Vault.Changes {
    var changes = Vault.Changes()
    (changes.cards, changes.listed) = (done.cards, done.listed)
    self = try Cupboard(
      Vault.Contents(book: new.book, catalog: new.catalog, shelves: contents.shelves), group: group)
    return changes
  }
  /// What was kept beside cards that were taken away, which stays for a while so that they can come back.
  var left: Vault.Changes {
    var changes = Vault.Changes()
    for shelf in [Vault.Shelf.reading, .call] {
      let gone = (contents.shelves[shelf] ?? []).map(\.id).filter { contents.book.own($0) == nil }
      if !gone.isEmpty { changes.gone[shelf] = gone.sorted() }
    }
    return changes
  }
  mutating func clear(_ left: Vault.Changes) {
    for (shelf, ids) in left.gone {
      contents.shelves[shelf]?.removeAll { ids.contains($0.id) }
    }
  }

  private static func shelf(
    _ all: [Vault.Record], _ put: [Vault.Record], _ gone: Set<String>
  ) -> [Vault.Record] {
    guard !put.isEmpty || !gone.isEmpty else { return all }
    var new = Dictionary(put.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
    let kept = all.filter { !gone.contains($0.id) }.map { new.removeValue(forKey: $0.id) ?? $0 }
    return kept + put.filter { new[$0.id] != nil }
  }

  private static func isGroup(_ card: Card) -> Bool { card[OwnSlot.was] == Was.shelf.value }

  /// The groups there are by name, as they were and with those that the person calls something else now.
  private func groups(
    called: [String: String]
  ) -> (known: [String: Card.ID], renamed: [String: Card.ID]) {
    var known: [String: Card.ID] = [:], gathers: [String: Card.ID] = [:]
    for id in contents.book.replica.items.keys.sorted() {
      guard let card = contents.book.own(id), Self.isGroup(card), let name = card.name else {
        continue
      }
      known[name] = known[name] ?? id
      for usual in card.all(OwnSlot.gathers("").field).keys { gathers[usual] = id }
    }
    var renamed = known
    for usual in Set(called.keys).union(files.called.keys).sorted()
    where files.called[usual] != called[usual] {
      guard let to = called[usual], renamed[to] == nil, let id = gathers[usual],
        let from = files.called[usual], renamed[from] == id,
        // Others may go there still, by themselves or by the person's word.
        !called.values.contains(from), !files.items.contains(where: { $0.shelf == from })
      else { continue }
      (renamed[from], renamed[to]) = (nil, id)
    }
    return (known, renamed)
  }

  /// Which labels are one follows from what they are called. Only where that came out otherwise than before is it said
  /// again, since the person may have put some together themselves.
  private func rejoin(_ catalog: inout Catalog, _ books: [Notebook], _ at: Date) -> [Change] {
    let old = Moving.sames(files.notebooks.books, contents.catalog)
    let new = Moving.sames(books, catalog)
    let other = Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }.sorted()
    var changes: [Change] = []
    for id in other where old[id] != nil { changes += catalog.separate(id, at: at) }
    for id in other { if let to = new[id] { changes += catalog.merge(id, into: to, at: at) } }
    if let (other, own) = Moving.otherOfMe(catalog) {
      changes += catalog.merge(other, into: own, at: at)
    }
    return changes
  }

  private static func different<Thing: Equatable & Identifiable>(
    _ old: [Thing], _ new: [Thing], _ isAnyway: (Thing) -> Bool
  ) -> ([Thing], [Thing]) {
    let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let now = new.filter { before[$0.id] != $0 || isAnyway($0) }
    let there = Set(new.map(\.id)), touched = Set(now.map(\.id))
    return (old.filter { touched.contains($0.id) || !there.contains($0.id) }, now)
  }
}

/// Where the things of each file stand. Those that stay in their order keep their numbers, so that something put before
/// all others does not write every one of them again.
private struct Orders {
  private let book: Book
  private(set) var before: [Card.ID: Decimal] = [:]
  private(set) var after: [Card.ID: Decimal] = [:]
  private(set) var moved: Set<Card.ID> = []
  init(_ book: Book) { self.book = book }

  mutating func put(_ ids: [Card.ID], _ old: [Card.ID]) {
    for id in old {
      if case .number(let number, _) = book.own(id)?[.order] { before[id] = number }
    }
    let known = ids.map { before[$0] }
    var numbers = known
    if let last = known.lastIndex(where: { $0 != nil }), let end = known[last] {
      for index in ids.indices where index > last { numbers[index] = end + Decimal(index - last) }
      var (index, next) = (last, end)
      while index > 0, let number = known[index - 1], number < next {
        (index, next) = (index - 1, number)
      }
      while index > 0 {
        (index, next) = (index - 1, next - 1)
        numbers[index] = next
      }
    } else {
      for index in ids.indices { numbers[index] = Decimal(index) }
    }
    for (id, number) in zip(ids, numbers) {
      after[id] = number
      if number != before[id] { moved.insert(id) }
    }
  }
}

extension Vault.Contents {
  /// What is written on every card that has something written on it.
  var articles: [Card.ID: Article] {
    book.replica.items.keys.reduce(into: [:]) { all, id in
      guard let card = book.withMemos(id) else { return }
      let article = Article(on: card)
      if !article.pieces.isEmpty { all[id] = article }
    }
  }
  /// The only shop of a thing is on the thing itself, and there are templates.
  var isShaped: Bool { catalog.replica.items[OwnTemplate.shop.id] != nil }
}
