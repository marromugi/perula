import Foundation

/// The screen that splits a receipt among people who are known already. It is written as Claude writes its own, so
/// that whatever is said next can change it.
public enum SplitTool {
  /// What the screen goes over. Claude is given it too, so no one stands in it but those the receipt is split among.
  public struct Tables: Codable, Equatable {
    public struct Item: Codable, Equatable {
      public var id: String, name: String, price: Decimal
    }
    public struct Person: Codable, Equatable {
      public var id: String, name: String
    }
    public var shop: String, day: String, total: Decimal, items: [Item], people: [Person]

    /// `me` is what the person is called here. The others are numbered: their real ids stay on the iPhone.
    public init(
      shop: String, day: String, total: Decimal, items: [Entry.Item], me: String,
      others: [String] = []
    ) {
      (self.shop, self.day, self.total) = (shop, day, total)
      self.items = items.map { .init(id: $0.id, name: $0.name, price: $0.price) }
      people = [.init(id: "me", name: me)]
      others.forEach { add($0) }
    }
    public mutating func add(_ name: String) {
      guard !people.contains(where: { $0.name == name }) else { return }
      people.append(.init(id: "p\(people.count)", name: name))
    }
  }

  /// As it stands before anything was pressed, for someone who is added to come in with nothing of theirs yet.
  public static func untouched(_ tables: Tables) -> String? {
    struct Who: Encodable { var depth = 1, all: [String: [String]] }
    let ids = tables.people.map(\.id)
    let all = Dictionary(tables.items.map { ($0.id, ids) }, uniquingKeysWith: { $1 })
    return (try? JSONEncoder().encode(["who": Who(all: all)])).map {
      String(decoding: $0, as: UTF8.self)
    }
  }

  /// The same screen as Claude is given it to change. The notes are the person's alone: they name who sees the notebook.
  public static func asked(title: String, decide: String) -> String {
    plain(title: title, notes: [], decide: decide)
  }
  /// Everything is everyone's at first.
  public static func plain(title: String, notes: [String], decide: String) -> String {
    func text(_ words: String, _ more: [String: Any] = [:]) -> [String: Any] {
      more.merging(["t": "text", "text": words]) { $1 }
    }
    let quiet = ["size": "small", "tone": "quiet"]
    let part =
      "share(total, q in people, sum(i in items, i.price * has($who[i.id], q.id) / len($who[i.id])), p.id)"
    let sums: [String: Any] = [
      "t": "each", "of": "people", "as": "p", "layout": "row",
      "child": [
        "t": "column", "gap": "none",
        "children": [text("{p.name}", quiet), text("{yen(\(part))}", ["size": "title"])],
      ],
    ]
    let items: [String: Any] = [
      "t": "each", "of": "items", "as": "i",
      "child": [
        "t": "row", "align": "middle",
        "children": [
          [
            "t": "column", "gap": "none", "grow": 1,
            "children": [text("{i.name}"), text("{yen(i.price)}", quiet)],
          ],
          ["t": "pick", "bind": "who[i.id]", "from": "people", "many": true],
        ],
      ],
    ]
    let button: [String: Any] = [
      "t": "button", "text": plainly(decide),
      "when": "count(i in items, len($who[i.id]) == 0) == 0",
      "do": [
        "save": "split", "what": plainly(title),
        "parts": "{names(p in people, p.id + '=' + \(part))}",
      ],
    ]
    let tool: [String: Any] = [
      "say": plainly(title), "state": ["who": ["per": "items", "ids": "people"]],
      "view": [
        "t": "column", "gap": "large",
        "children": [text("{shop}・{day}・{yen(total)}", quiet), sums, items]
          + notes.map { text(plainly($0), quiet) } + [button],
      ],
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: tool, options: .sortedKeys) else {
      preconditionFailure("Only words, numbers and lists are written here")
    }
    return String(decoding: data, as: UTF8.self)
  }
  /// Braces would be read as something to work out, and a name may hold any.
  private static func plainly(_ words: String) -> String {
    words.filter { $0 != "{" && $0 != "}" }
  }
}
