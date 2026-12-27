import Assistant
import Foundation
import Testing
import Together

@testable import Kept

/// The other's iPhone may have a newer version, with words this one does not know. They are the other's, and telling
/// them back as this one read them would take them away from both.
struct NewerVersionTests {
  private let wedding = Project(name: "春の結婚式")
  private let hall = UUID()

  private func space(_ item: String, _ fields: [String: String], isBook: Bool = false)
    -> SharedProject
  {
    var space = SharedProject(
      id: "s", companion: "yuki", project: wedding.id, isMade: true, isHosted: false,
      isBook: isBook ? true : nil)
    hear(item, fields, &space)
    return space
  }
  private func hear(_ item: String, _ fields: [String: String], _ space: inout SharedProject) {
    var there = Replica()
    for name in space.replica.items.keys.sorted() {
      _ = there.set(name, space.replica.fields(name).mapValues(\.self))
    }
    for _ in 0..<5 { _ = there.set("clock", ["x": "\(UUID())"]) }
    if let change = there.set(item, fields.mapValues(\.self)) { _ = space.take(change) }
  }
  private func told(_ space: SharedProject) -> [String: [String: String?]] {
    space.outbox.reduce(into: [:]) {
      $0[$1.change.item, default: [:]].merge($1.change.fields) { $1 }
    }
  }

  private let newer = [
    "by": "yuki", "name": "川辺のホール", "about": "recipe", "kind": "式場",
    "fact.費用": "measured|10 円", "fact.人数": "said|", "fact.場所": "said| 駅 ",
    "shops": #"[{"id":"AAAAAAAA-0000-4000-8000-000000000001","name":"店","isSure":true,"stars":4}]"#,
  ]
  private func read(_ space: SharedProject) -> KeptItem {
    var item = KeptItem(id: hall, state: .found)
    item.become(space.replica.fields("item:\(hall)"), in: wedding.id, nameless: "写真") { _ in true }
    return item
  }
  private func tell(_ item: KeptItem, _ space: inout SharedProject) {
    Outgoing(wedding, [item], [], to: space, isForAgent: false, nameless: "写真")
      .tell(&space, others: [])
  }

  @Test func whatIsOnlyReadIsNotToldBack() {
    var space = space("item:\(hall)", newer)
    let item = read(space)
    #expect(item.shops.count == 1 && item.filed?.text(Filed.cost) == "10 円")
    tell(item, &space)
    #expect(told(space).isEmpty)
    #expect(space.replica.text("item:\(hall)", "about") == "recipe")
  }
  @Test func shopsThatCannotBeReadStay() {
    var fields = newer
    fields["shops"] = #"{"list":[]}"#
    var space = space("item:\(hall)", fields)
    let item = read(space)
    #expect(item.shops.isEmpty)
    tell(item, &space)
    #expect(told(space).isEmpty)
  }
  @Test func aListOfNoShopsIsNotToldBack() {
    var fields = newer
    fields["shops"] = "[]"
    var space = space("item:\(hall)", fields)
    tell(read(space), &space)
    #expect(told(space).isEmpty)
  }
  @Test func whatThePersonChangedIsTold() {
    var space = space("item:\(hall)", newer)
    var item = read(space)
    item.filed?.set(Filed.cost, "10 円", .said)
    item.shops[0].name = "別の店"
    item.finding?.kind = .event
    tell(item, &space)
    let told = told(space)["item:\(hall)"] ?? [:]
    #expect(Set(told.keys) == ["fact.費用", "shops", "about"])
    #expect(told["fact.費用"] == "said|10 円" && told["about"] == "event")
  }
  @Test func whatThePersonTookOffIsTakenOff() {
    var space = space("item:\(hall)", newer)
    var item = read(space)
    item.filed?.set(Filed.cost, nil, .said)
    item.shops = []
    tell(item, &space)
    #expect(told(space) == ["item:\(hall)": ["fact.費用": nil, "shops": nil]])
  }

