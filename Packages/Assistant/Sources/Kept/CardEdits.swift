import Assistant
import Cards
import Foundation

/// What the scripts of one question would have of the cards, gathered so that the person sees it as one.
public nonisolated struct CardEdits: Equatable, Sendable {
  /// One thing a script did, as `cards.mjs` tells it.
  public enum Edit: Equatable, Sendable {
    case change(Change), add(Addition), arrange(Arrangement), thing(Thing), rework(Rework),
      lay(Laying), dress(Dressing), write(Writing), tally(Tallying)
  }
  public struct Change: Equatable, Sendable {
    public enum Home: Equatable, Sendable { case note(Card.ID), outside }
    public var id: Card.ID
    public var name: String?
    /// Nothing when it stays where it is.
    public var home: Home?
    /// Nothing in a field is written `.nothing`.
    public var fields: [String: Worth]
    public init(
      id: Card.ID, name: String? = nil, home: Home? = nil, fields: [String: Worth] = [:]
    ) { (self.id, self.name, self.home, self.fields) = (id, name, home, fields) }
  }
  public struct Addition: Equatable, Sendable {
    /// What the script calls it.
    public var id: Card.ID
    public var name: String
    public var home: Card.ID?
    public var about: Card.ID?
    /// Something to do has none.
    public var starts: Date?
    public var link: URL?
    public init(
      id: Card.ID, name: String, home: Card.ID? = nil, about: Card.ID? = nil, starts: Date? = nil,
      link: URL? = nil
    ) {
      (self.id, self.name, self.home, self.about) = (id, name, home, about)
      (self.starts, self.link) = (starts, link)
    }
  }

  static let (note, shelf, kind) = ("メモ", "棚", "分類")

  public private(set) var changes: [Change] = []
  public private(set) var additions: [Addition] = []
  public private(set) var arrangements: [Arrangement] = []
  public private(set) var things: [Thing] = []
  public private(set) var reworks: [Rework] = []
  /// The last one for each pocket.
  public private(set) var layings: [Laying] = []
  /// One for each pocket.
  public private(set) var dressings: [Dressing] = []
  /// The last one for each pocket.
  public private(set) var tallyings: [Tallying] = []
  /// The last one for each card.
  public private(set) var writings: [Writing] = []
  /// The ids that new cards get, by what the script calls them.
  public private(set) var made: [Card.ID: UUID] = [:]
  public init() {}

  public var isEmpty: Bool {
    changes.isEmpty && additions.isEmpty && arrangements.isEmpty && things.isEmpty
      && reworks.isEmpty && layings.isEmpty && dressings.isEmpty && writings.isEmpty
      && tallyings.isEmpty
  }
  /// What is put into a pocket may go into one that is made with it.
  private func home(_ id: Card.ID?) -> Card.ID? { id.map { made[$0]?.uuidString ?? $0 } }

  /// What comes later is written over what came before it.
  public mutating func take(_ edits: [Edit]) {
    for edit in edits {
      switch edit {
      case .add(var addition):
        addition.home = home(addition.home)
        additions.append(addition)
      case .thing(var thing):
        made[thing.id] = UUID()
        thing.home = home(thing.home)
        things.append(thing)
      case .rework(let rework):
        if rework.isNew { made[rework.id] = UUID() }
        reworks.append(rework)
      case .lay(let new):
        layings.removeAll { $0.id == new.id }
        layings.append(new)
      case .dress(var new):
        new.id = home(new.id) ?? new.id
        if let index = dressings.firstIndex(where: { $0.id == new.id }) {
          new.icon = new.icon ?? dressings[index].icon
          new.hue = new.hue ?? dressings[index].hue
          dressings[index] = new
        } else {
          dressings.append(new)
        }
      case .tally(let new):
        tallyings.removeAll { $0.id == new.id }
        tallyings.append(new)
      case .write(var new):
        // It may be on a card that is new as well.
        new.id = home(new.id) ?? new.id
        writings.removeAll { $0.id == new.id }
        writings.append(new)
      case .arrange(let new):
        if let index = arrangements.firstIndex(where: { $0.id == new.id }) {
          arrangements[index].take(new)
        } else {
          arrangements.append(new)
        }
      case .change(var new):
        if case .note(let id)? = new.home { new.home = home(id).map { .note($0) } }
        guard let index = changes.firstIndex(where: { $0.id == new.id }) else {
          changes.append(new)
          continue
        }
        if let name = new.name { changes[index].name = name }
        if let home = new.home {
          changes[index].home = home
          // A shelf is for what is in no project, and what else is known of a thing is for one that is.
          changes[index].fields = changes[index].fields.filter { field, _ in
            field == Self.note || (field == Self.shelf) == (home == .outside)
          }
        }
        changes[index].fields.merge(new.fields) { $1 }
      }
    }
  }
}

