import Foundation
import Testing
import Together

@testable import Kept

/// Who sees what after one change follows another.
struct AudienceChangesTests {
  private let trip = UUID(), inn = UUID(), boat = UUID(), secret = UUID()
  private var file = TogetherFile(companions: [
    Companion(id: "yuki", name: "ゆき"), Companion(id: "ao", name: "あお"),
  ])

  @discardableResult private mutating func publish(
    _ wish: Wish, isBook: Bool = false
  ) -> [String: SealingKey] {
    file.publish(trip, called: "旅行", isBook: isBook, to: wish)
  }
  private mutating func goBack(to before: TogetherFile.Before) {
    _ = file.goBack(to: before, trip, called: "旅行", isBook: false)
  }
  private mutating func reach() {
    for index in file.spaces.indices { file.spaces[index].isMade = true }
    for index in file.companions.indices { file.companions[index].outbox = [] }
    file.leaving = []
  }
  /// Haru, whom the person said may see it.
  private mutating func meetHaru(saying things: [UUID]? = nil) {
    file.companions.append(Companion(id: "haru", name: "はる"))
    file.showsNext = things ?? [trip]
    _ = file.welcome("haru") { _ in ("旅行", false) }
  }
  private func sees(_ who: String, _ thing: UUID) -> Bool {
    file.seers(of: thing, in: trip).contains(who)
  }
  private func offer(_ space: String, isViewing: Bool, isBook: Bool = false) -> Companion.Offer {
    .init(
      space: space, key: SealingKey(), project: trip, name: "旅行",
      isViewing: isViewing ? true : nil, isBook: isBook ? true : nil)
  }

  // MARK: Choosing

  @Test func takenOffFromSomeOneSeesItAgainOnceItIsForEveryone() {
    var wish = Wish(.some, people: ["yuki": .view])
    wish.set("yuki", nil)
    wish.range = .everyone
    #expect(wish.access("yuki") == .view)
  }
  @Test func leftOutOfEveryoneOneIsNotAmongSomeEither() {
    var wish = Wish(.everyone, people: ["yuki": .edit])
    wish.set("yuki", nil)
    wish.range = .some
    #expect(wish.access("yuki") == nil)
  }
  @Test mutating func whoeverIsGoneIsNotShownIt() {
    publish(Wish(.some, people: ["yuki": .view]))
    file.companions[0].isGone = true
    #expect(file.wish(trip).range == .nobody)
    #expect(publish(Wish(.everyone)).count == 1)
  }

  // MARK: What an earlier version kept back

