import Foundation
import Testing
import Together

@testable import Kept

/// Aoi shows a wedding to some of the four she is connected with.
struct AudienceTests {
  private let wedding = UUID(), hall = UUID(), dress = UUID()
  private var file = TogetherFile(companions: [
    Companion(id: "yuki", name: "ゆき"), Companion(id: "ao", name: "あお"),
    Companion(id: "ken", name: "ケン"),
    Companion(id: "bot", name: "Claude Code", agent: .init(canWrite: true)),
  ])

  @discardableResult private mutating func publish(_ wish: Wish) -> [String: SealingKey] {
    file.publish(wedding, called: "春の結婚式", isBook: false, to: wish, things: [hall])
  }
  /// The server has heard of everything so far.
  private mutating func reach() {
    for index in file.spaces.indices { file.spaces[index].isMade = true }
    for index in file.companions.indices { file.companions[index].outbox = [] }
    file.leaving = []
  }
  private var seeing: [String: Access] {
    .init(uniqueKeysWithValues: file.shown(wedding).map { ($0.companion, $0.access) })
  }

  @Test func nothingIsShownUntilThePersonSaysSo() {
    #expect(file.wish(wedding) == Wish() && file.shown(wedding).isEmpty)
  }

  @Test mutating func onlyTheChosenSeeIt() throws {
    let keys = publish(Wish(.some, people: ["yuki": .edit, "ao": .view]))
    #expect(seeing == ["yuki": .edit, "ao": .view] && keys.count == 2)
    for space in file.spaces {
      let who = try #require(file.companions.first { $0.id == space.companion })
      let offer = try #require(who.outbox.first)
      #expect(offer.space == space.id && offer.key == keys[space.id] && offer.project == wedding)
      #expect(offer.isViewing == (who.id == "ao" ? true : nil) && offer.replaces == nil)
      #expect(space.isHosted && !space.isMade)
    }
    #expect(file.companions.first { $0.id == "ken" }?.outbox.isEmpty == true)
    #expect(file.wish(wedding).range == .some)
  }

  @Test mutating func everyoneIsThePeopleAndNoAgent() {
    publish(Wish(.everyone, people: ["yuki": .edit], leftOut: ["ken"]))
    #expect(seeing == ["yuki": .edit, "ao": .view])
    #expect(file.wish(wedding).range == .everyone && file.wish(wedding).leftOut == ["ken"])
  }

  @Test mutating func backToNobodyEndsAllOfIt() {
    publish(Wish(.everyone)); reach()
    let made = Set(file.spaces.map(\.id))
    #expect(publish(Wish()).isEmpty)
    #expect(seeing.isEmpty && Set(file.leaving) == made && file.spaces.allSatisfy(\.isEnded))
    #expect(Set(file.stillSeeing(wedding, .view)) == ["yuki", "ao", "ken"])
    #expect(file.stillSeeing(wedding, .edit).isEmpty)
    file.leaving = []
    #expect(file.stillSeeing(wedding, .view).isEmpty && file.wish(wedding).range == .nobody)
  }

  @Test mutating func whoWasNeverToldIsNotLeft() {
    publish(Wish(.some, people: ["yuki": .view]))
    #expect(file.notReached(wedding) == ["yuki"])
    publish(Wish())
    #expect(file.leaving.isEmpty && file.companions.allSatisfy(\.outbox.isEmpty))
  }

  @Test mutating func sayingTheSameAgainChangesNothing() {
    let wish = Wish(.some, people: ["yuki": .edit, "ao": .view])
    publish(wish); reach()
    let before = file.spaces.map(\.id)
    #expect(publish(wish).isEmpty && file.spaces.map(\.id) == before && file.leaving.isEmpty)
  }

