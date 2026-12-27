import Foundation
import Testing

@testable import Kept

/// Two people change the same thing, one of them on a screen that came up before the other's change arrived.
struct EditsTests {
  private let shop = UUID(), total = UUID(), day = UUID(), payer = UUID(), wedding = UUID()

  @Test func anEntryKeepsWhatTheOtherChangedMeanwhile() {
    let opened = Entry(
      notebook: UUID(),
      values: [
        shop: Value(text: "マルヤマ", source: .written),
        total: Value(text: "2480 JPY", source: .guessed),
        day: Value(text: "2026-12-20", source: .said),
      ])
    var edited = opened, now = opened
    edited.values[shop] = Value(text: "まるやま", source: .said)
    edited.values[day] = nil
    edited.values[payer] = Value(text: "ソラ", source: .said)
    edited.project = wedding
    now.values[total] = Value(text: "2580 JPY", source: .said)
    now.split = [.init(name: "ゆき", amount: 2580)]
    let new = now.taking(edited, since: opened)
    #expect(new.values[shop]?.text == "まるやま" && new.values[total]?.text == "2580 JPY")
    #expect(new.values[payer]?.text == "ソラ")
    #expect(new.values[day] == nil && new.project == wedding && new.split == now.split)
  }
  @Test func anEntryLeftAsItWasChangesNothing() {
    let opened = Entry(
      notebook: UUID(), values: [shop: Value(text: "マルヤマ", source: .written)], project: wedding)
    var now = opened
    now.values = [total: Value(text: "1 JPY", source: .said)]
    now.project = nil
    #expect(now.taking(opened, since: opened) == now)
  }
  @Test func aProjectKeepsWhatTheOtherChangedMeanwhile() {
    let opened = Project(name: "結婚式", day: Date(timeIntervalSince1970: 0))
    var renamed = opened, moved = opened, now = opened
    renamed.name = "わたしたちの式"
    moved.day = nil
    now.name = "ふたりの式"
    now.day = Date(timeIntervalSince1970: 86400)
    now.isPutAway = true
    var expected = now
    expected.name = "わたしたちの式"
    #expect(now.taking(renamed, since: opened) == expected)
    expected = now
    expected.day = nil
    #expect(now.taking(moved, since: opened) == expected)
    #expect(now.taking(opened, since: opened) == now)
  }
  @Test func aThingKeepsWhatTheOtherChangedMeanwhile() {
    var opened = Filed(project: wedding, kind: "式場")
    opened.set(Filed.cost, "380 万円", .written)
    opened.set(Filed.people, "60 名", .written)
    opened.set(Filed.when, "春", .written)
    var now = opened
    now.kind = "会場"
    now.set(Filed.cost, "500 万円", .theirs)
    var new = now
    new.take(
      kind: "式場", facts: [Filed.cost: "380 万円", Filed.people: "90 名"], since: opened)
    #expect(new.kind == "会場" && new.text(Filed.cost) == "500 万円")
    #expect(new.text(Filed.people) == "90 名" && new.text(Filed.when) == "春")
    #expect(new.facts.first { $0.name == Filed.people }?.source == .said)
    new.take(kind: "宿", facts: [Filed.cost: ""], since: opened)
    #expect(new.kind == "宿" && new.text(Filed.cost) == nil && new.text(Filed.people) == nil)
  }
  @Test func whatWasGuessedIsTakenOnceThePersonSaysTheSame() {
    let opened = Entry(notebook: UUID(), values: [day: Value(text: "a", source: .guessed)])
    var edited = opened
    edited.values[day] = Value(text: "a", source: .said)
    #expect(opened.taking(edited, since: opened).values[day]?.source == .said)
  }
  @Test func anEntryIsTakenOutOfItsProject() {
    let opened = Entry(notebook: UUID(), values: [:], project: wedding)
    var edited = opened
    edited.project = nil
    #expect(opened.taking(edited, since: opened).project == nil)
  }
  @Test func aProjectIsGivenItsFirstDay() {
    let opened = Project(name: "旅行")
    var edited = opened
    edited.day = Date(timeIntervalSince1970: 0)
    #expect(opened.taking(edited, since: opened).day == edited.day)
  }
  @Test func everyFactIsTaken() {
    let opened = Filed(project: wedding)
    for name in Filed.names where name != Filed.when {
      var new = opened
      new.take(kind: "", facts: [name: "x"], since: opened)
      #expect(new.text(name) == "x", "\(name)")
    }
  }
  @Test func aFactTypedAndErasedLeavesWhatTheOtherWrote() {
    let opened = Filed(project: wedding)
    var new = opened
    new.set(Filed.cost, "5", .theirs)
    new.take(kind: "", facts: [Filed.cost: ""], since: opened)
    #expect(new.text(Filed.cost) == "5")
  }
  @Test func anAmountIsTheSameHoweverItsZerosAreWritten() {
    let amount = Value(text: "12.50 USD", source: .written)
    #expect(amount.says("12.5 USD", .money) && amount.says("12.50 USD", .money))
    #expect(!amount.says("12.5 EUR", .money) && !amount.says("15 USD", .money))
    #expect(!amount.says("12.5 USD", .text))
    let number = Value(text: "3.50", source: .written)
    #expect(number.says("3.5", .number) && !number.says("3.6", .number))
    #expect(!number.says("3.5", .text) && number.says("3.50", .text))
    let word = Value(text: "x", source: .written)
    #expect(word.says("x", .money) && word.says("x", .number))
    #expect(!word.says("y", .money) && !word.says("y", .number))
  }
  @Test func theKindIsTakenWhereThereWasNone() {
    let opened = Filed(project: wedding)
    var new = opened
    new.take(kind: "", facts: [:], since: opened)
    #expect(new == opened)
    new.take(kind: "宿", facts: [:], since: opened)
    #expect(new.kind == "宿")
  }
}
