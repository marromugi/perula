import Foundation
import Testing
import Together

@testable import Cards

struct CabinetTests {
  private var cabinet = Cabinet(book: Book(me: "a"), catalog: Catalog(me: "a"))
  private let day = "日付", sum = "金額", who = "払った人", sort = "費目"
  private let rows = "品目", name = "品名", price = "値段"

  init() throws {
    let labels: [(String, ValueKind)] = [
      (day, .when), (sum, .money), (who, .person), (sort, .text), (rows, .table), (name, .text),
      (price, .money), ("店", .card),
    ]
    try cabinet.apply(
      labels.map { .label(CardLabel(id: $0.0, name: $0.0, kind: $0.1)) }
        + ["p", "q"].map { .person(Person(id: $0, name: $0)) }
        + [
          .template(
            CardTemplate(
              id: "t", name: "会計",
              fields: [
                CardField(.init(sum), rules: FieldRules(isRequired: true)),
                CardField(.init(who), rules: FieldRules(most: 1)),
                CardField(.init(sort), rules: FieldRules(choices: ["食費", "交通費"])),
                CardField(
                  .init(rows, price), rules: FieldRules(from: .money(0, currency: "JPY"))),
              ])), .addPocket("旅行", to: nil, name: "旅行"),
          .addPocket("1日目", to: "旅行", name: "1日目"), .addPocket("家計", to: nil, name: "家計"),
        ])
  }
  private var now: Book.Reading { cabinet.book.reading() }
  private func yen(_ amount: Decimal) -> Value { .money(amount, currency: "JPY") }
  /// Done as by a person who sees what it comes to and says yes.
  private mutating func press(_ edits: [CardEdit]) throws -> Cabinet.Done {
    let plan = try cabinet.plan(edits)
    return try cabinet.apply(edits, shown: plan).done
  }
  private func refused(_ edits: [CardEdit]) -> [CardProblem.Reason] {
    do {
      _ = try cabinet.plan(edits)
      return []
    } catch .refused(let problems) { return problems.map(\.reason) } catch { return [] }
  }

  // MARK: Doing and taking back

  @Test mutating func aPocketsDayIsSetMovedAndTakenOff() throws {
    try cabinet.apply([.date("旅行", .day("2027-01-03"), under: day)])
    guard case .card(let card)? = now.card("旅行")?[.date] else {
      Issue.record("It points to no card")
      return
    }
    #expect(now.home(of: card) == "旅行" && now.card(card)?[day] == .day("2027-01-03"))
    let span = Value.span(from: "2027-01-03", to: "2027-01-05", zone: nil)
    let done = try cabinet.apply([.date("旅行", span, under: day)]).done
    #expect(now.card(card)?[day] == span && now.cards(in: "旅行").count == 2)
    _ = cabinet.undo(done)
    #expect(now.card(card)?[day] == .day("2027-01-03"))
    _ = try press([.date("旅行", nil, under: day)])
    #expect(now.card(card) == nil && now.card("旅行")?[.date] == nil)
  }
  @Test mutating func whatIsUndoneIsAsItWas() throws {
    try cabinet.apply([
      .add("会計", to: "家計", [Slot(sum): yen(100), Slot(who, "p"): .person("p")]),
      .add("店", to: "1日目", [.name: .text("店")]),
    ])
    let before = now.cards
    for edits: [CardEdit] in [
      [.set("会計", [Slot(sum): yen(5), Slot(who, "p"): nil, Slot(sort): .text("食費")])],
      [.move("会計", to: "1日目")], [.move("1日目", to: "家計")], [.move("1日目", to: nil)],
      [.remove("会計", withContents: false)], [.remove("旅行", withContents: true)],
      [.remove("旅行", withContents: false)], [.remove("1日目", withContents: false)],
      [.date("旅行", .day("2027-01-03"), under: day)],
      [.add("新", to: "家計", [:]), .set("新", [Slot("店"): .card("店")]), .move("新", to: "旅行")],
    ] {
      let done = try press(edits)
      #expect(now.cards != before)
      _ = cabinet.undo(done)
      #expect(now.cards == before, "\(edits)")
    }
  }
  @Test mutating func whatWasChangedSinceIsNotPutBack() throws {
    try cabinet.apply([.add("会計", to: "家計", [Slot(sum): yen(100)])])
    let done = try press([
      .set("会計", [Slot(sum): yen(5), Slot(sort): .text("食費")]), .add("新", to: "家計", [:]),
    ])
    try cabinet.apply([.set("会計", [Slot(sum): yen(7)]), .set("新", [.name: .text("続き")])])
    _ = cabinet.undo(done)
    #expect(now.card("会計")?[sum] == yen(7) && now.card("会計")?[sort] == nil)
    #expect(now.card("新")?.name == "続き")
  }
  @Test mutating func undoingAMoveLeavesACardWhoseOldPocketIsGone() throws {
    try cabinet.apply([.add("会計", to: "1日目", [:])])
    let done = try press([.move("会計", to: "家計")])
    _ = try press([.remove("1日目", withContents: false)])
    _ = cabinet.undo(done)
    #expect(now.home(of: "会計") == "家計")
  }
  @Test mutating func anUndoCanBeUndone() throws {
    try cabinet.apply([.add("会計", to: "家計", [Slot(sum): yen(100)])])
    let done = try press([.remove("家計", withContents: true)])
    let back = cabinet.undo(done)
    #expect(now.home(of: "会計") == "家計")
    _ = cabinet.undo(back)
    #expect(now.card("会計") == nil && now.card("家計") == nil)
  }
  @Test mutating func takenOutWithoutWhatIsInItItGoesWhereThePocketWas() throws {
    try cabinet.apply([.add("会計", to: "1日目", [:])])
    _ = try press([.remove("1日目", withContents: false)])
    #expect(now.home(of: "会計") == "旅行")
  }
  @Test mutating func whatWasReadIsTheirsOnceThePersonPutItRight() throws {
    try cabinet.apply([
      .add("会計", to: "家計", [Slot(sum): yen(1), .source(of: Slot(sum)): .text("guessed")])
    ])
    try cabinet.apply([.set("会計", [Slot(sum): yen(1)])])
    #expect(now.card("会計")?[.source(of: Slot(sum))] != nil)
    try cabinet.apply([.set("会計", [Slot(sum): yen(2)])])
    #expect(now.card("会計")?[.source(of: Slot(sum))] == nil)
  }
  /// Whoever hears of the changes, or reads them from the database, has the same.
  @Test mutating func theChangesAreAllThatWasDone() throws {
    var other = cabinet.book
    var done = [try cabinet.apply([.add("会計", to: "家計", [Slot(sum): yen(1)])]).done]
    done.append(try press([.remove("家計", withContents: false)]))
    done.append(cabinet.undo(done[1]))
    for one in done { other.take(one.cards) }
    #expect(other.reading().cards == now.cards)
  }

