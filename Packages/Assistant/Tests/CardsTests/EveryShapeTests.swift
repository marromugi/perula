import Testing

@testable import Cards

/// Whatever can be drawn as things, and what holds between them, can be put in and read back. Not some of the shapes
/// but every one up to a size: what goes wrong with the form goes wrong in a small one.
struct EveryShape {
  private static let three = ["a", "b", "c"]
  private func things(_ ids: [String]) -> Book {
    var book = Book(me: "a")
    for id in ids { book.set(id, [.name: .text(id)]) }
    return book
  }

  /// Who likes whom, which box is on which, what follows what: circles and links to itself too.
  @Test func anyLinksBetweenThree() {
    let pairs = Self.three.flatMap { from in Self.three.map { (from, $0) } }
    for shape in 0..<(1 << pairs.count) {
      var book = things(Self.three)
      let links = pairs.indices.filter { shape >> $0 & 1 == 1 }.map { pairs[$0] }
      for (from, to) in links { book.set(from, [Slot("相手", to): .card(to)]) }
      let now = book.reading()
      for id in Self.three {
        #expect(
          Set(now.card(id)?.all("相手").keys.map(\.self) ?? [])
            == Set(links.filter { $0.0 == id }.map(\.1)))
        #expect(now.pointing(at: id).map(\.card.id) == links.filter { $0.1 == id }.map(\.0))
      }
    }
  }

  /// Who eats what at which party: a link between three things, which is a card of its own.
  @Test func anyLinksOfThreeThingsAtOnce() {
    let all = (0..<8).map { [$0 >> 2 & 1, $0 >> 1 & 1, $0 & 1].map(String.init) }
    for shape in 0..<(1 << all.count) {
      var book = things(["0", "1"])
      let links = all.indices.filter { shape >> $0 & 1 == 1 }.map { all[$0] }
      for (index, link) in links.enumerated() {
        let fields = zip(["誰", "何", "どこ"], link).map { (Slot($0), Value.card($1)) }
        book.set("link\(index)", Dictionary(uniqueKeysWithValues: fields))
      }
      let now = book.reading()
      let found = now.cards.values.filter { $0["誰"] != nil }.map { card in
        ["誰", "何", "どこ"].map { if case .card(let id) = card[$0] { id } else { "" } }
      }
      #expect(Set(found) == Set(links) && found.count == links.count)
    }
  }

  /// Every way four can be in one another.
  @Test func anyWayOfBeingInside() {
    let ids = ["0", "1", "2", "3"]
    var trees = 0
    for shape in 0..<625 {
      let homes = [shape % 5, shape / 5 % 5, shape / 25 % 5, shape / 125].map { $0 == 4 ? nil : $0 }
      let isTree = homes.indices.allSatisfy { start in
        Array(sequence(first: start, next: { homes[$0] }).prefix(5)).count < 5
      }
      guard isTree else { continue }
      trees += 1
      var book = things(ids)
      for (id, home) in homes.enumerated() {
        book.set(ids[id], [.home: home.map { .card(ids[$0]) }])
      }
      let now = book.reading()
      for (id, home) in homes.enumerated() {
        #expect(now.home(of: ids[id]) == home.map { ids[$0] })
        #expect(
          now.cards(in: ids[id]).map(\.id)
            == homes.indices.filter { homes[$0] == id }.map { ids[$0] })
      }
    }
    #expect(trees == 125)
  }

  /// Every order of four in one list, with every order of the same four in another.
  @Test func anyOrderInTwoLists() {
    func orders(_ ids: [String]) -> [[String]] {
      ids.isEmpty
        ? [[]] : ids.flatMap { first in orders(ids.filter { $0 != first }).map { [first] + $0 } }
    }
    let ids = ["a", "b", "c", "d"]
    for one in orders(ids) {
      for two in orders(ids) {
        var book = things(ids + ["一", "二"])
        for (list, order) in [("一", one), ("二", two)] {
          for (place, id) in order.enumerated() {
            book.set(id, [.shown(in: list): .number(.init(place), unit: nil)])
          }
        }
        let now = book.reading()
        #expect(now.cards(in: "一").map(\.id) == one && now.cards(in: "二").map(\.id) == two)
      }
    }
  }
}