nonisolated extension CardEdits.Edit: Decodable {
  private enum Key: String, CodingKey {
    case does, id, kind, name, `in`, about, at, fields, link, done, date, away, parts,
      memos, gone, icon, color, tally
  }

  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: Key.self)
    let name = try box.decodeIfPresent(String.self, forKey: .name)
    let home = try box.decodeIfPresent(String.self, forKey: .in)
    let refuse = { (key: Key) in
      DecodingError.dataCorruptedError(forKey: key, in: box, debugDescription: "Not known here")
    }
    let id = try box.decode(String.self, forKey: .id)
    let kind = try box.decodeIfPresent(String.self, forKey: .kind)
    let fields = try box.decodeIfPresent([String: Worth].self, forKey: .fields) ?? [:]
    let does = try box.decode(String.self, forKey: .does)
    if let kind, let deed = try Self.rework(does, kind, name, home, fields, box) {
      self = .rework(.init(id: id, kind: kind, deed: deed))
      return
    }
    if does == "lay" {
      self = .lay(
        .init(id: id, parts: try box.decode([CardEdits.Laying.Part].self, forKey: .parts)))
      return
    }
    if does == "dress" {
      let icon = try box.decodeIfPresent(PocketLook.Icon.self, forKey: .icon)
      let hue = try box.decodeIfPresent(String.self, forKey: .color).map { color in
        guard let hue = PocketLook.colors.firstIndex(of: color) else { throw refuse(.color) }
        return hue
      }
      self = .dress(.init(id: id, icon: icon, hue: hue))
      return
    }
    if does == "tally" {
      let tally = try box.decodeIfPresent(String.self, forKey: .tally)
      self = .tally(.init(id: id, tally: tally))
      return
    }
    if does == "write" {
      self = .write(
        .init(
          id: id, memos: try box.decode([CardEdits.Writing.Memo].self, forKey: .memos),
          gone: try box.decode([String].self, forKey: .gone)))
      return
    }
    let starts = KeptItem.day(try box.decodeIfPresent(String.self, forKey: .at))
    let link = try box.decodeIfPresent(String.self, forKey: .link).map { words in
      guard let link = Arrival.page(words) else { throw refuse(.link) }
      return link
    }
    switch does {
    case "change" where kind != nil:
      guard starts?.hasTime ?? !box.contains(.at) else { throw refuse(.at) }
      self = .arrange(
        .init(
          id: id, name: name, starts: starts?.date,
          about: box.contains(.about)
            ? .some(try box.decodeIfPresent(String.self, forKey: .about)) : nil,
          link: box.contains(.link) ? .some(link) : nil,
          isDone: try box.decodeIfPresent(Bool.self, forKey: .done) ?? false))
    case "remove": self = .arrange(.init(id: id, isRemoved: true))
    case "change":
      self = .change(
        .init(
          id: id, name: name,
          home: home.map { .note($0) } ?? (box.contains(.in) ? .outside : nil),
          fields: fields))
    case "add" where kind == Rework.thing:
      guard name != nil || link != nil else { throw refuse(.name) }
      self = .thing(.init(id: id, name: name, home: home, link: link, fields: fields))
    case "add":
      guard let kind else { throw refuse(.kind) }
      guard (kind == Block.Changes.plan) == (starts?.hasTime == true) else { throw refuse(.at) }
      self = .add(
        .init(
          id: id, name: name ?? "", home: home,
          about: try box.decodeIfPresent(String.self, forKey: .about), starts: starts?.date,
          link: link))
    default: throw refuse(.does)
    }
  }

  private static func rework(
    _ does: String, _ kind: String, _ name: String?, _ home: Card.ID?, _ fields: [String: Worth],
    _ box: KeyedDecodingContainer<Key>
  ) throws -> Rework.Deed? {
    let day = try box.decodeIfPresent(String.self, forKey: .date)
    if let day, KeptItem.day(day)?.hasTime != false || day.utf8.count != 10 {
      throw DecodingError.dataCorruptedError(
        forKey: .date, in: box, debugDescription: "Not a day")
    }
    switch (does, kind) {
    case ("change", Rework.pocket):
      return .changePocket(
        name: name, day: box.contains(.date) ? .some(day) : nil,
        isAway: try box.decodeIfPresent(Bool.self, forKey: .away))
    case ("change", Rework.record): return .changeRecord(fields)
    case ("remove", Rework.record), ("remove", Rework.thing): return .remove
    case ("add", Rework.pocket): return .addPocket(name: name ?? "", day: day)
    case ("add", Rework.record):
      guard let home else {
        throw DecodingError.dataCorruptedError(
          forKey: .in, in: box, debugDescription: "In no pocket")
      }
      return .addRecord(home: home, fields)
    case ("remove", Rework.pocket):
      throw DecodingError.dataCorruptedError(
        forKey: .kind, in: box, debugDescription: "A pocket is put away, and not taken away")
    default: return nil
    }
  }
}