  @Test func onlyOneMayEdit() {
    var wish = Wish(.some, people: ["yuki": .edit])
    wish.set("ao", .edit)
    #expect(wish.people == ["yuki": .view, "ao": .edit])
    wish.set("ao", nil)
    #expect(wish.access("ao") == nil && wish.access("yuki") == .view)
    wish = Wish(.everyone, people: ["yuki": .edit])
    wish.set("yuki", nil)
    #expect(wish.leftOut == ["yuki"] && wish.access("yuki") == nil && wish.access("ao") == .view)
    wish.set("yuki", .view)
    #expect(wish.leftOut.isEmpty && wish.access("yuki") == .view)
  }

  /// The old editor's space ends, and one they can only see comes in its place, under another key.
  @Test mutating func whoCouldEditOnlySeesItWhenAnotherIsChosen() throws {
    publish(Wish(.some, people: ["yuki": .edit, "ao": .view], isAll: true)); reach()
    let old = try #require(file.shown(wedding).first { $0.companion == "yuki" })
    var wish = file.wish(wedding)
    wish.set("ao", .edit)
    let keys = publish(wish)
    #expect(seeing == ["yuki": .view, "ao": .edit] && keys.count == 2 && file.leaving.count == 2)
    let offer = try #require(file.companions.first { $0.id == "yuki" }?.outbox.first)
    #expect(offer.replaces == old.id && offer.space != old.id && offer.isViewing == true)
    #expect(file.leavingFirst.isEmpty)
    file.companions[0].outbox = []
    #expect(file.leavingFirst == [old.id])
    // Neither lost sight of it.
    #expect(file.stillSeeing(wedding, .view).isEmpty && file.stillSeeing(wedding, .edit).isEmpty)
  }
  @Test mutating func whoCouldEditStillUsesItUntilTheServerHears() {
    publish(Wish(.some, people: ["yuki": .edit, "ao": .view])); reach()
    publish(Wish())
    #expect(file.stillSeeing(wedding, .edit) == ["yuki"])
    #expect(file.stillSeeing(wedding, .view) == ["ao"])
  }

  @Test mutating func onlyWhatComesLaterIsShownUnlessAllIs() {
    publish(Wish(.some, people: ["yuki": .view])); reach()
    #expect(file.seers(of: hall, in: wedding).isEmpty)
    #expect(file.seers(of: dress, in: wedding) == ["yuki"])
    publish(Wish(.some, people: ["yuki": .view, "ao": .view], isAll: true))
    #expect(file.seers(of: hall, in: wedding) == ["yuki", "ao"])
    publish(Wish(.some, people: ["yuki": .view, "ao": .view]))
    #expect(file.seers(of: hall, in: wedding).isEmpty)
  }

  /// Shown to one from the start, and to everyone only later: someone new sees nothing from between.
  @Test mutating func whatWasThereBeforeItWasForEveryoneIsNotShownToSomeoneNew() {
    publish(Wish(.some, people: ["yuki": .view]))
    _ = file.publish(
      wedding, called: "春の結婚式", isBook: false, to: Wish(.everyone), things: [hall, dress])
    #expect(file.audience(wedding).before == [hall, dress])
    // Said again, it is still what was there the first time.
    _ = file.publish(
      wedding, called: "春の結婚式", isBook: false, to: Wish(.everyone, leftOut: ["ken"]),
      things: [hall, dress, UUID()])
    #expect(file.audience(wedding).before == [hall, dress])
  }

