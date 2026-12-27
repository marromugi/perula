import Assistant
import Foundation
import Testing

@testable import Kept

private func date(_ hours: Double) -> Date {
  Date(timeIntervalSince1970: 1_800_000_000 + hours * 3600)
}

struct WaitingTests {
  @Test func aRequestWaitsUntilItIsAnswered() {
    var arrival = Arrival(title: "洗濯", at: date(0))
    #expect(!arrival.isWaiting(date(-1)) && arrival.isAhead(date(-1)))
    #expect(arrival.isWaiting(date(0)) && !arrival.isAhead(date(0)))
    #expect(arrival.isWaiting(date(1000)))
    arrival.answer = .yes
    #expect(!arrival.isWaiting(date(1)) && !arrival.isAhead(date(-1)))
  }
  @Test func aPlanStopsWaitingAnHourAfterItBegan() {
    let plan = Arrival(title: "歯医者", at: date(0), starts: date(1))
    #expect(plan.isWaiting(date(1.9)))
    #expect(!plan.isWaiting(date(2)))
  }
  @Test func aPlanBroughtLateWaitsAnHourFromThen() {
    let plan = Arrival(title: "歯医者", at: date(2), starts: date(0))
    #expect(plan.isWaiting(date(2.5)) && !plan.isWaiting(date(3)))
  }
  @Test func whatWasNotGivenATimeIsAhead() {
    let arrival = Arrival(title: "傘", cue: .leaving)
    #expect(arrival.isAhead(date(0)) && !arrival.isWaiting(date(0)))
  }
  @Test func whatWasAnsweredGoesAfterTwoWeeksUnlessItIsInAProject() {
    var arrival = Arrival(title: "傘", answer: .yes, answered: date(0))
    #expect(!arrival.isOver(date(14 * 24)) && arrival.isOver(date(14 * 24 + 1)))
    arrival.project = UUID()
    #expect(!arrival.isOver(date(14 * 24 + 1)))
    #expect(!Arrival(title: "傘").isOver(date(10_000)))
    #expect(Arrival(title: "傘", answer: .yes).isOver(date(0)))
  }
  @Test func puttingOffGoesToTheNextEveningAndTheNextMorning() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
      try #require(
        calendar.date(from: .init(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }
    #expect(try Later.minutes.date(after: at(26, 9), calendar: calendar) == at(26, 9, 10))
    #expect(try Later.hour.date(after: at(26, 9), calendar: calendar) == at(26, 10))
    #expect(try Later.evening.date(after: at(26, 9), calendar: calendar) == at(26, 20))
    #expect(try Later.evening.date(after: at(26, 21), calendar: calendar) == at(27, 20))
    #expect(try Later.tomorrow.date(after: at(26, 23, 30), calendar: calendar) == at(27, 8))
  }
}

struct EntriesTests {
  private let book = Notebook(
    name: "会計", isMoney: true,
    fields: [
      Field(name: "日時", type: .moment), Field(name: "店", type: .place),
      Field(name: "合計", type: .money),
    ])
  private func entry(
    _ total: String?, _ day: String? = "2026-12-20T12:00", source: Value.Source = .written,
    words: String? = "合計 2,480円", request: String? = nil
  ) -> Entry {
    var entry = Entry(notebook: book.id, wordsInPicture: words, request: request)
    if let day { entry.values[book.fields[0].id] = Value(text: day, source: .written) }
    if let total { entry.values[book.fields[2].id] = Value(text: total, source: source) }
    return entry
  }
  private var now: Date { KeptItem.day("2026-12-26T12:00")?.date ?? .now }
  private func doubt(_ entry: Entry, _ field: Int, among others: [Entry] = []) -> Doubt? {
    NotebooksFile(books: [book], entries: others).doubts(entry, in: book, now: now)[
      book.fields[field].id]
  }

