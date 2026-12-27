import Kept
import SwiftUI

/// What others show this person, and who sees what is their own.
extension Still {
  func seen(_ id: String) -> Seen? { sharing.fromOthers.first { $0.id == id } }
  func owner(_ seen: Seen) -> String {
    sharing.people.first { $0.id == seen.companion }?.name ?? ""
  }
  /// Said below a thing that can only be seen.
  var seenOnly: String? {
    guard case .seenThing(let id, _) = place, let seen = seen(id) else { return nil }
    return seen.book == nil
      ? String(localized: .seenNote(owner(seen))) : String(localized: .seenNoteBook(owner(seen)))
  }

  /// Who sees a project, and the way to change it.
  func audience(_ thing: Sharing.Thing) -> Tile {
    let act = Tile.Act.open(.share(thing))
    if sharing.isTheirs(thing.id), let name = sharing.person(of: thing.id)?.name {
      let waits = sharing.waits(thing.id)
      return Tile(
        id: "share", wide: true, rows: waits.isEmpty ? 1 : 2,
        title: String(localized: .tileWith(name)),
        note: waits.isEmpty ? String(localized: .tileTogether) : "", late: waits, act: act)
    }
    if let agents = sharing.partner(of: thing.id), sharing.isFree(thing.id) {
      return Tile(
        id: "share", wide: true, rows: 1, title: agents, note: String(localized: .tileShown),
        act: act)
    }
    let said = sharing.said(thing.id), late = sharing.waits(thing.id)
    return Tile(
      id: "share", wide: true, rows: late.isEmpty ? 1 : 2, title: said.title,
      note: late.isEmpty ? said.note : "", late: late, isFramed: true, act: act)
  }

  private func look(_ seen: Seen, _ thing: UUID) -> Tile.Look {
    seen.pictures[thing].map {
      sharing.carrier.here.contains($0.id) ? .seen($0) : .coming
    } ?? .tint(.paper)
  }
  func shown(_ seen: Seen, _ date: Date) -> [Tile] {
    var all: [Tile] = []
    if let book = seen.book {
      all = seen.entries.map { entry in
        Tile(
          id: entry.id.uuidString, wide: true, rows: 1, title: entry.title(book),
          note: [KeptItem.say(entry.day(book), false), entry.money(book)?.said].dotted,
          act: .go(.seenThing(seen.id, entry.id)))
      }
    } else {
      let coming = seen.plans.filter { ($0.starts ?? .distantPast) > date }.sorted {
        ($0.starts ?? date) < ($1.starts ?? date)
      }
      all += coming.enumerated().map { index, plan in
        let day = plan.starts.map(Self.day) ?? ""
        return Tile(
          id: plan.id.uuidString, wide: true, rows: index == 0 ? 2 : 1, look: .tint(.navy),
          big: index == 0 ? day : nil, title: plan.title,
          note: [
            index == 0 ? nil : day, String(localized: .tileDecided(owner(seen))),
            String(localized: .tileNotInCalendar),
          ].dotted)
      }
      all += seen.items.map { item in
        Tile(
          id: item.id.uuidString, wide: seen.items.count == 1, look: look(seen, item.id),
          title: item.title,
          note: [item.filed?.kind.map(Filed.title), item.filed?.text(Filed.cost)].dotted,
          act: .go(.seenThing(seen.id, item.id)))
      }
      all += seen.plans.filter { $0.starts == nil }.map { todo in
        Tile(
          id: todo.id.uuidString, wide: todo.title.count > 11, rows: 1, title: todo.title,
          note: todo.answer == nil ? "" : String(localized: .todoDone), isDone: todo.answer != nil)
      }
      if let day = seen.project.day {
        all.append(
          Tile(
            id: "day", rows: 1, look: .tint(.amber), title: KeptItem.say(day, false),
            note: String(localized: .projectDay)))
      }
    }
    if all.isEmpty {
      all = [Tile(id: "empty", wide: true, rows: 1, title: String(localized: .seenEmpty))]
    }
    return all
  }

  func shown(_ seen: Seen, _ thing: UUID) -> [Tile] {
    func line(_ id: String, _ title: String, _ note: String) -> Tile {
      Tile(id: id, wide: true, rows: title.count > 40 ? 2 : 1, title: title, note: note)
    }
    if let book = seen.book, let entry = seen.entries.first(where: { $0.id == thing }) {
      let currency = entry.money(book)?.currency ?? "JPY"
      return [
        Tile(
          id: thing.uuidString, wide: true, rows: seen.pictures[thing] == nil ? 2 : 4,
          look: look(seen, thing), big: entry.money(book)?.said, title: entry.title(book),
          note: KeptItem.say(entry.day(book), false))
      ]
        + book.shown.compactMap { field in
          entry.values[field.id].map { line("f\(field.id)", said(field, $0), field.name) }
        }
        + (entry.items ?? []).map {
          line("i\($0.id)", $0.name, Money(amount: $0.price, currency: currency).said)
        }
        + (entry.split ?? []).enumerated().map {
          line(
            "s\($0)", "\($1.name) \(Money(amount: $1.amount, currency: currency).said)",
            String(localized: .entrySplit))
        }
    }
    guard let item = seen.items.first(where: { $0.id == thing }) else { return [] }
    var all = [
      Tile(
        id: thing.uuidString, wide: true, rows: seen.pictures[thing] == nil ? 2 : 4,
        look: look(seen, thing), title: item.title,
        note: [item.filed?.kind.map(Filed.title), item.note].compactMap(\.self).joined(
          separator: "\n"))
    ]
    all += (item.filed?.facts ?? []).map { line("f\($0.name)", $0.shown, Filed.title($0.name)) }
    if let shop = item.shops.first, shop.center != nil {
      all.append(
        Tile(
          id: "map", look: .map, title: String(localized: .tileMap), note: shop.station ?? "",
          act: .map(shop)))
    }
    if let link = item.link {
      all.append(
        Tile(
          id: "link", rows: 1, title: String(localized: .tileOrigin), note: link.host() ?? "",
          act: .link(link)))
    }
    return all
  }
}
