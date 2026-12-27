import Foundation
import Testing

@testable import Assistant
@testable import Kept

private let shape = NotebookShape(
  name: "会計", isMoney: true,
  fields: [
    .init(name: "店", type: .place), .init(name: "日時", type: .moment),
    .init(name: "合計", type: .money),
  ])
private let reading = NotebookShape(
  name: "読書", isMoney: false, fields: [.init(name: "題", type: .text)])
private let money = Notebook(shape)
private let (shop, when, total) = (money.fields[0].id, money.fields[1].id, money.fields[2].id)
private let now = KeptItem.day("2026-12-26T12:00")?.date ?? .now

private func value(_ field: String, _ text: String) -> HandedReading.Value {
  .init(field: field, value: text, source: .written)
}
private func receipt(
  _ amount: String? = "2480 JPY", _ day: String = "2026-12-20T12:00",
  items: [HandedReading.Item] = []
) -> HandedReading {
  .write(shape, [value("日時", day)] + (amount.map { [value("合計", $0)] } ?? []), items)
}
private func book(_ title: String) -> HandedReading {
  .propose(reading, [value("題", title)], [])
}

/// The list and the notebooks, as the app holds them.
private struct Table {
  var pictures = HandedPictures()
  var books = NotebooksFile(books: [money])
  /// The notebooks others see.
  var seen: Set<Notebook.ID> = []

  mutating func hand(_ words: String? = "合計 2,480円", request: String? = nil) -> UUID {
    let id = UUID()
    pictures.hand(id, request: request, now: now)
    if let words { pictures.found(words, in: id) }
    return id
  }
  mutating func take(_ reading: HandedReading, for id: UUID) {
    guard let round = pictures.all.first(where: { $0.id == id })?.round else { return }
    pictures.take(reading, for: id, round: round, into: &books, seen: seen, now: now)
  }
  mutating func hand(_ reading: HandedReading, words: String? = "合計 2,480円") -> UUID {
    let id = hand(words)
    take(reading, for: id)
    return id
  }
  @discardableResult mutating func answer(_ answer: HandedPicture.Answer, _ id: UUID)
    -> HandedPicture.Rest?
  {
    pictures.answer(answer, about: id, in: &books, seen: seen, now: now)
  }
  func asked(_ id: UUID) -> HandedPicture.Question {
    if case .asking(let question) = state(id) { question } else { .what(nil) }
  }
  mutating func yes(_ id: UUID) { answer(.yes(asked(id)), id) }
  mutating func fix(_ values: [Field.ID: Value], _ id: UUID) { answer(.fix(values, asked(id)), id) }
  func state(_ id: UUID) -> HandedPicture.State? { pictures.all.first { $0.id == id }?.state }
  func entry(_ id: UUID) -> Entry? { books.entries.first { $0.id == id } }
}

struct HandedQuestionTests {
  private var table = Table()