  @Test func anAmountThatWasWrittenIsNotDoubted() {
    #expect(doubt(entry("2480 JPY"), 2) == nil)
  }
  @Test func anAmountThatIsNotInTheWordsIsDoubted() {
    #expect(doubt(entry("2840 JPY"), 2) == .notInWords)
    #expect(doubt(entry("2840 JPY", source: .said, request: "ランチ 2480 円"), 2) == .notInWords)
  }
  @Test func anAmountInAListIsNotDoubted() {
    let said = entry("200 JPY", source: .said, words: nil, request: "100、200 円")
    #expect(doubt(said, 2) == nil)
  }
  @Test(arguments: ["返金 -500 円", "返品 ▲500", "返金 500 円"])
  func aRefundIsLookedForWithoutItsSign(_ words: String) {
    #expect(doubt(entry("-500 JPY", words: words), 2) == nil)
    #expect(doubt(entry("-600 JPY", words: words), 2) == .notInWords)
  }
  @Test func anAmountThatWasSaidIsLookedForInWhatWasSaid() {
    let said = entry("2480 JPY", source: .said, words: nil, request: "ランチ 2480 円")
    #expect(doubt(said, 2) == nil)
  }
  @Test func anAmountTypedByHandIsNotDoubted() {
    #expect(doubt(entry("99 JPY", source: .said, words: nil), 2) == nil)
  }
  @Test func aMissingTotalIsDoubted() { #expect(doubt(entry(nil), 2) == .unread) }
  @Test func aDayToComeIsDoubted() {
    #expect(doubt(entry("2480 JPY", "2026-12-28"), 0) == .notYet)
    #expect(doubt(entry("2480 JPY", "2026-12-27"), 0) == nil)
  }
  @Test func theSameMomentAndAmountIsDoubtedOnce() {
    let first = entry("2480 JPY")
    #expect(doubt(entry("2480 JPY"), 0, among: [first]) == .twin)
    #expect(doubt(first, 0, among: [first]) == nil)
    #expect(doubt(entry("2480 JPY", "2026-12-20"), 0, among: [first]) == nil)
    #expect(doubt(entry("2480 USD"), 0, among: [first]) == nil)
  }
  @Test(arguments: ["2026-12-21", "2026-12-20T00:00"])
  func theSameAmountAtAnotherMomentIsNotDoubted(_ other: String) {
    let first = entry("2480 JPY", "2026-12-20")
    #expect(doubt(entry("2480 JPY", other), 0, among: [first]) == nil)
  }
  @Test func onlyWhereMoneyIsKeptIsADayToComeOrAMissingTotalDoubted() {
    var plans = book
    plans.isMoney = false
    #expect(NotebooksFile(books: [plans]).doubts(entry(nil, "2099-01-01"), in: plans).isEmpty)
  }
  @Test func theNewestOfItsOwnEntriesComesFirst() {
    let first = entry("1 JPY", "2026-12-20"), second = entry("1 JPY", "2026-12-21")
    let other = Entry(notebook: UUID())
    let file = NotebooksFile(books: [book], entries: [first, other, second])
    #expect(file.entries(book).map(\.id) == [second.id, first.id])
  }
  @Test func withoutAMomentItsDayIsWhenItWasWritten() {
    let one = Entry(at: date(0), notebook: book.id)
    #expect(one.day(book) == date(0))
  }
  @Test(arguments: [
    (FieldType.place, true), (.text, true), (.person, true), (.number, false), (.moment, false),
    (.money, false),
  ])
  func isCalledByAPlaceWordsOrAPerson(_ type: FieldType, isName: Bool) {
    let book = Notebook(name: "本", isMoney: false, fields: [Field(name: "題", type: type)])
    let one = Entry(
      notebook: book.id, values: [book.fields[0].id: Value(text: "春", source: .said)])
    #expect(one.name(book) == (isName ? "春" : nil))
  }
  @Test func isFoundByAllItsWords() {
    var one = entry(nil, nil, words: "写真", request: "頼み")
    one.values[book.fields[1].id] = Value(text: "店", source: .said)
    #expect(one.words(book) == "頼み 写真 店")
  }
  @Test func aSplitIsDroppedOnceTheTotalChanged() {
    var one = entry("2480 JPY")
    one.split = [.init(name: "自分", amount: 1480), .init(name: "ゆき", amount: 1000)]
    one.dropOldSplit(book)
    #expect(one.split?.count == 2)
    one.values[book.fields[2].id] = Value(text: "2500 JPY", source: .said)
    one.dropOldSplit(book)
    #expect(one.split == nil)
  }
  @Test func onlyYenWithLinesCanBeSplit() {
    var one = entry("2480 JPY")
    #expect(one.splittable(book) == nil)
    one.items = [.init(id: "i1", name: "ランチ", price: 2480)]
    #expect(one.splittable(book) == 2480)
    for total in ["24 USD", "0 JPY"] {
      one.values[book.fields[2].id] = Value(text: total, source: .written)
      #expect(one.splittable(book) == nil)
    }
  }
}

struct KindsTests {
  private let project = UUID()
  private func item(_ kind: String, _ facts: [String], in other: UUID? = nil, hasLink: Bool = true)
    -> KeptItem
  {
    KeptItem(
      link: hasLink ? URL(string: "https://example.com") : nil,
      filed: Filed(
        project: other ?? project, kind: kind,
        facts: facts.map { Fact(name: $0, text: "1", source: .written) }))
  }

  @Test func theFullestKindComesFirst() {
    let all = [item("衣装", []), item("式場", []), item("式場", []), item("宿", [])]
    #expect(
      all.kinds.map(\.name) == ["式場", "宿", "衣装"] || all.kinds.map(\.name) == ["式場", "衣装", "宿"])
    #expect(all.kinds.first?.items.count == 2)
    #expect([item("b", []), item("a", [])].kinds.map(\.name) == ["a", "b"])
  }
  @Test func whatOthersTellIsMissing() {
    let one = item("式場", [Filed.place])
    #expect([one].missing(one) == [Filed.cost])
    let bare = item("式場", [])
    #expect([bare].missing(bare) == [Filed.cost, Filed.place])
    #expect([one, item("式場", [Filed.people])].missing(one) == [Filed.people])
    #expect([one, item("衣装", [Filed.people])].missing(one) == [Filed.cost])
    #expect([one, item("式場", [Filed.people], in: UUID())].missing(one) == [Filed.cost])
  }
  @Test func aMemoOrSomethingWithoutALinkMissesNothing() {
    let memo = item(Filed.memo, []), own = item("式場", [], hasLink: false)
    #expect([memo].missing(memo).isEmpty && [own].missing(own).isEmpty)
  }
}
