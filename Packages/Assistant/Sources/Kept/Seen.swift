import Foundation
import Together

/// What someone else shows this person, as it is to be drawn. It is worked out from what came each time, and is never put
/// among the person's own things: so it can't be changed, sent to Claude, or shown on to anyone.
public struct Seen: Identifiable {
  public let id: String
  public let companion: Companion.ID
  public private(set) var project: Project
  public private(set) var items: [KeptItem] = []
  public private(set) var plans: [Arrival] = []
  public private(set) var book: Notebook?
  public private(set) var entries: [Entry] = []
  /// The picture of each, wherever it is by now.
  public let pictures: [UUID: PictureKey]

  /// `me` and `name` are as in `Entry.become`.
  public init?(_ space: SharedProject, nameless: String, me: String, name: String) {
    guard space.isSeen else { return nil }
    let replica = space.replica
    (id, companion) = (space.id, space.companion)
    pictures = .init(
      space.picturesFromOther.compactMap { item, key in SharedProject.thing(item).map { ($0, key) }
      },
      uniquingKeysWith: { $1 })
    project = Project(id: space.project, name: space.name ?? "")
    if space.isBook == true {
      var book = Notebook(id: space.project, name: project.name, isMoney: false)
      book.become(replica.fields("book"))
      project.name = book.name
      entries = Self.things("entry:", replica).map { id, fields in
        var entry = Entry(id: id, notebook: space.project)
        entry.become(fields, in: book, me: me, name: name)
        return entry
      }.sorted { $0.day(book) > $1.day(book) }
      self.book = book
      return
    }
    let fields = replica.fields("project")
    project.name = fields["name"] ?? project.name
    project.day = KeptItem.day(fields["day"])?.date
    items = Self.things("item:", replica).map { id, fields in
      var item = KeptItem(id: id, state: .found)
      item.become(fields, in: space.project, nameless: nameless) { _ in true }
      return item
    }
    plans = Self.things("plan:", replica).map { id, fields in
      var plan = Arrival(id: id)
      plan.become(fields, in: space.project, isNew: true)
      return plan
    }
  }

  /// The newest first.
  private static func things(_ kind: String, _ replica: Replica) -> [(UUID, [String: String])] {
    replica.items.compactMap { item, words -> (Int, UUID, [String: String])? in
      guard item.hasPrefix(kind), !replica.isGone(item),
        let id = UUID(uuidString: String(item.dropFirst(kind.count)))
      else { return nil }
      return (words.values.map(\.stamp.count).min() ?? 0, id, replica.fields(item))
    }.sorted { ($0.0, $0.1.uuidString) > ($1.0, $1.1.uuidString) }.map { ($0.1, $0.2) }
  }
}