  // MARK: What is not done

  @Test mutating func oneThatIsWrongKeepsAllFromBeingDone() throws {
    let before = cabinet
    let edits: [CardEdit] = [
      .add("会計", to: "家計", [Slot(sum): .text("千円"), Slot(who, "x"): .person("x")]),
      .set("無い", [:]), .add("良い", to: "家計", [Slot(sum): yen(1)]), .move("良い", to: "会計"),
      .set("会計", [Slot("知らない"): .text("x")]),
    ]
    #expect(throws: Cabinet.Refusal.self) { try cabinet.apply(edits) }
    #expect(cabinet == before)
    #expect(
      refused(edits) == [
        .noSuchPerson, .otherKind(needs: .money), .noSuchCard, .notAPocket, .noSuchLabel,
      ])
  }
  @Test mutating func onlyPocketsHoldAndNoneHoldsItself() throws {
    try cabinet.apply([.add("会計", to: "家計", [:])])
    #expect(refused([.add("x", to: "会計", [:])]) == [.notAPocket])
    #expect(refused([.move("旅行", to: "1日目")]) == [.insideItself])
    #expect(refused([.move("旅行", to: "旅行")]) == [.insideItself])
    #expect(refused([.add("会計", to: nil, [:])]) == [.alreadyThere])
    #expect(refused([.date("会計", .day("2027-01-03"), under: day)]) == [.notAPocket])
    #expect(refused([.merge(day, into: sum)]) == [.notAlike])
  }
  @Test func whoSeesACardIsNotSetAsAValue() {
    for slot in [Slot.person("b"), .onlyFor, .home, .same, .pocket, Slot("gone"), .shown(in: "旅行")]
    {
      #expect(refused([.set("家計", [slot: .flag(true)])]) == [.notSetHere], "\(slot)")
    }
  }

  // MARK: What waits for a yes

  @Test mutating func whatWaitsForThePersonAndWhatDoesNot() throws {
    try cabinet.apply([
      .add("会計", to: "家計", [:]), .add("予定", to: "旅行", [Slot(day): .day("2027-01-03")]),
    ])
    var book = cabinet.book
    book.set("家計", [.person("b"): .flag(true)])
    cabinet = Cabinet(book: book, catalog: cabinet.catalog)
    let isPlan = { (card: Card) in card.id == "予定" }
    let cases: [([CardEdit], Set<Ask>)] = [
      ([.set("旅行", [.name: .text("冬")])], []), ([.add("新", to: "旅行", [:])], []),
      ([.set("予定", [Slot(day): .day("2027-01-04")])], [.plan]),
      ([.remove("予定", withContents: false)], [.plan, .removes]),
      ([.set("会計", [Slot(sum): yen(1)])], [.seen]), ([.add("新", to: "家計", [:])], [.seen]),
      ([.move("予定", to: "家計")], [.plan, .seen, .showsMore]),
      ([.move("旅行", to: "家計")], [.seen, .showsMore]), ([.move("会計", to: nil)], [.seen]),
      ([.remove("会計", withContents: false)], [.seen, .removes]),
    ]
    for (edits, asks) in cases {
      #expect(try cabinet.plan(edits, isPlan: isPlan).asks == asks, "\(edits)")
    }
  }
  @Test mutating func aYesIsForWhatWasShownAlone() throws {
    try cabinet.apply([.add("会計", to: "家計", [:]), .add("別", to: "家計", [:])])
    let edits = [CardEdit.remove("家計", withContents: true)]
    let shown = try cabinet.plan(edits)
    #expect(throws: Cabinet.Refusal.self) { try cabinet.apply(edits) }
    try cabinet.apply([.add("後から", to: "家計", [:])])
    #expect(throws: Cabinet.Refusal.self) { try cabinet.apply(edits, shown: shown) }
    #expect(now.card("家計") != nil)
    // Made again, a plan that makes a card is the same.
    let dated = [CardEdit.remove("別", withContents: false), .date("旅行", .day("2027"), under: day)]
    try cabinet.apply(dated, shown: cabinet.plan(dated))
    try cabinet.apply(edits, shown: cabinet.plan(edits))
    #expect(now.card("家計") == nil && now.card("後から") == nil)
  }

  // MARK: What an agent hears

  private mutating func write(_ edits: [CardEdit], _ tries: inout CardTries) -> CardReport {
    do {
      let marks = try cabinet.apply(edits).marks
      return tries.report(.success(marks), in: cabinet)
    } catch { return tries.report(.failure(error), in: cabinet) }
  }
  @Test mutating func anAgentHearsWhatIsWrongAndWhatWouldDo() throws {
    var tries = CardTries()
    let values: [Slot: Value] = [
      .name: .text("レシート"), .template: .text("t"), Slot(sort): .text("食べ物"),
      Slot(who, "p"): .person("p"), Slot(who, "q"): .person("q"),
      CardTable.cell(rows, row: "r1", column: price): yen(10),
      CardTable.cell(rows, row: "r2", column: price): yen(-10),
      Slot(rows, "r1"): .number(0, unit: nil), Slot(rows, "r2"): .number(1, unit: nil),
    ]
    let report = write([.add("会計", to: "家計", values)], &tries)
    #expect(report.result == .check && report.again)
    let told = Dictionary(uniqueKeysWithValues: report.problems.map { ($0.why, $0) })
    #expect(Set(told.keys) == ["missing", "too-many", "not-a-choice", "out-of-range"])
    #expect(told["missing"]?.label == sum && told["missing"]?.ask == true)
    #expect(told["too-many"]?.most == 1 && told["too-many"]?.ask == true)
    #expect(told["not-a-choice"]?.choices == ["食費", "交通費"])
    #expect(told["not-a-choice"]?.ask == false && told["not-a-choice"]?.name == "レシート")
    let cell = try #require(told["out-of-range"])
    #expect(cell.row == "r2" && cell.number == 2 && cell.column == price)
    #expect(cell.from == "money|0|JPY" && cell.ask)
    let wrong = write([.set("会計", [Slot(sum): .text("千円")])], &tries)
    #expect(wrong.result == .refused && wrong.problems.map(\.kind) == ["money"])
    #expect(now.card("会計")?[sum] == nil)
  }
  @Test mutating func anAgentPutsThingsRightTwiceAndThenAsks() {
    var tries = CardTries()
    let edits = [CardEdit.set("家計", [Slot(sum): .text("千円")])]
    #expect(write(edits, &tries).again && tries.mayWrite)
    #expect(write(edits, &tries).again && tries.mayWrite)
    let last = write(edits, &tries)
    #expect(!last.again && last.problems.allSatisfy(\.ask) && !tries.mayWrite)
  }
  @Test mutating func whatIsRightCountsAsNoTry() {
    var tries = CardTries()
    for index in 0..<5 {
      let report = write([.add("\(index)", to: "家計", [Slot(sum): yen(1)])], &tries)
      #expect(report == CardReport(result: .saved, problems: [], again: false) && tries.mayWrite)
    }
    #expect(write([.remove("1", withContents: false)], &tries).result == .waits)
  }
}