  @Test mutating func whatIsNotInDoubtIsKeptAtOnce() throws {
    let id = table.hand(request: "つけて")
    table.take(
      receipt(items: [
        .init(name: "ランチ", amount: "2000 JPY"), .init(name: "旅", amount: "4 USD"),
        .init(name: "茶", amount: "480 JPY"),
      ]), for: id)
    #expect(table.state(id) == .done(.entry))
    let entry = try #require(table.entry(id))
    #expect(entry.notebook == money.id && entry.at == now && entry.picture == "\(id).jpg")
    #expect(entry.wordsInPicture == "合計 2,480円" && entry.request == "つけて")
    #expect(entry.values[total] == Value(text: "2480 JPY", source: .written))
    #expect(
      entry.items == [
        .init(id: "i1", name: "ランチ", price: 2000), .init(id: "i2", name: "茶", price: 480),
      ])
  }

  @Test mutating func asksBeforeAnythingGoesWhereOthersSeeIt() {
    table.seen = [money.id]
    let id = table.hand(receipt()), other = table.hand(receipt("900 JPY"), words: "合計 900円")
    #expect(table.state(id) == .asking(.isSeen) && table.books.entries.isEmpty)
    table.yes(id)
    #expect(table.entry(id)?.values[total]?.text == "2480 JPY")
    table.answer(.no, other)
    #expect(table.state(other) == .done(.dropped) && table.entry(other) == nil)
  }
  @Test mutating func asksThatAfterWhatIsInDoubt() {
    table.seen = [money.id]
    let id = table.hand(receipt("2840 JPY"))
    #expect(table.state(id) == .asking(.isAmount(total)))
    table.yes(id)
    #expect(table.state(id) == .asking(.isSeen) && table.books.entries.isEmpty)
    table.yes(id)
    #expect(table.state(id) == .done(.entry))
  }
  @Test mutating func asksThatOnceTheNotebookIsShown() {
    let id = table.hand(receipt("2840 JPY"))
    table.seen = [money.id]
    table.yes(id)
    #expect(table.state(id) == .asking(.isSeen))
  }
  @Test mutating func keepsWhatWasPutRightBeforeOthersSeeIt() {
    table.seen = [money.id]
    let id = table.hand(receipt())
    table.fix([:], id)
    #expect(table.state(id) == .asking(.isSeen))
    table.fix([total: Value(text: "900 JPY", source: .said)], id)
    #expect(table.entry(id)?.values == [total: Value(text: "900 JPY", source: .said)])
  }
  @Test mutating func asksThatWhereverTheAnswerPutsIt() throws {
    table.seen = [money.id]
    let chosen = table.hand(.ask("何の写真？"))
    table.answer(.put(in: money.id), chosen)
    table.take(receipt(), for: chosen)
    let corrected = table.hand(receipt("2840 JPY"))
    table.fix([total: Value(text: "900 JPY", source: .said)], corrected)
    #expect(table.state(chosen) == .asking(.isSeen))
    #expect(table.state(corrected) == .asking(.isSeen) && table.books.entries.isEmpty)
  }

  @Test(arguments: [true, false])
  mutating func asksThatInANotebookSharedSinceItWasProposed(isYes: Bool) throws {
    let id = table.hand(book("春"))
    let made = Notebook(reading)
    table.books.books.append(made)
    table.seen = [made.id]
    let proposed = try #require(table.pictures.all[0].proposed)
    table.answer(isYes ? .yes(table.asked(id)) : .make(proposed), id)
    #expect(table.state(id) == .asking(.isSeen) && table.books.entries.isEmpty)
  }

  @Test mutating func takesNoAmountThatIsNoneBeforeOthersSeeIt() {
    table.seen = [money.id]
    let id = table.hand(receipt())
    table.fix([total: Value(text: "abc", source: .said)], id)
    #expect(table.state(id) == .asking(.isSeen) && table.books.entries.isEmpty)
  }

  @Test mutating func dropsTheLinesInAnotherCurrencyBeforeOthersSeeIt() throws {
    table.seen = [money.id]
    let id = table.hand(receipt(items: [.init(name: "茶", amount: "2480 JPY")]))
    table.fix([total: Value(text: "9 USD", source: .said)], id)
    #expect(try #require(table.entry(id)).items == nil)
  }

  @Test func aQuestionStoredBeforeAnUpdateIsStillRead() throws {
    let stored = Data(#"{"asking":{"_0":{"isSeen":{}}}}"#.utf8)
    #expect(
      try JSONDecoder().decode(HandedPicture.State.self, from: stored) == .asking(.isSeen))
  }

  @Test mutating func asksNothingOfANotebookNobodyElseSees() {
    table.seen = [UUID()]
    let id = table.hand(receipt())
    #expect(table.state(id) == .done(.entry))
  }

  @Test mutating func asksWhetherAnAmountThatIsNotInTheWordsIsRight() {
    let id = table.hand(receipt("2840 JPY"))
    #expect(table.state(id) == .asking(.isAmount(total)) && table.books.entries.isEmpty)
    table.yes(id)
    #expect(table.entry(id)?.values[total]?.text == "2840 JPY")
  }
  @Test mutating func asksForAnAmountThatCouldNotBeRead() {
    let id = table.hand(receipt(nil))
    #expect(table.state(id) == .asking(.amount(total)))
    table.yes(id)
    table.fix([shop: Value(text: "駅前", source: .said)], id)
    #expect(table.state(id) == .asking(.amount(total)) && table.books.entries.isEmpty)
    table.fix([total: Value(text: "900 JPY", source: .said)], id)
    #expect(table.entry(id)?.values[total]?.text == "900 JPY")
    #expect(table.entry(id)?.values[shop]?.text == "駅前")
  }
  @Test mutating func keepsTheLinesOfAReceiptWhoseTotalIsTyped() {
    let line = HandedReading.Item(name: "茶", amount: "480 JPY")
    let id = table.hand(receipt(nil, items: [line, .init(name: "水", amount: "0 JPY")]))
    let mixed = table.hand(receipt(nil, items: [line, .init(name: "旅", amount: "4 USD")]))
    table.fix([total: Value(text: "480 JPY", source: .said)], id)
    table.fix([total: Value(text: "900 JPY", source: .said)], mixed)
    #expect(table.entry(id)?.items?.map(\.name) == ["茶", "水"])
    #expect(table.entry(mixed) != nil && table.entry(mixed)?.items == nil)
  }
  @Test(arguments: ["", "abc", "2,480円"]) mutating func takesNoAmountOrDayThatIsNone(_ text: String)
  {
    let id = table.hand(receipt(nil)), unread = table.hand(.write(shape, [], []))
    for field in [total, when] {
      let values = [field: Value(text: text, source: .said)]
      table.fix(values, id)
      table.answer(.write(values, in: money.id), unread)
    }
    #expect(table.state(id) == .asking(.amount(total)) && table.state(unread) == .unread)
    #expect(table.pictures.all[0].entry?.values[when]?.text == "2026-12-20T12:00")
  }
  /// The first is tapped twice, or on a notification that is still there.
  @Test mutating func anAnswerToAnEarlierQuestionChangesNothing() {
    let first = table.hand(receipt("2840 JPY"), words: "2,840円")
    let id = table.hand(receipt("2840 JPY"))
    table.answer(.yes(.isAmount(total)), id)
    table.answer(.yes(.isAmount(total)), id)
    table.answer(.fix([total: Value(text: "1 JPY", source: .said)], .isAmount(total)), id)
    #expect(table.state(id) == .asking(.isSame(first)) && table.books.entries.count == 1)
  }
  @Test mutating func doesNotAskAgainAboutWhatWasTyped() {
    let id = table.hand(request: "これもつけて")
    table.take(receipt(nil), for: id)
    table.fix(
      [
        total: Value(text: "900 JPY", source: .said),
        when: Value(text: "2026-12-30", source: .said),
      ], id)
    #expect(table.state(id) == .done(.entry))
  }
  @Test mutating func asksWhetherADayToComeIsRight() {
    let id = table.hand(receipt("2480 JPY", "2026-12-30"))
    #expect(table.state(id) == .asking(.isDay(when)))
    table.fix([when: Value(text: "2026-12-20", source: .said)], id)
    #expect(table.entry(id)?.values[when]?.text == "2026-12-20")
  }
  @Test mutating func asksWhetherItIsTheSameReceipt() {
    let first = table.hand(receipt()), second = table.hand(receipt())
    #expect(table.state(second) == .asking(.isSame(first)))
    table.answer(.no, second)
    #expect(table.state(second) == .done(.dropped) && table.books.entries.map(\.id) == [first])
    let third = table.hand(receipt())
    table.yes(third)
    #expect(table.books.entries.map(\.id) == [first, third])
  }
  @Test mutating func asksOneThingAfterAnother() {
    let first = table.hand(receipt("2480 JPY", "2026-12-30"))
    table.yes(first)
    let id = table.hand(receipt("2840 JPY", "2026-12-30"))
    #expect(table.state(id) == .asking(.isDay(when)))
    table.yes(id)
    #expect(table.state(id) == .asking(.isAmount(total)))
    table.fix([total: Value(text: "2480 JPY", source: .said)], id)
    #expect(table.state(id) == .asking(.isSame(first)) && table.books.entries.count == 1)
    table.yes(id)
    #expect(table.entry(id) != nil)
  }

  @Test mutating func makesANotebookOnlyWhenTold() throws {
    let id = table.hand(book("春"))
    #expect(table.state(id) == .asking(.makeNotebook) && table.books.books == [money])
    #expect(table.pictures.all[0].proposed?.shape == reading)
    table.yes(id)
    let made = try #require(table.books.books.last)
    #expect(made.name == "読書" && table.entry(id)?.notebook == made.id)
    #expect(table.entry(id)?.values[made.fields[0].id]?.text == "春")
  }
  @Test mutating func makesItWithTheFieldsThePersonChose() throws {
    let id = table.hand(book("春"))
    var wanted = try #require(table.pictures.all[0].proposed)
    wanted.name = "本"
    wanted.fields.append(Field(name: "著者", type: .person))
    table.answer(.make(wanted), id)
    #expect(table.books.books == [money, wanted])
    #expect(table.entry(id)?.values[wanted.fields[0].id]?.text == "春")
  }
  @Test mutating func makesOneNotebookForTwoThatAreEachAnswered() throws {
    let first = table.hand(book("春")), second = table.hand(book("夏"))
    table.yes(first)
    #expect(table.state(second) == .asking(.makeNotebook) && table.entry(second) == nil)
    table.yes(second)
    #expect(table.books.books.map(\.name) == ["会計", "読書"])
    let title = table.books.books[1].fields[0].id
    #expect(table.entry(second)?.values[title]?.text == "夏")
    #expect(table.entry(second)?.notebook == table.books.books[1].id)
  }
  @Test mutating func readsItAgainWhenTheNotebookMadeMeanwhileHasOtherFields() {
    let id = table.hand(book("春"))
    let made = Notebook(name: "読書", isMoney: false, fields: [Field(name: "題名", type: .text)])
    table.books.books.append(made)
    table.yes(id)
    #expect(table.state(id) == .waiting && table.pictures.all[0].notebook == made.id)
    #expect(table.pictures.all[0].proposed == nil)
    table.take(.write(made.shape, [value("題名", "春")], []), for: id)
    #expect(table.entry(id)?.values[made.fields[0].id]?.text == "春")
  }
  @Test mutating func aNotebookMadeForNothingLeavesThePictureUnread() {
    let id = table.hand(.propose(reading, [], []))
    #expect(table.state(id) == .asking(.makeNotebook))
    table.yes(id)
    #expect(table.books.books.count == 2 && table.state(id) == .unread)
  }
  @Test mutating func tellsWhichNotebookIsWanted() throws {
    let first = table.hand(book("春")), second = table.hand(book("夏"))
    #expect(table.answer(.yes(.makeNotebook), first) == .wanted("読書"))
    let proposed = try #require(table.pictures.all[1].proposed)
    #expect(table.answer(.make(proposed), second) == .wanted("読書"))
  }
  @Test mutating func usesTheNotebookMadeMeanwhile() {
    let id = table.hand(book("春"))
    var made = Notebook(reading)
    made.fields.insert(Field(name: "題", type: .number), at: 0)
    table.books.books.append(made)
    table.yes(id)
    #expect(table.books.books == [money, made])
    #expect(table.entry(id)?.values == [made.fields[1].id: Value(text: "春", source: .written)])
  }
  @Test mutating func asksInTheNewNotebookWhatIsInDoubt() {
    table.books.books = []
    let id = table.hand(.propose(shape, [value("合計", "2840 JPY")], []))
    table.yes(id)
    #expect(table.books.books.map(\.name) == ["会計"] && table.books.entries.isEmpty)
    guard case .asking(.isAmount) = table.state(id) else { Issue.record("not asked"); return }
  }
  @Test mutating func tellsWhichNotebookWasDeclined() {
    let id = table.hand(book("春"))
    #expect(table.answer(.no, id) == .declined("読書"))
    #expect(table.state(id) == .done(.dropped) && table.books.books == [money])
    let doubted = table.hand(receipt("2840 JPY"))
    #expect(table.answer(.no, doubted) == nil && table.state(doubted) == .done(.dropped))
  }
  @Test mutating func aNotebookThatIsThereIsNotDeclined() {
    let first = table.hand(book("春")), second = table.hand(book("夏"))
    table.yes(first)
    #expect(table.answer(.no, second) == nil && table.state(second) == .done(.dropped))
  }
  @Test mutating func writesInTheirNotebookWhatWasProposedUnderItsName() {
    let id = table.hand(.propose(shape, [value("合計", "2480 JPY")], []))
    #expect(table.entry(id)?.notebook == money.id)
  }
  @Test mutating func proposesANotebookThatWasDeletedMeanwhile() {
    table.books.books = []
    let id = table.hand(receipt())
    #expect(table.state(id) == .asking(.makeNotebook))
  }

  @Test mutating func asksWhatToDoWithWhatClaudeSaid() {
    let said = table.hand(.answer("傘です")), asked = table.hand(.ask("何の写真？"))
    let bare = table.hand(.ask(nil)), open = table.hand(.open(shape))
    #expect(table.state(said) == .asking(.what("傘です")))
    #expect(table.state(asked) == .asking(.what("何の写真？")))
    #expect(table.state(bare) == .asking(.what(nil)) && table.state(open) == .asking(.what(nil)))
  }
  @Test mutating func keepsTheWordsOfAPicture() throws {
    let id = table.hand(.ask(nil), words: "傘")
    let later = now.addingTimeInterval(60)
    guard
      case .words(let item) = table.pictures.answer(
        .keepWords, about: id, in: &table.books, seen: [], now: later)
    else {
      Issue.record("no words"); return
    }
    #expect(item.id == id && item.text == "傘" && item.state == .settled && item.at == now)
    #expect(table.state(id) == .done(.words) && table.books.entries.isEmpty)
  }
  @Test(arguments: ["", nil]) mutating func keepsNoWordsWhereThereAreNone(_ words: String?) {
    let id = table.hand(.ask(nil), words: words)
    #expect(table.answer(.keepWords, id) == nil && table.state(id) == .asking(.what(nil)))
  }
  @Test mutating func readsItAgainForTheNotebookThatWasChosen() {
    let id = table.hand(.ask(nil))
    table.answer(.put(in: UUID()), id)
    #expect(table.state(id) == .asking(.what(nil)))
    table.answer(.put(in: money.id), id)
    #expect(table.state(id) == .waiting && table.pictures.all[0].notebook == money.id)
    table.take(receipt(), for: id)
    #expect(table.entry(id)?.values[total]?.text == "2480 JPY")
  }
  @Test(arguments: [true, false])
  mutating func tellsWhenNothingWasReadForTheChosenNotebook(isAsk: Bool) {
    let id = table.hand(.ask(nil))
    table.answer(.put(in: money.id), id)
    table.take(isAsk ? .ask("何の写真？") : .write(shape, [], []), for: id)
    #expect(table.state(id) == .unread && table.books.entries.isEmpty)
  }
  @Test mutating func aReadingOrAStopFromBeforeTheReplyChangesNothing() {
    let id = table.hand(.ask(nil))
    table.answer(.put(in: money.id), id)
    let before = table.pictures
    table.pictures.take(.ask(nil), for: id, round: 0, into: &table.books, seen: [], now: now)
    table.pictures.stopped(id, round: 0, by: .broken, now: now)
    #expect(table.pictures == before)
  }
  @Test mutating func aReplyIsAmongTheWordsThatAreSent() {
    let id = table.hand(request: String(repeating: "あ", count: 1000))
    table.take(.ask(nil), for: id)
    table.answer(.reply("色"), id)
    let request = table.pictures.all[0].request
    #expect(request?.count == 1000 && request?.hasSuffix("あ\n色") == true)
  }
  @Test mutating func readsItAgainWithTheReply() {
    let id = table.hand("傘", request: "これ")
    table.take(.ask(nil), for: id)
    table.answer(.reply("色を残して"), id)
    #expect(table.state(id) == .waiting && table.pictures.all[0].request == "これ\n色を残して")
    #expect(table.pictures.all[0].words == "傘")
  }

  @Test mutating func whatCouldNotBeReadIsWrittenByHand() {
    let id = table.hand(.write(shape, [], []))
    #expect(table.state(id) == .unread)
    table.yes(id)
    table.answer(.write([:], in: UUID()), id)
    #expect(table.state(id) == .unread)
    let values = [total: Value(text: "900 JPY", source: .said)]
    table.answer(.write(values, in: money.id), id)
    #expect(table.entry(id)?.values == values && table.entry(id)?.picture == "\(id).jpg")
  }
  @Test mutating func whatWasTakenBackIsNotKeptWhenItsReadingComes() {
    let id = table.hand()
    table.answer(.no, id)
    table.take(receipt(), for: id)
    #expect(table.state(id) == .done(.dropped) && table.books.entries.isEmpty)
  }
  @Test mutating func aReadingThatComesTwiceIsKeptOnce() {
    let id = table.hand(receipt())
    table.take(receipt(), for: id)
    table.answer(.no, id)
    #expect(table.books.entries.count == 1 && table.state(id) == .done(.entry))
  }
  @Test mutating func aReadingDoesNotReplaceAQuestion() {
    let id = table.hand(receipt("2840 JPY"))
    table.take(receipt(), for: id)
    #expect(table.state(id) == .asking(.isAmount(total)))
  }
  @Test mutating func anAnswerToAnotherQuestionChangesNothing() {
    let doubted = table.hand(receipt("2840 JPY")), unclear = table.hand(.ask(nil))
    let made = table.hand(book("春"))
    let before = table.pictures
    let values = [total: Value(text: "1 JPY", source: .said)]
    for answer in [HandedPicture.Answer.keepWords, .put(in: money.id), .reply("x"), .make(money)] {
      #expect(table.answer(answer, doubted) == nil)
    }
    for answer in [HandedPicture.Answer.yes(.what(nil)), .fix(values, .what(nil)), .make(money)] {
      #expect(table.answer(answer, unclear) == nil)
    }
    #expect(
      table.answer(.fix(values, .makeNotebook), made) == nil
        && table.answer(.reply("x"), made) == nil)
    #expect(table.pictures == before && table.books.entries.isEmpty)
  }
  @Test mutating func asksWhatToDoWhenTheNotebookIsGone() {
    let id = table.hand(receipt("2840 JPY"))
    table.books.books = []
    table.yes(id)
    #expect(table.state(id) == .asking(.what(nil)) && table.books.entries.isEmpty)
  }
  @Test mutating func dropsTheLinesThatAreNotInTheCurrencyOfTheTotal() {
    let lines = [HandedReading.Item(name: "tea", amount: "4 USD")]
    let typed = table.hand(receipt(nil, items: lines))
    table.fix([total: Value(text: "900 JPY", source: .said)], typed)
    #expect(table.entry(typed) != nil && table.entry(typed)?.items == nil)
    let corrected = table.hand(receipt("40 USD", "2026-12-19", items: lines))
    table.fix([total: Value(text: "4 USD", source: .said)], corrected)
    #expect(table.entry(corrected)?.items?.map(\.price) == [4])
  }
  /// As when the app stopped before the list was written, and iOS brings the reading before `resume` was called.
  @Test mutating func isKeptOnceAlsoWhenTheListDoesNotKnow() {
    let id = table.hand()
    let before = table.pictures
    table.take(receipt(), for: id)
    table.pictures = before
    table.take(receipt(), for: id)
    #expect(table.books.entries.map(\.id) == [id] && table.state(id) == .done(.entry))
  }
  @Test mutating func theLastAnswerCountsAlsoWhenTheListDoesNotKnow() {
    let other = table.hand(receipt("2480 JPY", "2026-12-19"))
    let id = table.hand(receipt("2840 JPY"))
    let before = table.pictures
    table.yes(id)
    table.pictures = before
    table.fix([total: Value(text: "2480 JPY", source: .said)], id)
    #expect(table.books.entries.map(\.id) == [other, id])
    #expect(table.entry(id)?.values[total]?.text == "2480 JPY")
    table.pictures = before
    table.answer(.no, id)
    #expect(table.books.entries.map(\.id) == [other])
  }
  @Test mutating func keepsTheLinesReadForTheChosenNotebook() {
    let id = table.hand(.ask(nil))
    table.answer(.put(in: money.id), id)
    table.take(receipt(items: [.init(name: "茶", amount: "480 JPY")]), for: id)
    #expect(table.entry(id)?.items?.map(\.name) == ["茶"])
    let bare = table.hand(receipt("2480 JPY", "2026-12-19"))
    #expect(table.entry(bare) != nil && table.entry(bare)?.items == nil)
  }
  @Test mutating func aYesToSomethingElseMakesNoNotebook() {
    let id = table.hand(book("春"))
    table.answer(.yes(.isAmount(total)), id)
    #expect(table.state(id) == .asking(.makeNotebook) && table.books.books == [money])
  }
  @Test mutating func aFieldThePersonRenamedKeepsItsValue() throws {
    let id = table.hand(book("春"))
    var wanted = try #require(table.pictures.all[0].proposed)
    (wanted.name, wanted.fields[0].name) = ("本", "題名")
    #expect(table.answer(.make(wanted), id) == .wanted("本"))
    #expect(table.entry(id)?.values[wanted.fields[0].id]?.text == "春")
  }
  @Test mutating func proposesNothingForAnEmptyReadingWhoseNotebookIsGone() {
    table.books.books = []
    let id = table.hand(.write(shape, [], []))
    #expect(table.state(id) == .unread)
  }
  @Test mutating func asksWhatToDoWhenTheNotebookOfACorrectionIsGone() {
    let id = table.hand(receipt("2840 JPY"))
    table.books.books = []
    table.fix([total: Value(text: "2480 JPY", source: .said)], id)
    #expect(table.state(id) == .asking(.what(nil)))
  }
  @Test mutating func aReplyIsCountedAsTheServerCounts() {
    let id = table.hand(request: String(repeating: "あ", count: 1000)), bare = table.hand()
    table.take(.ask(nil), for: id)
    table.answer(.reply("🍵🍵"), id)
    #expect(table.pictures.all[0].request?.utf16.count == 1000)
    table.take(.ask(nil), for: bare)
    table.answer(.reply("色"), bare)
    #expect(table.pictures.all[1].request == "色")
  }
  @Test mutating func aReadingFromTwoRoundsBeforeChangesNothing() {
    let id = table.hand(.ask(nil))
    table.answer(.reply("a"), id)
    table.take(.ask(nil), for: id)
    table.answer(.reply("b"), id)
    table.pictures.take(.ask(nil), for: id, round: 1, into: &table.books, seen: [], now: now)
    #expect(table.state(id) == .waiting && table.pictures.all[0].round == 2)
  }
  @Test mutating func aPictureWithNothingReadIsNotReadAgainForTheNotebookMadeMeanwhile() {
    let id = table.hand(.propose(reading, [], []))
    table.books.books.append(Notebook(reading))
    table.yes(id)
    #expect(table.state(id) == .unread)
  }
  @Test mutating func takesNoAmountThatIsNoneAlsoWhereItIsPutAway() {
    var hidden = money
    hidden.fields[2].isHidden = true
    table.books.books = [hidden]
    let id = table.hand(.write(shape, [], []))
    table.answer(.write([total: Value(text: "abc", source: .said)], in: money.id), id)
    #expect(table.state(id) == .unread)
  }
  @Test mutating func asksWhetherItIsTheSameOnlyWhenNothingElseIsInDoubt() {
    _ = table.hand(receipt("2840 JPY"), words: "2,840円")
    let id = table.hand(receipt("2840 JPY"))
    #expect(table.state(id) == .asking(.isAmount(total)))
  }
  @Test mutating func canBeDroppedOrWrittenByHandAtAnyTime() {
    let unread = table.hand(.write(shape, [], [])), waiting = table.hand()
    let asked = table.hand(
      receipt("2840 JPY", items: [.init(name: "茶", amount: "480 JPY")]))
    table.answer(.no, unread)
    #expect(table.state(unread) == .done(.dropped))
    let values = [total: Value(text: "900 JPY", source: .said)]
    for id in [waiting, asked] {
      table.answer(.write(values, in: money.id), id)
      #expect(table.entry(id)?.values == values && table.entry(id)?.items == nil)
    }
    #expect(table.pictures.notice(isOpen: false) == nil)
  }
  @Test mutating func aDayCorrectedWhenItLooksTheSameIsKept() {
    _ = table.hand(receipt())
    let id = table.hand(receipt())
    table.fix([when: Value(text: "2026-12-19", source: .said)], id)
    #expect(table.entry(id)?.values[when]?.text == "2026-12-19")
  }
  /// Another field is put right, and what was asked is taken to be right as it is.
  @Test mutating func aCorrectionAnswersWhatWasAsked() {
    let id = table.hand(receipt("2840 JPY"))
    table.fix([shop: Value(text: "駅前", source: .said)], id)
    #expect(table.entry(id)?.values[total]?.text == "2840 JPY")
  }
  @Test mutating func whatWasReadBeforeAReplyIsGone() {
    let id = table.hand(receipt("2840 JPY", "2026-12-30"))
    table.yes(id)
    table.books.books = []
    table.yes(id)
    #expect(table.state(id) == .asking(.what(nil)))
    table.books.books = [money]
    table.answer(.reply("つけて"), id)
    #expect(table.pictures.all[0].entry == nil && table.pictures.all[0].proposed == nil)
    table.take(receipt("2840 JPY", "2026-12-30"), for: id)
    #expect(table.state(id) == .asking(.isDay(when)))
  }
  @Test mutating func putsNothingInAFieldThatWasPutAway() {
    var hidden = money
    hidden.fields[0].isHidden = true
    table.books.books = [hidden]
    let id = table.hand(
      .write(shape, [value("店", "駅前"), value("日時", "2026-12-20"), value("合計", "2480 JPY")], []))
    #expect(table.entry(id) != nil && table.entry(id)?.values[shop] == nil)
    table.books.books = []
    let proposed = table.hand(
      .propose(shape, [value("店", "駅前"), value("合計", "2480 JPY")], []))
    table.books.books = [hidden]
    table.yes(proposed)
    #expect(table.entry(proposed) != nil && table.entry(proposed)?.values[shop] == nil)
  }
  @Test mutating func putsAValueOnlyUnderItsOwnName() {
    let two = NotebookShape(
      name: "読書", isMoney: false,
      fields: [.init(name: "題", type: .text), .init(name: "感想", type: .text)])
    let id = table.hand(.propose(two, [value("題", "春"), value("感想", "よい")], []))
    var made = Notebook(two)
    made.fields.swapAt(0, 1)
    table.books.books.append(made)
    table.yes(id)
    #expect(
      table.entry(id)?.values.mapValues(\.text) == [
        made.fields[1].id: "春", made.fields[0].id: "よい",
      ])
  }
  @Test mutating func holdsNoProposalOnceItsNotebookIsMade() {
    table.books.books = []
    let id = table.hand(.propose(shape, [value("合計", "2840 JPY")], []))
    table.yes(id)
    #expect(table.pictures.all[0].entry != nil && table.pictures.all[0].proposed == nil)
  }
  @Test mutating func findsWordsOnlyForWhatIsStillToBeRead() {
    let id = table.hand(receipt("2840 JPY"))
    let before = table.pictures
    table.pictures.found("別", in: id)
    #expect(table.pictures == before)
  }
  @Test mutating func asksTheFirstHandedOverFirst() {
    let first = table.hand(receipt("2840 JPY"))
    _ = table.hand()
    _ = table.hand(receipt())
    let unread = table.hand(.write(shape, [], []))
    #expect(table.pictures.asking.map(\.id) == [first, unread])
  }
}