extension KeptItem {
  /// Goes to a project, or out of any, with all that is known of it. What comes into its first is still to be read.
  public mutating func go(to project: UUID?) {
    guard let project else { filed = nil; return }
    if filed == nil { filed = Filed(project: project) } else { filed?.project = project }
  }
  /// Takes in what a script would have of it, apart from where it goes, which has to be done before.
  public mutating func take(_ change: CardEdits.Change) {
    let wasWaiting = state == .waiting
    for (field, worth) in change.fields {
      let words = worth.written
      switch field {
      case CardEdits.note: note = words
      case CardEdits.shelf: if filed == nil { shelf = words }
      case CardEdits.kind:
        filed?.kind = words ?? Filed.other
        if filed?.kind == Filed.memo { state = .settled }
      default:
        // Read later, it would be there again.
        if words == nil, filed?.text(field) != nil, state == .waiting { state = .settled }
        filed?.set(field, words, .said)
      }
    }
    if let name = change.name {
      rename(name)
      // Read later, it would get another name.
      if state == .waiting {
        state = .settled
      }
    }
    if wasWaiting, state != .waiting { fillKind() }
  }
  /// What has no kind and is not read is shown as still to be read.
  private mutating func fillKind() {
    if filed != nil, filed?.kind == nil { filed?.kind = Filed.other }
  }
  private mutating func rename(_ name: String) {
    if filed?.kind == Filed.memo { text = name; return }
    var new =
      finding
      ?? SharedFinding(
        kind: .other, name: nil, summary: nil, places: [], starts: nil, ends: nil, hours: nil)
    new.name = name
    finding = new
  }

  /// Puts back what a change wrote over, and nothing the person changed since. `wrote` is how the change left it.
  public mutating func giveBack(_ change: CardEdits.Change, from old: KeptItem, wrote: KeptItem) {
    let said = { (item: KeptItem) in item.filed?.facts.filter(\.isPersons) ?? [] }
    let isTouched = said(self) != said(wrote)
    // Told before anything is put back, since what it is called depends on its kind too.
    let isNamed = change.name != nil && name == wrote.name
    let isOfKind = wrote.filed != nil && filed?.kind == wrote.filed?.kind
    if change.home != nil, filed?.project == wrote.filed?.project,
      old.filed?.project != wrote.filed?.project
    {
      if filed == nil || old.filed == nil {
        filed = old.filed
        // As it was read before it was read for the project, unless the person went on with it there.
        if old.filed == nil, !isTouched { (finding, shops) = (old.finding, old.shops) }
        (state, tries, next) = (old.state, old.tries, old.next)
      } else if let project = old.filed?.project {
        filed?.project = project
        // As it was before it was fitted to the other.
        if !isTouched, let before = old.filed {
          filed?.kind = before.kind
          filed?.facts = before.facts
        }
      }
    }
    for field in change.fields.keys {
      switch field {
      case CardEdits.note: if note == wrote.note { note = old.note }
      case CardEdits.shelf: if shelf == wrote.shelf { shelf = old.shelf }
      case CardEdits.kind: break
      default:
        if filed?.text(field) == wrote.filed?.text(field) {
          let fact = old.filed?.facts.first { $0.name == field }
          filed?.set(field, fact?.text, fact?.source ?? .said)
        }
      }
    }
    // It may have got one only because it was not to be read any more.
    if isOfKind, filed != nil, old.filed != nil { filed?.kind = old.filed?.kind }
    if isNamed {
      finding = old.finding
      // What came with its link meanwhile would not be fetched again.
      if wrote.text != old.text { text = old.text }
    }
    if state == wrote.state, filed?.project == old.filed?.project {
      (state, tries, next) = (old.state, old.tries, old.next)
    }
    // It will not be read any more to find out.
    if state != .waiting { fillKind() }
  }