  /// As it was left where only what came later was shown. Ao was let in after the boat was put in.
  private mutating func leaveOnlyWhatCameLater(isForAll: Bool = false) {
    publish(
      isForAll ? Wish(.everyone) : Wish(.some, people: ["yuki": .edit, "ao": .view]))
    file.audiences = [
      Audience(id: trip, isForAll: isForAll, isAll: false, before: [inn], onlyMe: [secret])
    ]
    for index in file.spaces.indices {
      file.spaces[index].hidden =
        file.spaces[index].companion == "yuki" ? [inn, secret] : [inn, boat, secret]
    }
  }
  @Test mutating func whatWasKeptBackIsShownButForWhatIsOnlyThePersons() {
    leaveOnlyWhatCameLater()
    file.showAll { _ in [:] }
    #expect(file.shown(trip).map(\.hidden) == [[secret], [secret]])
    #expect(file.audience(trip) == Audience(id: trip, onlyMe: [secret]))
    // Hidden after that, a thing stays so the next time the app is opened.
    file.hide(inn, true, in: trip)
    file.showAll { _ in [:] }
    #expect(!sees("yuki", inn) && sees("yuki", boat))
  }
  @Test mutating func whatWasWrittenOnItWhileItWasKeptBackIsShownOnlyOnceThePersonSaysSo() throws {
    leaveOnlyWhatCameLater()
    let filed = Filed(
      project: trip, kind: "宿", facts: [Fact(name: "合言葉", text: "a", source: .written)])
    let own = OwnWords(KeptItem(id: inn, state: .found, filed: filed), on: nil)
    let index = try #require(file.spaces.firstIndex { $0.companion == "yuki" })
    let seen = UUID()
    file.showAll { [inn, trip] in $0 == trip ? [inn: own, seen: own] : [:] }
    #expect(file.spaces[index].holdsBack(inn, own) && !file.spaces[index].holdsBack(seen, own))
    file.spaces[index].showHeldBack(inn)
    #expect(!file.spaces[index].holdsBack(inn, own))
  }
  @Test mutating func someoneNewSeesWhatWasKeptBackToo() {
    leaveOnlyWhatCameLater(isForAll: true)
    file.showAll { _ in [:] }
    meetHaru()
    #expect(sees("haru", inn) && !sees("haru", secret))
  }
  @Test mutating func whatTheOtherKeepsToThemselfStaysHidden() throws {
    leaveOnlyWhatCameLater()
    let index = try #require(file.spaces.firstIndex { $0.companion == "yuki" })
    var hers = Replica(me: "yuki")
    let word = hers.set("item:\(inn)", [Replica.gone: Replica.withheld])
    _ = file.spaces[index].take(try #require(word))
    file.showAll { _ in [:] }
    #expect(file.spaces[index].hidden == [inn, secret])
    // Nor is it shown by letting someone else in, or by changing what the other may do.
    file.companions.append(Companion(id: "ken", name: "ケン"))
    publish(Wish(.some, people: ["yuki": .edit, "ken": .view]))
    #expect(!sees("yuki", inn) && sees("ken", inn))
    publish(Wish(.some, people: ["yuki": .view, "ken": .view]))
    #expect(!sees("yuki", inn) && sees("yuki", boat))
  }
  @Test mutating func whatTheOtherHasACopyOfFromBeforeIsLeftAlone() throws {
    publish(Wish(.some, people: ["yuki": .edit])); reach()
    let word = file.spaces[0].replica.set("item:\(inn)", ["name": "宿"])
    #expect(word != nil)
    publish(Wish()); reach()
    leaveOnlyWhatCameLater()
    let index = try #require(file.spaces.lastIndex { $0.companion == "yuki" })
    file.spaces[index].hidden.insert(boat)
    file.showAll { _ in [:] }
    #expect(!sees("yuki", inn) && sees("yuki", boat) && sees("ao", inn))
  }
  @Test mutating func whoOnlySeesItNowSeesAllThoughTheyUsedItOnce() throws {
    publish(Wish(.some, people: ["ao": .edit])); reach()
    #expect(file.spaces[0].replica.set("item:\(inn)", ["name": "宿"]) != nil)
    publish(Wish()); reach()
    leaveOnlyWhatCameLater()
    file.showAll { _ in [:] }
    #expect(sees("ao", inn) && sees("ao", boat))
  }
  @Test mutating func whatWasOnesOwnBeforeItWasTakenUpStaysSo() {
    file.join(offer("a", isViewing: false), from: "ao", here: nil)
    file.end("a")
    file.audiences = [Audience(id: trip, isAll: false, before: [inn])]
    file.join(offer("b", isViewing: false), from: "ao", here: [inn])
    file.showAll { _ in [:] }
    #expect(file.shown(trip).map(\.hidden) == [[inn]])
  }
  @Test mutating func whatIsNoLongerShownStaysThePersonsOwn() {
    leaveOnlyWhatCameLater()
    publish(Wish())
    file.showAll { _ in [:] }
    #expect(file.shown(trip).isEmpty && file.wish(trip) == Wish())
  }

  @Test mutating func someoneNewSeesAllWhenAllIsShown() {
    publish(Wish(.everyone))
    meetHaru()
    #expect(sees("haru", inn))
  }

  /// A file of the build before says so only in the space that has ended.
  @Test(arguments: [false, true]) func whatWasHiddenOnceIsShownToNobodyElse(_ isAgent: Bool) {
    var file = file
    file.companions.append(
      Companion(id: "old", name: "前", agent: isAgent ? .init(canWrite: false) : nil))
    file.spaces = [
      SharedProject(
        id: "s", companion: "old", project: trip, hidden: [boat], isMade: true, isHosted: true)
    ]
    file.end("s")
    _ = file.publish(
      trip, called: "旅行", isBook: false, to: Wish(.some, people: ["ao": .view]))
    #expect(file.seers(of: inn, in: trip) == ["ao"] && file.seers(of: boat, in: trip).isEmpty)
  }

  // MARK: Going back

  @Test mutating func goingBackKeepsWhatWasHiddenSince() {
    publish(Wish(.everyone))
    let before = file.before(trip)
    publish(Wish())
    file.hide(inn, true, in: trip)
    goBack(to: before)
    meetHaru()
    #expect(!sees("yuki", inn) && !sees("haru", inn))
  }
  @Test mutating func goingBackShowsItToNobodyMetSince() {
    publish(Wish(.everyone, leftOut: ["ao"]))
    let before = file.before(trip)
    publish(Wish())
    meetHaru(saying: [])
    goBack(to: before)
    #expect(file.shown(trip).map(\.companion) == ["yuki"])
    #expect(file.wish(trip).leftOut == ["ao", "haru"])
  }
  @Test mutating func goingBackKeepsWhoWasSaidYesToSince() {
    publish(Wish(.everyone))
    let before = file.before(trip)
    publish(Wish(.everyone, people: ["yuki": .edit]))
    meetHaru()
    goBack(to: before)
    #expect(file.shown(trip).contains { $0.companion == "haru" })
  }

  // MARK: What another offers

  @Test mutating func whatAnotherShowsLeavesOnesOwnAlone() {
    publish(Wish(.everyone, people: ["yuki": .edit]))
    file.join(offer("a", isViewing: true), from: "yuki", here: [])
    file.join(offer("b", isViewing: true), from: "ao", here: [])
    #expect(sees("yuki", inn) && file.audience(trip).isForAll)
    #expect(file.spaces.filter(\.isSeen).map(\.id) == ["a", "b"])
  }
  @Test mutating func aNotebookIsOfferedAndTakenUpAsOne() {
    publish(Wish(.some, people: ["yuki": .view]), isBook: true)
    #expect(file.spaces[0].isBook == true && file.companions[0].outbox[0].isBook == true)
    file.join(offer("a", isViewing: true, isBook: true), from: "ao", here: nil)
    #expect(file.spaces[1].isBook == true)
  }
  @Test mutating func whatOnlyTheyToldOfIsNotStillSeen() throws {
    publish(Wish(.some, people: ["yuki": .edit]))
    var hers = Replica(me: "yuki")
    let word = hers.set("item:\(inn)", ["name": "宿"])
    _ = file.spaces[0].take(try #require(word))
    file.hide(inn, true, in: trip)
    #expect(file.spaces[0].hidden == [inn] && file.stillSeeing(inn, in: trip).isEmpty)
  }
  @Test mutating func whatIsHiddenFromOneAloneStaysSoWhateverIsChanged() {
    publish(Wish(.some, people: ["yuki": .edit]))
    file.spaces[0].hidden = [inn]
    for wish in [
      Wish(.some, people: ["yuki": .edit, "ao": .view]),
      Wish(.some, people: ["yuki": .view, "ao": .view]), Wish(.some, people: ["yuki": .edit]),
    ] {
      publish(wish)
      #expect(!sees("yuki", inn) && sees("yuki", boat))
    }
  }
  @Test mutating func whatIsHeldBackStaysSoWhenTheyMayDoSomethingElse() {
    publish(Wish(.some, people: ["yuki": .edit]))
    file.spaces[0].heldBack = [inn: ["fact.a": "b"]]
    publish(Wish(.some, people: ["yuki": .view]))
    publish(Wish(.some, people: ["yuki": .edit]))
    #expect(file.shown(trip).map(\.heldBack) == [[inn: ["fact.a": "b"]]])
  }
  /// Coming back after it was stopped halfway, the app takes away only what the other took away.
  @Test func tellsWhoTookItAway() throws {
    var mine = Replica(me: "a"), hers = Replica(me: "y")
    _ = mine.set("plan:1", ["title": "下見"])
    _ = mine.set("plan:1", [Replica.gone: "1"])
    #expect(mine.isGone("plan:1") && !mine.isGoneByOther("plan:1"))
    let gone = hers.set("plan:2", [Replica.gone: "1"])
    mine.take(try #require(gone))
    #expect(mine.isGoneByOther("plan:2") && !mine.isGoneByOther("plan:3"))
  }
  @Test(arguments: [false, true]) func onceStoppedItIsNotTakenUpAgain(_ isStoppedHere: Bool) {
    var file = file
    file.join(offer("a", isViewing: false), from: "yuki", here: nil)
    if isStoppedHere { file.leave("a") } else { file.end("a") }
    let again = file.join(offer("b", isViewing: false), from: "yuki", here: [inn])
    #expect((again == nil) == isStoppedHere && file.leaving.contains("b") == isStoppedHere)
    // Deleted here, there is nothing of the person's for it to reach.
    #expect(file.join(offer("c", isViewing: false), from: "yuki", here: nil) != nil)
  }
  /// Told from here, the other is to hear of it soon.
  @Test mutating func knowsWhichOfTheTwoEndedIt() {
    for wish in [Wish(.nobody), Wish(.some, people: ["yuki": .view])] {
      publish(Wish(.some, people: ["yuki": .edit]))
      reach()
      let id = file.spaces.last?.id
      publish(wish)
      #expect(file.spaces.first { $0.id == id }.map { $0.isEnded && $0.leftAt != nil } == true)
      publish(Wish(.nobody))
    }
    file.spaces = []
    file.join(offer("a", isViewing: false), from: "yuki", here: nil)
    file.join(offer("b", isViewing: false), from: "yuki", here: [inn])
    #expect(file.spaces.map(\.isEnded) == [true, false] && file.spaces[0].leftAt == nil)
    file.leave("b")
    #expect(file.spaces[1].isLeft == true && file.spaces[1].leftAt != nil)
  }
  @Test mutating func aPlanIsSeenByThoseWhoSeeWhatItIsFor() {
    let visit = UUID()
    publish(Wish(.some, people: ["ao": .view, "yuki": .view]))
    #expect(Set(file.seers(ofPlan: visit, for: inn, in: trip)) == ["ao", "yuki"])
    let ao = file.spaces.firstIndex { $0.companion == "ao" }
    file.spaces[ao!].hidden = [inn]
    #expect(file.seers(ofPlan: visit, for: inn, in: trip) == ["yuki"])
    #expect(Set(file.seers(ofPlan: visit, for: nil, in: trip)) == ["ao", "yuki"])
    file.hide(visit, true, in: trip)
    #expect(file.seers(ofPlan: visit, for: nil, in: trip).isEmpty)
  }
  @Test mutating func whatIsShownHasItsNameBeforeAnythingCame() {
    file.join(offer("a", isViewing: true), from: "yuki", here: nil)
    #expect(Seen(file.spaces[0], nameless: "", me: "", name: "")?.project.name == "旅行")
  }
  @Test mutating func whatCameBackAfterItWasGoneIsNew() throws {
    file.join(offer("a", isViewing: false), from: "yuki", here: nil)
    #expect(file.spaces[0].isUnopened)
    var hers = Replica(me: "yuki")
    let new = hers.set("item:\(inn)", ["name": "宿"]),
      gone = hers.set("item:\(inn)", [Replica.gone: "1"]),
      back = hers.set("item:\(inn)", [Replica.gone: nil])
    _ = file.spaces[0].take(try #require(new))
    _ = file.spaces[0].take(try #require(gone))
    let taken = file.spaces[0].take(try #require(back))
    #expect(taken.isNew && !file.spaces[0].isUnopened)
  }
  @Test mutating func onlyWhatWasOfferedAndNotReadIsUnopened() {
    publish(Wish(.some, people: ["yuki": .edit]))
    #expect(!file.spaces[0].isUnopened)
    publish(Wish())
    file.spaces = []
    file.join(offer("a", isViewing: false), from: "ao", here: nil)
    #expect(file.spaces[0].isUnopened)
    file.spaces[0].seen = 1
    #expect(!file.spaces[0].isUnopened)
  }
  /// What they did before they heard of it must not come back, nor take the thing away here.
  @Test mutating func whatIsHiddenFromSomeoneIsNotTheirsToChange() throws {
    publish(Wish(.some, people: ["yuki": .edit]))
    file.hide(inn, true, in: trip)
    var hers = Replica(me: "yuki")
    let word = hers.set("item:\(inn)", ["name": "n"]),
      other = hers.set("item:\(boat)", ["name": "n"])
    let taken = file.spaces[0].take(try #require(word))
    #expect(taken.fields.isEmpty && !taken.isNew && !sees("yuki", inn))
    let known = file.spaces[0].take(try #require(other))
    #expect(known.fields == ["name"] && known.isNew)
  }

  /// Each has a copy from an earlier time, and both show it to the other before they hear of it.
  @Test mutating func sharedWithEachOtherAtOnceOneOfTheTwoStays() throws {
    // Ao showed it to the person once.
    file.join(offer("0", isViewing: false), from: "ao", here: nil)
    file.end("0")
    var theirs = TogetherFile(companions: [Companion(id: "ao", name: "あおい")])
    _ = theirs.publish(
      trip, called: "旅行", isBook: false, to: Wish(.some, people: ["ao": .edit]))
    theirs.end(theirs.spaces[0].id)
    let edit = Wish(.some, people: ["ao": .edit])
    publish(edit)
    _ = theirs.publish(trip, called: "旅行", isBook: false, to: edit)
    let mine = try #require(file.companions[1].outbox.first),
      hers = try #require(theirs.companions[0].outbox.first)
    reach()
    for index in theirs.spaces.indices { theirs.spaces[index].isMade = true }
    (theirs.companions[0].outbox, theirs.leaving) = ([], [])
    file.join(hers, from: "ao", here: [inn])
    theirs.join(mine, from: "ao", here: [inn])
    file.leaving.forEach { theirs.end($0) }
    theirs.leaving.forEach { file.end($0) }
    #expect(file.shown(trip).map(\.id) == [hers.space])
    #expect(theirs.shown(trip).map(\.id) == [hers.space])
  }

  // MARK: Ending

  @Test mutating func whatWaitsIsNotSentOnceItEnded() throws {
    publish(Wish(.some, people: ["yuki": .view, "ao": .edit]))
    for index in file.spaces.indices {
      let word = file.spaces[index].replica.set("item:\(inn)", ["name": "宿"])
      file.spaces[index].outbox = [.init(change: try #require(word))]
    }
    publish(Wish())
    #expect(file.spaces.flatMap(\.outbox).isEmpty)
    // Used together, it stays known what each had. Only seen, nothing stays.
    #expect(file.spaces.first { $0.access == .edit }?.replica.items.isEmpty == false)
    #expect(file.spaces.first { $0.access == .view }?.replica.items.isEmpty == true)
  }
  @Test mutating func whoeverIsGoneHoldsNothingBack() {
    publish(Wish(.some, people: ["yuki": .edit])); reach()
    publish(Wish(.some, people: ["yuki": .view]))
    file.companions[0].isGone = true
    #expect(file.leavingFirst.count == 1)
    publish(Wish())
    #expect(file.stillSeeing(trip, .view).isEmpty && file.stillSeeing(trip, .edit).isEmpty)
  }
  @Test mutating func anOfferNotSentYetHasNotReached() {
    publish(Wish(.some, people: ["yuki": .view]))
    file.spaces[0].isMade = true
    #expect(file.notReached(trip) == ["yuki"])
  }
}

struct SharedBookChangesTests {
  private let shop = Field(name: "店", type: .place), sum = Field(name: "合計", type: .money)
  private var book: Notebook { Notebook(name: "会計", isMoney: false, fields: [shop, sum]) }

  @Test func saysOnlyOfMoneyThatItIs() {
    #expect(book.shared["isMoney"] == .some(nil))
    #expect(Notebook(name: "", isMoney: true, fields: []).shared["isMoney"] == "1")
  }
  @Test func aFieldWithoutANameArrives() {
    let field = Field(name: "", type: .place)
    var there = Notebook(name: "", isMoney: false, fields: [])
    there.become(
      Notebook(name: "", isMoney: false, fields: [field]).shared.compactMapValues(\.self))
    #expect(there.fields == [field])
  }
  @Test func aFieldPutAwayHereStaysAwayWhenItArrivesAgain() {
    var mine = book
    mine.fields[0].isHidden = true
    mine.become(book.shared.compactMapValues(\.self))
    #expect(
      mine.fields.map(\.id) == [shop.id, sum.id] && mine.fields.map(\.isHidden) == [true, false])
  }
  @Test(arguments: ["", "|x", "x|", "||", "🍞\n"]) func anyWordsArriveAsTheyAre(_ words: String) {
    let entry = Entry(notebook: book.id, values: [shop.id: .init(text: words, source: .written)])
    var there = Entry(id: entry.id, notebook: book.id)
    there.become(
      entry.shared(in: book, mine: [], name: "").compactMapValues(\.self), in: book, me: "",
      name: "x")
    #expect(there.values[shop.id] == entry.values[shop.id])
  }
  @Test func aSourceNobodyKnowsIsAGuess() {
    let book = book
    var entry = Entry(notebook: book.id)
    entry.become(["value.\(shop.id)": "zzz|t"], in: book, me: "", name: "")
    #expect(entry.values[shop.id]?.source == .guessed)
  }

  @Test func whenItIsToldStaysThePersonsOwn() {
    let day = Date(timeIntervalSince1970: 1_577_836_800)
    var plan = Arrival(at: .distantPast)
    plan.starts = day
    plan.become(["title": "宿", "starts": day.formatted(.iso8601)], in: UUID(), isNew: false)
    #expect(plan.at == .distantPast)
    var errand = Arrival(at: .distantPast)
    errand.become(["title": "電話"], in: UUID(), isNew: false)
    #expect(errand.at == .distantPast)
  }
  @Test func whatWasDoneStaysDoneThenAndNotOnceItIsPlannedAgain() {
    var errand = Arrival()
    (errand.answer, errand.answered) = (.yes, .distantPast)
    errand.become(["title": "電話", "done": "1"], in: UUID(), isNew: false)
    #expect(errand.answered == .distantPast)
    errand.become(["title": "電話", "starts": "2027-01-16T05:00:00Z"], in: UUID(), isNew: false)
    #expect(errand.answer == nil && errand.answered == nil)
  }

  private func shown(_ isBook: Bool, _ words: [(UUID, [String: String?])]) throws -> Seen? {
    var space = SharedProject(
      id: "s", companion: "yuki", project: UUID(), isMade: true, isHosted: false, isViewing: true,
      isBook: isBook ? true : nil)
    var hers = Replica(me: "yuki")
    for (id, fields) in words {
      let word = hers.set("\(isBook ? "entry" : "item"):\(id)", fields)
      _ = space.take(try #require(word))
    }
    return Seen(space, nameless: "", me: "", name: "")
  }
  @Test func theNewestIsFirst() throws {
    let old = UUID(), new = UUID()
    let entries = try shown(
      true, [(old, ["at": "2020-01-01T00:00:00Z"]), (new, ["at": "2021-01-01T00:00:00Z"])])
    #expect(entries?.entries.map(\.id) == [new, old])
    let items = try shown(false, [(old, ["name": "a"]), (new, ["name": "b"])])
    #expect(items?.items.map(\.id) == [new, old])
  }
}