struct HandedOrderTests {
  private var pictures = HandedPictures()
  private let first = UUID(), second = UUID()
  private let calendar: Calendar

  init() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    self.calendar = calendar
    pictures.hand(first, now: now)
    pictures.hand(second, request: "つけて", now: now)
  }
  private func next(
    _ said: Bool? = true, isSignedIn: Bool = true, isOnline: Bool = true,
    sending: Set<UUID> = [], after seconds: TimeInterval = 0
  ) -> HandedPictures.Next {
    pictures.next(
      with: .init(mayRead: { _ in said }, isSignedIn: isSignedIn, isOnline: isOnline),
      sending: sending, now: now.addingTimeInterval(seconds), calendar: calendar)
  }

  @Test mutating func readsTheFirstThatIsNotOnItsWay() {
    #expect(next() == .read(first) && next(sending: [first]) == .read(second))
    #expect(next(sending: [first, second]) == .nothing)
    #expect(
      HandedPictures().next(with: .init(mayRead: { _ in nil }, isSignedIn: false, isOnline: false))
        == .nothing)
  }
  @Test func tellsWhatHoldsThemBack() {
    #expect(next(nil, isSignedIn: false, isOnline: false) == .held(.notAsked))
    #expect(next(false) == .held(.refused))
    #expect(next(isSignedIn: false, isOnline: false) == .held(.signedOut))
    #expect(next(isOnline: false) == .held(.offline))
  }
  @Test func sendsOnlyWhatThePersonLetGo() {
    func next(_ ofFirst: Bool?, _ ofSecond: Bool?) -> HandedPictures.Next {
      pictures.next(
        with: .init(
          mayRead: { $0.request == nil ? ofFirst : ofSecond }, isSignedIn: true, isOnline: true),
        now: now, calendar: calendar)
    }
    #expect(next(false, true) == .read(second) && next(nil, true) == .read(second))
    #expect(next(false, nil) == .held(.notAsked) && next(false, false) == .held(.refused))
  }
  @Test mutating func whatThePersonSaidIsAskedOfTheRightPicture() {
    var books = NotebooksFile()
    let third = UUID()
    pictures.hand(third, now: now)
    pictures.take(.ask(nil), for: first, round: 0, into: &books, seen: [])
    let next = pictures.next(
      with: .init(mayRead: { [second] in $0.id != second }, isSignedIn: true, isOnline: true),
      now: now)
    #expect(next == .read(third))
  }
  @Test mutating func theTimesAreThoseOfWhatMayBeRead() {
    pictures.stopped(second, round: 0, by: .failed, now: now)
    let next = pictures.next(
      with: .init(mayRead: { [second] in $0.id == second }, isSignedIn: true, isOnline: true),
      now: now)
    #expect(next == .later(now.addingTimeInterval(60)))
  }
  @Test mutating func onlyAFailureCountsAgainstThePicture() {
    for _ in 1...6 {
      pictures.stopped(first, round: 0, by: .signedOut, now: now)
    }
    #expect(next() == .read(first))
    for _ in 1...6 {
      pictures.stopped(first, round: 0, by: .usedUp(sent: now), now: now)
      pictures.stopped(first, round: 0, by: .offline, now: now)
    }
    pictures.stopped(first, round: 0, by: .failed, now: now)
    #expect(pictures.all[0].state == .waiting && next(after: 86400) == .read(first))
  }
  @Test mutating func waitsForTheNextDayOnceTheReadingsAreUsedUp() throws {
    pictures.stopped(first, round: 0, by: .usedUp(sent: now), now: now)
    let midnight = try #require(
      calendar.nextDate(after: now, matching: .init(hour: 0), matchingPolicy: .nextTime))
    let left = midnight.timeIntervalSince(now)
    #expect(next(isOnline: false) == .held(.usedUp(until: midnight)))
    #expect(next(after: left - 1) == .held(.usedUp(until: midnight)))
    #expect(next(after: left) == .read(first))
    #expect(next(isSignedIn: false) == .held(.signedOut))
  }
  @Test mutating func theDayThatIsUsedUpIsTheOneItWasSentOn() {
    pictures.stopped(
      first, round: 0, by: .usedUp(sent: now), now: now.addingTimeInterval(86400))
    #expect(next(after: 86400) == .read(first) && next() != .read(first))
    pictures.stopped(first, round: 0, by: .usedUp(sent: now.addingTimeInterval(-86400)), now: now)
    #expect(next() != .read(first))
  }
  @Test mutating func aClockSetBackDoesNotHideThatTheDayIsUsedUp() {
    let ahead = now.addingTimeInterval(30 * 86400)
    pictures.stopped(first, round: 0, by: .usedUp(sent: ahead), now: ahead)
    #expect(next() == .read(first))
    pictures.stopped(first, round: 0, by: .usedUp(sent: now), now: now)
    #expect(next() != .read(first))
  }
  @Test mutating func eachDayCanBeUsedUp() {
    pictures.stopped(first, round: 0, by: .usedUp(sent: now), now: now)
    let later = now.addingTimeInterval(86400)
    pictures.stopped(first, round: 0, by: .usedUp(sent: later), now: later)
    #expect(next(after: 86400) != .read(first) && next(after: 2 * 86400) == .read(first))
  }
  @Test mutating func usedUpHoldsAlsoWhenItsPictureWasDropped() {
    var books = NotebooksFile()
    _ = pictures.answer(.no, about: first, in: &books, seen: [])
    pictures.stopped(first, round: 0, by: .usedUp(sent: now), now: now)
    #expect(next() != .read(second))
  }
  @Test mutating func aFailedPictureWaitsLongerEachTimeAndIsThenGivenUp() {
    var at: TimeInterval = 0
    for minutes in [1.0, 4, 16, 64, 256] {
      pictures.stopped(first, round: 0, by: .failed, now: now.addingTimeInterval(at))
      at += minutes * 60
      #expect(next(after: at - 1) == .read(second) && next(after: at) == .read(first))
      #expect(next(sending: [second], after: at - 1) == .later(now.addingTimeInterval(at)))
    }
    pictures.stopped(first, round: 0, by: .failed, now: now.addingTimeInterval(at))
    #expect(pictures.all.map(\.state) == [.unread, .waiting])
  }
  @Test mutating func laterIsWhenTheSoonestMayBeTried() {
    pictures.stopped(first, round: 0, by: .failed, now: now)
    pictures.stopped(first, round: 0, by: .failed, now: now)
    pictures.stopped(second, round: 0, by: .failed, now: now)
    #expect(next() == .later(now.addingTimeInterval(60)))
  }
  @Test mutating func aLostConnectionIsNotHeldAgainstThePicture() {
    for _ in 0..<10 { pictures.stopped(first, round: 0, by: .offline, now: now) }
    #expect(next() == .read(second) && next(after: 60) == .read(first))
    pictures.stopped(first, round: 0, by: .signedOut, now: now)
    #expect(pictures.all[0].state == .waiting)
  }
  @Test mutating func aPictureThatCannotBeOpenedIsNotTriedAgain() {
    pictures.stopped(first, round: 0, by: .broken, now: now)
    #expect(pictures.all[0].state == .unread && next() == .read(second))
  }
  @Test mutating func aStopThatComesLateChangesNothing() {
    var books = NotebooksFile()
    pictures.take(.ask(nil), for: first, round: 0, into: &books, seen: [])
    pictures.stopped(first, round: 0, by: .broken, now: now)
    #expect(pictures.all[0].state == .asking(.what(nil)))
  }
  @Test mutating func aReplyStartsTheTriesAnew() {
    var books = NotebooksFile()
    for _ in 1...5 { pictures.stopped(first, round: 0, by: .failed, now: now) }
    pictures.take(.ask(nil), for: first, round: 0, into: &books, seen: [])
    _ = pictures.answer(.reply("x"), about: first, in: &books, seen: [])
    #expect(next() == .read(first))
    pictures.stopped(first, round: 1, by: .failed, now: now)
    #expect(pictures.all[0].state == .waiting)
  }
}

