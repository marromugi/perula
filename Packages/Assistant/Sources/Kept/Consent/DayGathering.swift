import Assistant
import Foundation

/// What came about in one day, as far as the person lets it go. Where they were is never among it.
public struct DayGathering {
  /// Like 2026-12-24.
  public let day: String
  public let all: [(subject: DayPage.Subject, happened: Happened)]

  /// The day before `now`. `nameless` is what the app calls a thing without a name.
  public init(
    before now: Date, items: [KeptItem], projects: ProjectsFile, notebooks: NotebooksFile,
    arrivals: [Arrival], permits: Permits, nameless: String, calendar: Calendar = .current
  ) {
    let today = calendar.startOfDay(for: now)
    let start = calendar.date(byAdding: .day, value: -1, to: today) ?? today
    day = String(KeptItem.moment(start, in: calendar.timeZone).prefix(10))
    let isThen = { (at: Date) in start <= at && at < today }
    // A no to a kind holds here as well.
    let may = { (kind: Permits.Kind) in permits.may(.days) == true && permits.may(kind) != false }
    let clock = { (at: Date) in String(KeptItem.moment(at, in: calendar.timeZone).suffix(5)) }
    let named = { (id: Project.ID?) in projects.projects.first { $0.id == id }?.name }
    var found: [(at: Date, subject: DayPage.Subject, happened: Happened)] = []

    if may(.collected) {
      let deeds = projects.deeds.filter { isThen($0.at) }
      let new = items.filter { isThen($0.at) }
      for item in new {
        let own = deeds.filter { $0.item == item.id }
        var facts = Dictionary(
          (item.filed?.facts ?? []).map { ($0.name, $0.text) }, uniquingKeysWith: { one, _ in one })
        facts["要約"] = item.finding?.summary
        facts["メモ"] = item.note
        let words = own.map(\.words).joined(separator: "\n")
        found.append(
          (
            item.at, .init(.item, item.id),
            Happened(
              at: clock(item.at), who: own.contains { $0.by != nil } ? .other : .person,
              did: .kept, name: item.name ?? nameless, place: named(item.filed?.project),
              words: words.isEmpty ? nil : words, facts: facts)
          ))
      }
      let isNew = Set(new.map(\.id))
      for deed in deeds where !(deed.item.map(isNew.contains) ?? false) {
        let item = items.first { $0.id == deed.item }
        let project = named(deed.project)
        found.append(
          (
            deed.at, .init(.deed, deed.id),
            Happened(
              at: clock(deed.at), who: deed.by == nil ? .perula : .other, did: .changed,
              name: item?.name ?? project ?? nameless, place: project,
              words: [deed.words, deed.note].compactMap(\.self).joined(separator: "\n"),
              facts: Dictionary(
                deed.facts.map { ($0.name, $0.text) }, uniquingKeysWith: { one, _ in one }))
          ))
      }
    }
    if may(.records) {
      for entry in notebooks.entries where isThen(entry.at) {
        guard let book = notebooks.books.first(where: { $0.id == entry.notebook }) else { continue }
        let facts = book.shown.compactMap { field in
          entry.values[field.id].map { (field.name, $0.text) }
        }
        found.append(
          (
            entry.at, .init(.entry, entry.id),
            Happened(
              at: clock(entry.at), who: .person, did: .recorded,
              name: entry.name(book) ?? book.name, place: book.name, words: entry.request,
              facts: Dictionary(facts, uniquingKeysWith: { one, _ in one }))
          ))
      }
    }
    if may(.todos) {
      for arrival in arrivals where arrival.answer == .yes {
        guard let answered = arrival.answered, isThen(answered) else { continue }
        found.append(
          (
            answered, .init(.arrival, arrival.id),
            Happened(
              at: clock(answered), who: .person, did: .finished,
              name: KeptItem.unlessBlank(arrival.title) ?? nameless, place: named(arrival.project))
          ))
      }
    }
    all = found.sorted { $0.at < $1.at }.map { ($0.subject, $0.happened) }
  }

  /// What kinds of things the person keeps most, to find something for a quiet day by. Never what they kept, and one
  /// thing alone tells of no liking.
  public static func likes(_ items: [KeptItem], permits: Permits) -> [String] {
    guard permits.may(.days) == true, permits.may(.collected) != false else { return [] }
    let kinds = items.compactMap(\.filed?.kind).filter { $0 != Filed.other && $0 != Filed.memo }
    return Dictionary(grouping: kinds, by: \.self).filter { $0.value.count > 1 }.sorted {
      ($1.value.count, $0.key) < ($0.value.count, $1.key)
    }
    .prefix(5).map(\.key)
  }

  /// The pockets, the one added to last first, with what kinds of things each holds. Never what is in them.
  public static func pockets(
    _ kept: [(name: String, items: [KeptItem])], _ notebooks: NotebooksFile, permits: Permits
  ) -> [PocketOutline] {
    guard permits.may(.days) == true else { return [] }
    var found: [(at: Date, pocket: PocketOutline)] = []
    if permits.may(.collected) != false {
      found += kept.map { name, items in
        let kinds = Dictionary(
          grouping: items.compactMap(\.filed?.kind).filter {
            $0 != Filed.other && $0 != Filed.memo
          }, by: \.self)
        return (
          items.map(\.at).max() ?? .distantPast,
          PocketOutline(
            name: name, holds: items.count,
            kinds: kinds.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map(\.key))
        )
      }
    }
    if permits.may(.records) != false {
      found += notebooks.books.map { book in
        let entries = notebooks.entries.filter { $0.notebook == book.id }
        return (
          entries.map(\.at).max() ?? .distantPast,
          PocketOutline(name: book.name, holds: entries.count, kinds: [])
        )
      }
    }
    return found.filter { $0.pocket.holds > 0 && KeptItem.unlessBlank($0.pocket.name) != nil }
      .sorted { $0.at > $1.at }.map(\.pocket)
  }

  public func page(_ written: WrittenDay) -> DayPage {
    DayPage(
      day: day, title: written.title,
      parts: written.parts.map { part in
        .init(
          heading: part.heading, words: part.words,
          of: part.of.map { all[$0].subject })
      },
      rest: written.rest.map { .init(name: all[$0].happened.name, subject: all[$0].subject) })
  }
}