  /// What the other put in would be taken off their own iPhone, were it hidden from them.
  @Test mutating func whatTheOtherPutInStaysWithThem() throws {
    publish(Wish(.some, people: ["yuki": .edit, "ao": .view], isAll: true)); reach()
    let index = try #require(file.spaces.firstIndex { $0.companion == "yuki" })
    var hers = Replica(me: "yuki")
    let word = hers.set("item:\(dress)", ["name": "ドレス", "by": "yuki"])
    _ = file.spaces[index].take(try #require(word))
    _ = file.publish(
      wedding, called: "春の結婚式", isBook: false,
      to: Wish(.some, people: ["yuki": .edit, "ao": .view]), things: [hall, dress])
    #expect(file.spaces[index].hidden == [hall])
    #expect(file.shown(wedding).first { $0.companion == "ao" }?.hidden == [hall, dress])
    publish(Wish(.some, people: ["yuki": .edit, "ao": .view], isAll: true)); reach()
    _ = file.publish(
      wedding, called: "春の結婚式", isBook: false, to: Wish(.some, people: ["yuki": .view]),
      things: [hall, dress])
    #expect(file.shown(wedding).map(\.hidden) == [[hall]])
  }

  @Test mutating func takingBackAHidingShowsItToThoseWhoSawIt() {
    publish(Wish(.some, people: ["yuki": .view]))
    _ = file.publish(
      wedding, called: "春の結婚式", isBook: false,
      to: Wish(.some, people: ["yuki": .view, "ao": .view]),
      things: [hall, dress])
    #expect(file.seers(of: dress, in: wedding) == ["yuki"])
    let before = file.before(wedding)
    file.hide(dress, true, in: wedding)
    file.goBack(to: before, of: dress, in: wedding)
    #expect(file.seers(of: dress, in: wedding) == ["yuki"])
    #expect(file.audience(wedding) == Audience(id: wedding, before: [hall]))
    // Shown to both by a slip, it goes back to being seen by neither.
    let kept = file.before(wedding)
    file.hide(hall, false, in: wedding)
    #expect(file.seers(of: hall, in: wedding).count == 2)
    file.goBack(to: kept, of: hall, in: wedding)
    #expect(file.seers(of: hall, in: wedding).isEmpty && file.audience(wedding).before == [hall])
    // Someone it was shown to in between sees it as it is meant for all.
    publish(Wish(.some, people: ["yuki": .view, "ao": .view, "ken": .view], isAll: true))
    file.hide(hall, false, in: wedding)
    file.goBack(to: kept, of: hall, in: wedding)
    #expect(!file.seers(of: hall, in: wedding).contains("ken"))
  }

  @Test mutating func whatWasHiddenIsSeenUntilTheOtherIsTold() throws {
    publish(Wish(.some, people: ["yuki": .view], isAll: true)); reach()
    let word = file.spaces[0].replica.set("item:\(hall)", ["name": "川辺のホール"])
    #expect(word != nil && file.stillSeeing(hall, in: wedding).isEmpty)
    file.hide(hall, true, in: wedding)
    file.hide(dress, true, in: wedding)
    #expect(file.stillSeeing(hall, in: wedding) == ["yuki"])
    #expect(file.stillSeeing(dress, in: wedding).isEmpty)
    let gone = file.spaces[0].replica.set("item:\(hall)", [Replica.gone: "1"])
    file.spaces[0].outbox = [.init(change: try #require(gone))]
    #expect(file.stillSeeing(hall, in: wedding) == ["yuki"])
    file.spaces[0].outbox = []
    #expect(file.stillSeeing(hall, in: wedding).isEmpty)
  }

  @Test mutating func whatThePersonKeepsIsShownToNobody() {
    publish(Wish(.some, people: ["yuki": .edit], isAll: true))
    file.hide(dress, true, in: wedding)
    #expect(
      file.seers(of: dress, in: wedding).isEmpty && file.seers(of: hall, in: wedding) == ["yuki"])
    // Whoever comes later, and whatever else is changed.
    publish(Wish(.everyone, people: ["ao": .edit]))
    publish(Wish(.everyone, people: ["ao": .edit], isAll: true))
    #expect(file.seers(of: dress, in: wedding).isEmpty)
    #expect(file.seers(of: hall, in: wedding).count == 3)
    file.hide(dress, false, in: wedding)
    #expect(file.seers(of: dress, in: wedding).count == 3)
  }

  @Test mutating func someoneNewSeesOnlyWhatThePersonSaidYesTo() {
    let trip = UUID(), secret = UUID()
    publish(Wish(.everyone))
    _ = file.publish(trip, called: "夏の旅行", isBook: false, to: Wish(.everyone), things: [])
    _ = file.publish(
      secret, called: "本", isBook: true, to: Wish(.some, people: ["ao": .view]), things: [])
    file.hide(dress, true, in: wedding)
    file.companions.append(Companion(id: "haru", name: "はる"))
    file.showsNext = [wedding, secret]
    let keys = file.welcome("haru") { _ in ("名前", false) }
    let new = file.spaces.filter { $0.companion == "haru" }
    #expect(keys.count == 1 && new.map(\.project) == [wedding] && new[0].access == .view)
    #expect(new[0].hidden == [hall, dress] && file.showsNext == nil)
    #expect(file.wish(trip).leftOut == ["haru"] && file.wish(trip).access("haru") == nil)
  }
  @Test mutating func someoneNewSeesNothingWhenThePersonWasNotAsked() {
    publish(Wish(.everyone))
    file.companions.append(Companion(id: "haru", name: "はる"))
    #expect(file.welcome("haru") { _ in ("名前", false) }.isEmpty)
    #expect(!file.shown(wedding).contains { $0.companion == "haru" })
  }

  /// What build 20261225.122450 left: one other person, who can edit, and things hidden from them.
  @Test mutating func whatTwoAlreadyShareIsTheirsAlone() {
    file.spaces = [
      SharedProject(
        id: "old", companion: "yuki", project: wedding, hidden: [dress], isMade: true,
        isHosted: true)
    ]
    // All but what was hidden is seen, and the screen has to say so.
    #expect(file.wish(wedding) == Wish(.some, people: ["yuki": .edit], isAll: true))
    publish(Wish(.some, people: ["yuki": .edit, "ao": .view], isAll: true))
    #expect(file.seers(of: dress, in: wedding).isEmpty)
    #expect(file.spaces[0].id == "old" && !file.spaces[0].isEnded && file.leaving.isEmpty)
  }

  @Test mutating func goingBackShowsWhatWasShown() {
    publish(Wish(.some, people: ["yuki": .edit])); reach()
    let before = file.before(wedding)
    #expect(file.seers(of: dress, in: wedding) == ["yuki"])
    publish(Wish())
    let keys = file.goBack(
      to: before, wedding, called: "春の結婚式", isBook: false, things: [hall, dress])
    #expect(keys.count == 1 && seeing == ["yuki": .edit])
    // Shown since it was shared, the dress is not kept back for having been there when it was shared again.
    #expect(file.seers(of: dress, in: wedding) == ["yuki"])
    #expect(file.seers(of: hall, in: wedding).isEmpty)
  }

  private func offer(_ space: String, isViewing: Bool, replaces: String? = nil) -> Companion.Offer {
    .init(
      space: space, key: SealingKey(), project: wedding, name: "春の結婚式",
      isViewing: isViewing ? true : nil, replaces: replaces)
  }
  @Test mutating func whatIsOnlySeenLeavesWhatIsOnesOwn() {
    publish(Wish(.some, people: ["yuki": .edit]))
    #expect(file.join(offer("a", isViewing: true), from: "ao", here: [hall]) != nil)
    #expect(seeing == ["yuki": .edit] && file.spaces.filter(\.isSeen).map(\.id) == ["a"])
    #expect(file.join(offer("a", isViewing: true), from: "ao", here: []) == nil)
    #expect(file.join(offer("b", isViewing: true), from: "bot", here: []) == nil)
    file.join(offer("c", isViewing: true, replaces: "a"), from: "ao", here: [])
    #expect(file.spaces.filter(\.isSeen).map(\.id) == ["c"] && file.leaving == ["a"])
  }
  @Test mutating func whoeverMayEditFromNowOnTakesItUp() {
    file.join(offer("a", isViewing: true), from: "ao", here: nil)
    #expect(file.join(offer("b", isViewing: false, replaces: "a"), from: "ao", here: nil) != nil)
    #expect(seeing == ["ao": .edit] && !file.spaces.contains { $0.isSeen })
  }
  @Test mutating func whoeverOnlySeesItFromNowOnUsesItNoMore() {
    file.join(offer("a", isViewing: false), from: "ao", here: nil)
    file.join(offer("b", isViewing: true, replaces: "a"), from: "ao", here: [hall])
    #expect(seeing.isEmpty && file.spaces.filter(\.isSeen).map(\.id) == ["b"])
    // The copy that stayed is taken up again, and what is in it stays the person's own.
    let again = file.join(offer("c", isViewing: false, replaces: "b"), from: "ao", here: [hall])
    #expect(again?.hidden == [hall] && seeing == ["ao": .edit])
    #expect(!file.spaces.contains { $0.isSeen })
  }

  /// Whoever once saw it knows its id, and could offer it back to be let into it.
  @Test func nobodyReachesIntoWhatIsThePersonsOwn() {
    for wish in [Wish(), Wish(.everyone), Wish(.some, people: ["yuki": .edit])] {
      var aoi = self
      aoi.publish(wish)
      aoi.reach()
      let before = aoi.seeing
      for (space, isBook) in [("a", false), ("b", true)] {
        var offer = offer(space, isViewing: false)
        offer.isBook = isBook ? true : nil
        #expect(aoi.file.join(offer, from: "ken", here: []) == nil)
        #expect(aoi.file.leaving.contains(space) && !aoi.file.spaces.contains { $0.id == space })
      }
      #expect(aoi.seeing == before)
    }
  }
  @Test mutating func whoeverItWasSharedWithCannotOfferItBack() {
    publish(Wish(.some, people: ["yuki": .edit])); reach()
    publish(Wish()); reach()
    #expect(file.join(offer("a", isViewing: false), from: "yuki", here: [hall]) == nil)
    // Nor someone whose own it was, once it is shown to others.
    file.join(offer("b", isViewing: false), from: "ao", here: nil)
    file.end("b"); reach()
    publish(Wish(.some, people: ["yuki": .view]))
    #expect(file.join(offer("c", isViewing: false), from: "ao", here: [hall]) == nil)
    publish(Wish(.everyone, leftOut: ["yuki", "ao", "ken"])); reach()
    #expect(file.join(offer("d", isViewing: false), from: "ao", here: [hall]) == nil)
    publish(Wish()); reach()
    #expect(file.join(offer("e", isViewing: false), from: "ao", here: [hall]) != nil)
  }
  @Test mutating func nothingStaysOfWhatIsNoLongerShown() throws {
    file.join(offer("a", isViewing: true), from: "ao", here: [])
    var hers = Replica(me: "ao")
    let change = hers.set("item:\(hall)", ["name": "川辺のホール"])
    _ = file.spaces[0].take(try #require(change))
    #expect(file.spaces[0].replica.items.count == 1)
    file.end("a")
    #expect(file.spaces[0].replica.items.isEmpty)
  }

  /// Kept from an earlier time, the copy is not told to be gone when the other shows the same thing again.
  @Test mutating func aCopyFromBeforeIsSharedAgainOnceTheOtherShowsIt() throws {
    file.join(offer("0", isViewing: false), from: "ao", here: nil)
    file.join(offer("a", isViewing: false), from: "ao", here: [hall, dress])
    var hers = Replica(me: "ao")
    let new = hers.set("item:\(hall)", ["name": "川辺のホール"])
    let gone = hers.set("item:\(dress)", [Replica.gone: "1"])
    #expect(file.spaces[1].take(try #require(new)).isNew)
    _ = file.spaces[1].take(try #require(gone))
    #expect(file.spaces[1].hidden == [dress])
    file.spaces[1].hidden = [hall]
    let later = hers.set("item:\(hall)", ["note": "広い"])
    #expect(!file.spaces[1].take(try #require(later)).isNew && file.spaces[1].hidden == [hall])
  }

  @Test func whoOnlySeesItIsNotToldWhoPutItIn() {
    let all: [String: String?] = ["name": "a", "by": "x", "like.y": "1", "note": nil]
    #expect(forViewing(all) == ["name": "a", "note": nil])
  }
}

struct SeenTests {
  private let project = UUID(), hall = UUID(), plan = UUID(), gone = UUID()

  private func seen(_ space: SharedProject) -> Seen? {
    Seen(space, nameless: "写真", me: "自分", name: "ゆき")
  }

  @Test func isWhatTheOtherWrote() throws {
    var space = SharedProject(
      id: "s", companion: "aoi", project: project, isMade: true, isHosted: false, isViewing: true,
      name: "結婚式")
    #expect(seen(space)?.project.name == "結婚式" && seen(space)?.items.isEmpty == true)
    var hers = Replica(me: "aoi")
    let item = KeptItem(
      text: "川辺のホール",
      filed: .init(
        project: project, kind: "式場",
        facts: [.init(name: Filed.cost, text: "380 万円", source: .said)]))
    for (name, fields) in [
      ("project", ["name": "春の結婚式", "day": "2027-05-16"]),
      ("item:\(hall)", item.shared(nameless: "写真")),
      ("item:\(gone)", item.shared(nameless: "写真")),
      ("plan:\(plan)", ["title": "下見", "starts": "2027-01-16T05:00:00Z", "item": hall.uuidString]),
      ("item:\(gone)", [Replica.gone: "1"]),
    ] as [(String, [String: String?])] {
      let word = hers.set(name, fields); space.replica.take(try #require(word))
    }
    let seen = try #require(seen(space))
    #expect(seen.project.name == "春の結婚式" && seen.project.day != nil)
    #expect(seen.items.map(\.id) == [hall] && seen.items[0].name == "川辺のホール")
    #expect(seen.items[0].filed?.facts.first?.source == .theirs)
    #expect(seen.plans.map(\.kept) == [hall] && seen.plans[0].starts != nil)
    space.isEnded = true
    #expect(self.seen(space) == nil)
  }

  @Test func isNothingOfOnesOwn() {
    var space = SharedProject(
      id: "s", companion: "aoi", project: project, isMade: true, isHosted: true, isViewing: true)
    #expect(seen(space) == nil)
    (space.isHosted, space.isViewing) = (false, nil)
    #expect(seen(space) == nil)
  }

  @Test func aNotebookGoesAcrossWithoutWhatIsThePersonsOwn() throws {
    let shop = Field(name: "店", type: .place), sum = Field(name: "合計", type: .money)
    var payer = Field(name: "払った人|だれ", type: .person)
    let book = Notebook(name: "会計", isMoney: true, fields: [shop, sum, payer])
    let entry = Entry(
      at: Date(timeIntervalSince1970: 1_798_000_000), notebook: book.id,
      values: [
        shop.id: .init(text: "みどり|スーパー", source: .written),
        sum.id: .init(text: "3130 JPY", source: .guessed),
      ], picture: "r.jpg", wordsInPicture: "カード番号", request: "つけて",
      items: [.init(id: "i1", name: "食パン", price: 3130)],
      split: [.init(name: "自分", amount: 1565), .init(name: "ゆき", amount: 1565)], project: UUID())
    let fields = entry.shared(in: book, mine: ["自分", "Me"], name: "アオイ")
    let sent = fields.values.compactMap(\.self).joined()
    for own in ["r.jpg", "カード番号", "つけて", "自分"] { #expect(!sent.contains(own)) }

    var space = SharedProject(
      id: "s", companion: "aoi", project: book.id, isMade: true, isHosted: false, isViewing: true,
      isBook: true)
    var hers = Replica(me: "aoi")
    let word = hers.set("book", book.shared); space.replica.take(try #require(word))
    let entryWord = hers.set("entry:\(entry.id)", fields);
    space.replica.take(try #require(entryWord))
    let seen = try #require(seen(space)), there = try #require(seen.book)
    #expect(there.name == "会計" && there.isMoney && there.fields == [shop, sum, payer])
    #expect(seen.entries.map(\.values) == [entry.values] && seen.entries[0].items == entry.items)
    #expect(seen.entries[0].split?.map(\.name) == ["アオイ", "自分"])
    #expect(seen.entries[0].at == entry.at && seen.entries[0].picture == nil)

    // Taken off by the person, a field goes across to nobody, and stays as it was here.
    payer.isHidden = true
    var less = book
    less.fields[2] = payer
    #expect(!less.shared.keys.contains("field.\(payer.id)"))
    #expect(!entry.shared(in: less, mine: [], name: "").keys.contains("value.\(payer.id)"))
    var mine = less
    mine.become(less.shared.compactMapValues(\.self))
    #expect(mine == less)
  }

  @Test func aPlanIsReadAsItIsWritten() throws {
    let day = Date(timeIntervalSince1970: 1_798_000_000)
    var plan = Arrival()
    plan.become(["title": "下見", "starts": day.formatted(.iso8601)], in: project, isNew: true)
    #expect(plan.starts == day && plan.at == day.addingTimeInterval(-3600) && plan.cue == .time)
    plan.become(["title": "電話", "done": "1"], in: project, isNew: false)
    #expect(plan.starts == nil && plan.answer == .yes && plan.cue == .undecided)
    plan.become(["title": "電話"], in: project, isNew: false)
    #expect(plan.answer == nil && plan.answered == nil && plan.project == project)
  }

  @Test func isShownToNobodyOnceNobodyMaySeeIt() {
    let saved = Wish()
    var wish = saved
    wish.allow("ao", .view, saved: saved)
    wish.allow("yuki", .edit, saved: saved)
    #expect(wish == Wish(.some, people: ["ao": .view, "yuki": .edit], isAll: true))
    // Only one uses it together with the person.
    wish.allow("ao", .edit, saved: saved)
    #expect(wish.people == ["ao": .edit, "yuki": .view])
    wish.allow("ao", nil, saved: saved)
    wish.allow("yuki", nil, saved: saved)
    #expect(wish == Wish())
  }

  @Test func whatWasShownOnlyFromThenOnStaysSoUntilThePersonSaysOtherwise() {
    let saved = Wish(.some, people: ["yuki": .view])
    var wish = saved
    wish.allow("ao", .view, saved: saved)
    #expect(!wish.isAll)
    // Taken off and put back before it is decided, they are still not shown what was there.
    wish.allow("ao", nil, saved: saved)
    wish.allow("yuki", nil, saved: saved)
    wish.allow("yuki", .view, saved: saved)
    #expect(wish == saved)
    wish.isAll = true
    wish.allow("ao", .edit, saved: saved)
    #expect(wish.isAll)
  }

  @Test func takenOffAndPutBackAllIsStillShown() {
    let saved = Wish(.some, people: ["yuki": .view], isAll: true)
    var wish = saved
    wish.allow("yuki", nil, saved: saved)
    wish.allow("yuki", .view, saved: saved)
    #expect(wish == saved)
  }

  @Test func whatWasForEveryoneStaysSoUntilThePersonSaysOtherwise() {
    let saved = Wish(.everyone, people: ["yuki": .edit])
    var wish = saved
    wish.allow("ken", nil, saved: saved)
    #expect(wish.range == .everyone && wish.leftOut == ["ken"])
    wish.isForLater(false, knowing: ["yuki", "ao", "ken"])
    #expect(wish == Wish(.some, people: ["yuki": .edit, "ao": .view]))
    wish.isForLater(true, knowing: ["yuki", "ao", "ken"])
    #expect(wish.range == .everyone && wish.leftOut == ["ken"])
    #expect(wish.access("someone new") == .view && wish.access("yuki") == .edit)
  }
}