struct HandedNoticeTests {
  private var table = Table()

  @Test mutating func whatWasKeptIsToldWithoutASound() {
    let id = table.hand(receipt())
    #expect(table.pictures.notice(isOpen: false) == .init(about: .kept(id), hasSound: false))
    #expect(table.pictures.notice(isOpen: false) == nil)
  }
  @Test mutating func aQuestionAndAPictureThatWasNotReadMakeASound() {
    let id = table.hand(receipt("2840 JPY"))
    #expect(
      table.pictures.notice(isOpen: false)
        == .init(about: .question(id, table.asked(id)), hasSound: true))
    table.answer(.no, id)
    let unread = table.hand(.write(shape, [], []))
    #expect(table.pictures.notice(isOpen: false) == .init(about: .unread(unread), hasSound: true))
  }
  @Test mutating func severalAreToldAsOne() {
    _ = table.hand(receipt("2840 JPY"))
    _ = table.hand(receipt())
    #expect(
      table.pictures.notice(isOpen: false)
        == .init(about: .several(read: 2, questions: 1, unread: 0), hasSound: true))
    _ = table.hand(receipt("2480 JPY", "2026-12-19"))
    #expect(
      table.pictures.notice(isOpen: false)
        == .init(about: .several(read: 3, questions: 1, unread: 0), hasSound: false))
    _ = table.hand(.write(shape, [], []))
    #expect(
      table.pictures.notice(isOpen: false)
        == .init(about: .several(read: 3, questions: 1, unread: 1), hasSound: true))
  }
  @Test mutating func nothingIsNotifiedOfWhatThePersonSawInTheApp() {
    _ = table.hand(receipt("2840 JPY"))
    #expect(table.pictures.notice(isOpen: true) == nil)
    #expect(table.pictures.notice(isOpen: false) == nil)
    let id = table.hand(receipt())
    #expect(table.pictures.notice(isOpen: false) == .init(about: .kept(id), hasSound: false))
  }
  @Test mutating func whatThePersonAnsweredIsNoNewsButTheNextQuestionIs() {
    let id = table.hand(receipt("2840 JPY", "2026-12-30"))
    _ = table.pictures.notice(isOpen: false)
    table.yes(id)
    #expect(
      table.pictures.notice(isOpen: false)
        == .init(about: .question(id, table.asked(id)), hasSound: true))
    table.yes(id)
    #expect(table.state(id) == .done(.entry) && table.pictures.notice(isOpen: false) == nil)
  }
  @Test mutating func nothingIsToldAgainWhenTheAnswerDoesNotFit() {
    let id = table.hand(receipt(nil))
    _ = table.pictures.notice(isOpen: false)
    table.yes(id)
    #expect(table.pictures.notice(isOpen: false) == nil)
  }
  @Test mutating func aNotebookThePersonMadeIsNoNews() {
    let id = table.hand(book("春"))
    _ = table.pictures.notice(isOpen: false)
    table.yes(id)
    #expect(table.entry(id) != nil && table.pictures.notice(isOpen: false) == nil)
  }
  @Test mutating func nothingIsToldOfWhatStillWaitsOrWasDropped() {
    let id = table.hand(), dropped = table.hand()
    table.answer(.no, dropped)
    #expect(table.state(id) == .waiting && table.pictures.notice(isOpen: false) == nil)
  }
}