  private let title = Field(name: "題", type: .text), stars = UUID(), broken = UUID(),
    entry = UUID()
  private func tellBook(_ space: inout SharedProject, _ change: (inout Entry) -> Void = { _ in }) {
    var book = Notebook(id: wedding.id, name: "", isMoney: false)
    book.become(space.replica.fields("book"))
    var one = Entry(id: entry, notebook: book.id)
    one.become("entry:\(entry)", of: space, in: book, me: "自分", name: "みなと")
    change(&one)
    Outgoing(book, [one], to: space, mine: ["自分"], name: "みなと").tell(&space, others: [])
  }
  private func book(isHosted: Bool = false) -> SharedProject {
    var space = space(
      "book",
      [
        "name": "本", "field.\(title.id)": "1|text|題", "field.\(stars)": "0|stars|星",
        "field.\(broken)": "?|text|形",
      ], isBook: true)
    space.isHosted = isHosted
    hear(
      "entry:\(entry)",
      [
        "by": "yuki", "at": "2026-12-24T00:00:00Z", "value.\(title.id)": "heard|春",
        "value.\(stars)": "written|5", "items": #"[{"id":"1","name":"米","price":100,"tax":8}]"#,
        "split": #"{"even":true}"#,
      ], &space)
    return space
  }

  @Test(arguments: [true, false]) func aFieldThatCannotBeReadStaysWithWhatIsInIt(isHosted: Bool) {
    var space = book(isHosted: isHosted)
    tellBook(&space)
    #expect(told(space)["entry:\(entry)"] == nil)
    // Whoever shares it also tells who else sees it.
    #expect((told(space)["book"] ?? [:]).keys.allSatisfy { !$0.hasPrefix("field.") })
    #expect(space.replica.text("book", "field.\(stars)") == "0|stars|星")
  }
  @Test(arguments: ["9223372036854775807", "-1"]) func anAbsurdNumberIsNotCountedOnFrom(
    _ number: String
  ) {
    let fields = ["a", "b"].map { Field(name: $0, type: .text) }
    let book = Notebook(name: "", isMoney: false, fields: fields)
    let known = fields.map { ("field.\($0.id)", "\(number)|text|\($0.name)") }
    let told = book.shared(knowing: .init(known) { $1 })
    #expect(fields.map { told["field.\($0.id)"] } == ["0|text|a", "1|text|b"])
  }
  @Test func fieldsPutInAnotherOrderAreNumberedAnew() {
    let first = Field(name: "a", type: .text), second = Field(name: "b", type: .text)
    let new = Field(name: "c", type: .text),
      book = Notebook(
        name: "", isMoney: false, fields: [second, first, new])
    let told = book.shared(knowing: [
      "field.\(first.id)": "0|text|a", "field.\(second.id)": "3|text|b",
    ])
    #expect(
      [second, first, new].map { told["field.\($0.id)"] } == ["3|text|b", "4|text|a", "5|text|c"])
  }
  @Test func whatIsWrittenBesideItIsTold() {
    var space = book()
    tellBook(&space) { one in
      one.values[title.id] = .init(text: "春", source: .said)
      one.items = nil
      one.split = [.init(name: "自分", amount: 1)]
    }
    #expect(
      told(space)["entry:\(entry)"] == [
        "value.\(title.id)": "said|春", "items": nil, "split": #"[{"amount":1,"name":"みなと"}]"#,
      ])
  }
  @Test func aFieldThatWasTakenOutIsTakenOutWithWhatIsInIt() {
    var space = book(isHosted: true)
    var book = Notebook(id: wedding.id, name: "本", isMoney: false)
    book.fields = []
    let one = Entry(id: entry, at: .distantPast, notebook: book.id)
    Outgoing(book, [one], to: space, mine: [], name: "").tell(&space, others: [])
    #expect(space.replica.text("book", "field.\(title.id)") == nil)
    #expect(space.replica.text("entry:\(entry)", "value.\(title.id)") == nil)
    #expect(space.replica.text("entry:\(entry)", "value.\(stars)") == "written|5")
  }
}