  /// What the change comes to, for the person to see: only what is not so already. `nameOf` tells what a project is called.
  public func rows(
    _ change: CardEdits.Change, called title: String, _ nameOf: (UUID) -> String?
  ) -> [Block.Changes.Row] {
    var after = self
    switch change.home {
    case .outside?: after.go(to: nil)
    case .note(let id)?: UUID(uuidString: id).map { after.go(to: $0) }
    case nil: break
    }
    let isMoved = after.filed?.project != filed?.project
    after.take(change)
    var rows: [Block.Changes.Row] = []
    let add = { (what: String, was: String?, now: String?) in
      guard was != now else { return }
      let worth = { (words: String?) in words.map { Worth(written: $0) } }
      rows.append(.init(card: change.id, name: title, what: what, was: worth(was), now: worth(now)))
    }
    if change.name != nil { add(Block.Changes.name, name, after.name) }
    if isMoved {
      add(
        Block.Changes.home, (filed?.project).flatMap(nameOf), (after.filed?.project).flatMap(nameOf)
      )
    }
    // Out of any project, what was known of it there is gone.
    let left =
      after.filed == nil && filed != nil
      ? [CardEdits.kind] + (filed?.facts.map(\.name) ?? []) : []
    for field in Set(change.fields.keys).union(left).sorted(by: Self.isBefore) {
      switch field {
      case CardEdits.note: add(field, note, after.note)
      case CardEdits.shelf: if after.filed == nil { add(field, shelf, after.shelf) }
      case CardEdits.kind: add(field, filed?.kind, after.filed?.kind)
      default: add(field, filed?.text(field), after.filed?.text(field))
      }
    }
    return rows
  }
  /// As the screens have them, and any others by their names.
  private static func isBefore(_ one: String, _ other: String) -> Bool {
    let order = [CardEdits.kind, CardEdits.shelf] + Filed.names + [CardEdits.note]
    let place = { order.firstIndex(of: $0) ?? order.count }
    return (place(one), one) < (place(other), other)
  }
}

extension Filed {
  /// What was read of it anew, with what was known of it before or while it was read. Its kind is only there by
  /// then when they said it.
  public func keeping(_ said: Filed) -> Filed {
    var new = self
    new.kind = said.kind ?? kind
    for fact in said.facts where !isBetter(than: fact) {
      new.set(fact.name, fact.text, fact.source)
    }
    return new
  }
  /// Whether what was read may take the place of what is known. What it does not tell of stays, and so does an address.
  private func isBetter(than known: Fact) -> Bool {
    let isAddress =
      known.name == Self.place && known.source != .guessed && Address.isWritten(in: known.text)
    return !known.isPersons && !isAddress && text(known.name) != nil
  }
}

nonisolated extension Worth {
  /// As a fact has it. Nothing for what is to be taken away.
  var written: String? {
    switch self {
    case .words(let words):
      words.contains { !$0.isWhitespace }
        ? words.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    case .number(let number): "\(number)"
    case .money(let amount, let currency): "\(amount) \(currency)"
    case .flag, .card, .list, .parts, .nothing: nil
    }
  }
  init(written words: String) {
    self = Money(words).map { .money($0.amount, $0.currency) } ?? .words(words)
  }
}