/// The iPhone's storage, where the app can stop after any write.
private struct Disk {
  var files: [String: Date] = [:]
  var books = Data(), items = Data(), pictures = Data()
  private var left = Int.max

  init() throws {
    books = try JSONEncoder().encode(NotebooksFile(books: [money]))
    items = try JSONEncoder().encode([KeptItem]())
    pictures = try JSONEncoder().encode(HandedPictures())
  }
  mutating func stop(after writes: Int) { left = writes }
  /// False when the app had stopped before it.
  private mutating func mayWrite() -> Bool {
    left -= 1
    return left >= 0
  }
  mutating func write(_ file: String) { if mayWrite() { files[file] = now } }
  mutating func delete(_ file: String) { if mayWrite() { files[file] = nil } }
  mutating func write(_ books: NotebooksFile) throws {
    if mayWrite() { self.books = try JSONEncoder().encode(books) }
  }
  mutating func write(_ items: [KeptItem]) throws {
    if mayWrite() { self.items = try JSONEncoder().encode(items) }
  }
  mutating func write(_ pictures: HandedPictures) throws {
    if mayWrite() { self.pictures = try JSONEncoder().encode(pictures) }
  }

  /// Opens the app anew.
  mutating func open() throws -> (table: Table, items: [KeptItem]) {
    left = .max
    let decoder = JSONDecoder()
    var table = Table()
    table.books = try decoder.decode(NotebooksFile.self, from: books)
    table.pictures = try decoder.decode(HandedPictures.self, from: pictures)
    let items = try decoder.decode([KeptItem].self, from: self.items)
    let spare = table.pictures.resume(files: files, books: table.books, items: items)
    try write(table.pictures)
    for file in spare { delete(file) }
    return (table, items)
  }
}

