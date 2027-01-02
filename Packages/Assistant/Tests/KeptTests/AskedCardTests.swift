import Cards
import Foundation
import Testing

@testable import Kept

struct AskedCardTests {
  private typealias Changes = Block.Changes
  private func aim(_ rows: (what: String, was: Worth?)...) -> Changes.Asked.Aim? {
    Changes.asked(rows.map { .init(card: "a", name: "x", what: $0.what, was: $0.was) }).first?.aim
  }

  @Test func asksOnceForEachCard() {
    let rows = [("a", "費用"), ("b", Changes.todo), ("a", "席")].map {
      Changes.Row(card: $0.0, name: $0.0, what: $0.1)
    }
    let asked = Changes.asked(rows)
    #expect(asked.map(\.id) == ["a", "b"] && asked[0].rows.map(\.what) == ["費用", "席"])
  }
  @Test func tellsWhatAYesDoes() {
    let at = Worth.words("2027-01-16T12:00")
    #expect(aim((Changes.plan, nil)) == .plan && aim((Changes.todo, nil)) == .todo)
    #expect(aim((Changes.pocket, nil), ("日付", nil)) == .make)
    #expect(aim((Changes.thing, nil), ("費用", nil)) == .add && aim((Changes.article, nil)) == .add)
    #expect(aim((Changes.starts, at)) == .move)
    #expect(aim((Changes.starts, at), (Changes.name, .words("x"))) == .change)
    #expect(aim((Changes.removed, at)) == .removePlan && aim((Changes.removed, nil)) == .removeTodo)
    #expect(aim((Changes.removedThing, nil)) == .remove)
    #expect(aim((Changes.memosGone, nil)) == .removeMemos)
    #expect(aim((Changes.memosGone, nil), ("費用", nil)) == .change)
  }
  @Test func tellsWhenItIs() {
    let at = Worth.words("2027-01-16T12:00")
    let plan = Changes.asked([.init(card: "a", name: "x", what: Changes.plan, now: at)])[0]
    #expect(plan.isOfCalendar && plan.when?.now == at && plan.when?.was == nil)
    #expect(!Changes.asked([.init(card: "a", name: "x", what: Changes.removed)])[0].isOfCalendar)
  }

  @Test func leavesOutOnlyWhatThePersonSaidNoTo() {
    var edits = CardEdits()
    edits.take([
      .add(.init(id: "n", name: "昼", starts: .now)), .arrange(.init(id: "P", isRemoved: true)),
      .change(.init(id: "A", name: "x")), .write(.init(id: "A", memos: [], gone: ["1"])),
      .rework(.init(id: "R", kind: Rework.record, deed: .remove)),
    ])
    #expect(edits.without([]) == edits)
    let left = edits.without(["A", "P"])
    #expect(left.additions.map(\.id) == ["n"] && left.reworks.map(\.id) == ["R"])
    #expect(left.changes.isEmpty && left.writings.isEmpty && left.arrangements.isEmpty)
    #expect(edits.without(["A", "P", "n", "R"]).isEmpty)
  }
  @Test func leavesOutWhatWasToGoIntoAPocketThatIsNotMade() {
    var edits = CardEdits()
    edits.take([
      .rework(.init(id: "p", kind: Rework.pocket, deed: .addPocket(name: "旅", day: nil))),
      .thing(.init(id: "t", name: "宿", home: "p")), .add(.init(id: "n", name: "電話", home: "p")),
      .change(.init(id: "A", home: .note("p"))), .dress(.init(id: "p", icon: nil, hue: 1)),
      .write(.init(id: "t", memos: [.init(text: "m")], gone: [])),
      .change(.init(id: "B", name: "x")),
    ])
    let left = edits.without(["p"])
    #expect(left.changes.map(\.id) == ["B"] && left.made.isEmpty)
    #expect(left.things.isEmpty && left.additions.isEmpty && left.dressings.isEmpty)
    #expect(left.writings.isEmpty && left.reworks.isEmpty)
    let bound = edits.bound(to: ["p"])
    #expect(bound.isSuperset(of: ["p", "t", "n", "A"]) && !bound.contains("B"))
    #expect(
      edits.without(["t"]).reworks.map(\.id) == ["p"] && edits.without(["t"]).writings.isEmpty)
  }
}