struct HandedStopTests {
  private let id = UUID()
  private var file: String { HandedPicture.file(id) }

  /// Hands over a picture, has it read, answers it, and tidies up: one write after another, until the app stops.
  private func run(_ disk: inout Disk, _ reading: HandedReading, _ answers: [HandedPicture.Answer])
    throws
  {
    var (table, items) = (Table(), [KeptItem]())
    disk.write(file)
    table.pictures.hand(id, now: now)
    table.pictures.found("合計 2,480円", in: id)
    try disk.write(table.pictures)
    table.take(reading, for: id)
    try disk.write(table.books)
    try disk.write(table.pictures)
    for answer in answers {
      if case .words(let item) = table.answer(answer, id) { items.append(item) }
      try disk.write(items)
      try disk.write(table.books)
      try disk.write(table.pictures)
    }
    _ = table.pictures.notice(isOpen: true)
    let spare = table.pictures.resume(files: disk.files, books: table.books, items: items)
    try disk.write(table.pictures)
    for file in spare { disk.delete(file) }
  }
  /// Goes on from whatever there is, as the app would.
  private func goOn(
    _ disk: inout Disk, _ reading: HandedReading, _ answers: [HandedPicture.Answer]
  ) throws {
    var (table, items) = try disk.open()
    if table.state(id) == .waiting { table.take(reading, for: id) }
    for answer in answers {
      if case .words(let item) = table.answer(answer, id) { items.append(item) }
    }
    try disk.write(items)
    try disk.write(table.books)
    try disk.write(table.pictures)
  }

  @Test(arguments: 0...8) func aStopLosesNoPictureAndKeepsNothingTwice(after writes: Int) throws {
    var disk = try Disk()
    disk.stop(after: writes)
    try run(&disk, receipt("2840 JPY"), [.yes(.isAmount(total))])
    let (table, _) = try disk.open()
    let isKept = table.entry(id) != nil
    // Before the first write there is no picture yet, and once it is kept its file is not needed.
    #expect(isKept || writes == 0 || disk.files[file] != nil && !table.pictures.all.isEmpty)
    if writes == 0 { return }
    if (4...5).contains(writes) { #expect(table.state(id) == .asking(.isAmount(total))) }
    try goOn(&disk, receipt("2840 JPY"), [.yes(.isAmount(total))])
    let ended = try disk.open().table
    #expect(ended.books.entries.map(\.id) == [id])
    #expect(ended.pictures.asking.isEmpty && disk.files.isEmpty)
  }
  @Test(arguments: 1...8) func aStopKeepsTheWordsOnce(after writes: Int) throws {
    var disk = try Disk()
    disk.stop(after: writes)
    try run(&disk, .ask(nil), [.keepWords])
    // Words that were not written yet are found again.
    var (table, items) = try disk.open()
    if table.state(id) == .waiting { table.pictures.found("合計 2,480円", in: id) }
    try disk.write(table.pictures)
    try goOn(&disk, .ask(nil), [.keepWords])
    (table, items) = try disk.open()
    #expect(items.map(\.id) == [id] && table.books.entries.isEmpty && disk.files.isEmpty)
  }
  @Test(arguments: 1...7) func aStopMakesANotebookOnce(after writes: Int) throws {
    var disk = try Disk()
    disk.stop(after: writes)
    try run(&disk, book("春"), [.yes(.makeNotebook)])
    try goOn(&disk, book("春"), [.yes(.makeNotebook)])
    let table = try disk.open().table
    #expect(table.books.books.map(\.name) == ["会計", "読書"] && table.books.entries.count == 1)
  }

  @Test func aNotebookRenamedBeforeTheStopIsNotMadeAgain() throws {
    var table = Table()
    table.books.books = []
    let id = table.hand(.propose(shape, [value("合計", "2840 JPY")], []))
    let before = table.pictures
    var renamed = try #require(before.all[0].proposed)
    renamed.name = "外食"
    table.answer(.make(renamed), id)
    table.pictures = before
    #expect(table.answer(.yes(.makeNotebook), id) == .wanted("外食"))
    #expect(table.books.books == [renamed])
  }
  @Test func findsEveryPictureAgainWithoutTheList() {
    var pictures = HandedPictures()
    let (older, kept) = (UUID(), UUID())
    let books = NotebooksFile(books: [money], entries: [Entry(id: kept, notebook: money.id)])
    let files = [
      file: now, HandedPicture.file(older): now.addingTimeInterval(-60),
      HandedPicture.file(kept): now, "x.jpg": now, "\(UUID()).png": now,
    ]
    #expect(pictures.resume(files: files, books: books, items: []) == [HandedPicture.file(kept)])
    #expect(pictures.all.map(\.id) == [older, id])
    #expect(pictures.all.map(\.at) == [now.addingTimeInterval(-60), now])
  }
  @Test func aPictureHandedOverAfterItWasFoundIsThereOnce() {
    var pictures = HandedPictures()
    _ = pictures.resume(files: [file: now], books: NotebooksFile(), items: [])
    pictures.hand(id, request: "つけて", now: now)
    #expect(pictures.all.map(\.request) == ["つけて"])
  }
  @Test func aPictureWithoutItsFileCannotBeReadButItsQuestionStays() {
    var table = Table()
    let waiting = table.hand(), asked = table.hand(receipt("2840 JPY"))
    _ = table.pictures.notice(isOpen: true)
    #expect(table.pictures.resume(files: [:], books: table.books, items: []).isEmpty)
    #expect(table.state(waiting) == .unread && table.state(asked) == .asking(.isAmount(total)))
    #expect(
      table.pictures.notice(isOpen: false) == .init(about: .unread(waiting), hasSound: true))
  }
  @Test func whatWasKeptStaysInTheListUntilItWasTold() {
    var table = Table()
    let id = table.hand(receipt())
    let files = [HandedPicture.file(id): now]
    func resume(_ files: [String: Date]) -> [String] {
      table.pictures.resume(files: files, books: table.books, items: [])
    }
    #expect(resume(files) == [HandedPicture.file(id)] && resume([:]).isEmpty)
    #expect(table.pictures.notice(isOpen: false)?.about == .kept(id))
    _ = resume([:])
    #expect(table.pictures.all.count == 1)
    _ = table.pictures.notice(isOpen: true)
    // Without its place in the list, a file still there would be taken for a new picture.
    #expect(resume(files) == [HandedPicture.file(id)] && table.pictures.all.count == 1)
    _ = resume([:])
    #expect(table.pictures.all.isEmpty)
  }
  /// As after a stop between the other files and the list.
  @Test(arguments: [true, false]) func findsWhatWasKeptBeforeTheStop(isTold: Bool) {
    var table = Table()
    let entry = table.hand(receipt("2840 JPY")), words = table.hand(.ask(nil))
    if isTold { _ = table.pictures.notice(isOpen: true) }
    table.books.entries = [Entry(id: entry, notebook: money.id)]
    let files = [HandedPicture.file(entry): now, HandedPicture.file(words): now]
    let spare = table.pictures.resume(
      files: files, books: table.books, items: [KeptItem(id: words)])
    #expect(spare == files.keys.sorted())
    #expect(table.state(entry) == .done(.entry) && table.state(words) == .done(.words))
    #expect(table.pictures.notice(isOpen: false)?.about == .kept(entry))
    _ = table.pictures.resume(files: [:], books: table.books, items: [KeptItem(id: words)])
    #expect(table.pictures.all.map(\.id) == [entry])
  }
  @Test func aPictureWhoseWordsWereKeptIsNotTakenForANewOne() {
    var pictures = HandedPictures()
    let spare = pictures.resume(
      files: [file: now], books: NotebooksFile(), items: [KeptItem(id: id)])
    #expect(spare == [file] && pictures.all.isEmpty)
  }
  @Test func theWordsAreNotHeldOnceTheyAreKept() {
    var table = Table()
    let id = table.hand(.ask(nil))
    table.answer(.keepWords, id)
    _ = table.pictures.resume(files: [:], books: table.books, items: [KeptItem(id: id)])
    #expect(table.pictures.all.isEmpty)
  }
  @Test func holdsNothingOfWhatWasDropped() throws {
    var table = Table()
    let id = table.hand("会員 傘", request: "これ")
    table.take(receipt("2840 JPY", "2026-12-30"), for: id)
    table.yes(id)
    table.answer(.no, id)
    let proposed = table.hand(book("春"))
    table.answer(.no, proposed)
    #expect(table.pictures.all[1].proposed == nil)
    var bare = HandedPicture(id: id, at: now)
    (bare.state, bare.news) = (.done(.dropped), .seen)
    #expect(table.pictures.all[0] == bare)
  }
}
