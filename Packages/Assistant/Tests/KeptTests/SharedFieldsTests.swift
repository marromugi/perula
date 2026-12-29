import Assistant
import Foundation
import Testing

@testable import Kept

struct SharedFieldsTests {
  private let wedding = UUID()

  private func hall() -> KeptItem {
    var item = KeptItem(
      link: URL(string: "https://example.com/hall"), note: "見学したい", pictures: ["a.jpg"],
      state: .found,
      finding: .init(
        kind: .place, name: "川辺のホール", summary: "庭がある", places: [], starts: nil, ends: nil,
        hours: nil),
      shops: [.init(name: "川辺のホール", station: "架空駅から約 300m", latitude: 35, longitude: 139)],
      filed: .init(project: wedding, kind: "式場"))
    item.filed?.set(Filed.cost, "380 万円から", .written)
    item.filed?.set(Filed.remark, "庭がいい", .said)
    (item.wasThere, item.went, item.wordsInPicture) = (true, .now, "写真の中の文字")
    return item
  }
  private func sent(_ item: KeptItem) -> [String: String] {
    item.shared(nameless: "写真").compactMapValues(\.self)
  }

  @Test func becomesTheSameOnTheOtherIPhone() {
    let mine = hall()
    var theirs = KeptItem(state: .found)
    theirs.become(sent(mine), in: wedding, nameless: "写真") { _ in true }
    #expect(theirs.name == "川辺のホール" && theirs.link == mine.link && theirs.note == mine.note)
    #expect(theirs.shops == mine.shops && theirs.filed?.kind == "式場")
    #expect(theirs.filed?.facts.map(\.source) == [.written, .theirs])
    #expect(sent(theirs) == sent(mine))
  }

  @Test func neverTellsOfPicturesOrOfHavingBeenThere() {
    let words = sent(hall())
    #expect(
      Set(words.keys) == [
        "name", "link", "note", "kind", "about", "summary", "shops", "fact.費用", "fact.ひとこと",
      ])
    #expect(!words.values.contains { $0.contains("a.jpg") || $0.contains("写真の中の文字") })
  }

  /// Left out, it would stay on the other iPhone.
  @Test func namesWhatIsEmpty() {
    let fields = KeptItem(text: "x").shared(nameless: "写真")
    #expect(fields.count == 12)
    #expect(fields["note"] == .some(nil) && fields["fact.費用"] == .some(nil))
    #expect(fields["shops"] == .some(nil) && fields["about"] == "other")
  }

  @Test func emptiesWhatWasRemovedThere() {
    var mine = hall(), theirs = hall()
    mine.filed?.set(Filed.cost, nil, .said)
    (mine.note, mine.shops) = (nil, [])
    theirs.become(sent(mine), in: wedding, nameless: "写真") { _ in true }
    #expect(theirs.filed?.text(Filed.cost) == nil && theirs.note == nil && theirs.shops.isEmpty)
  }

  @Test func keepsAMemoAsItsOwnWords() {
    let memo = KeptItem(
      text: "席順", state: .settled, filed: .init(project: wedding, kind: Filed.memo))
    var theirs = KeptItem(state: .found)
    theirs.become(sent(memo), in: wedding, nameless: "写真") { _ in true }
    #expect(theirs.text == "席順" && theirs.name == "席順" && theirs.state == .settled)
    #expect(theirs.finding == nil)
  }

  /// The other makes a memo of it, and only the start of the text went across.
  @Test func aMemoKeepsTheWholeText() {
    let long = String(repeating: "席順", count: 100)
    var mine = KeptItem(text: long, state: .found, filed: .init(project: wedding, kind: "式場"))
    var fields = sent(mine)
    fields["kind"] = Filed.memo
    mine.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(mine.text == long && mine.state == .settled)
    fields["name"] = "席を決める"
    mine.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(mine.text == "席を決める")
  }
  @Test func aMemoCutShortStaysShort() {
    var mine = KeptItem(
      text: String(repeating: "席順", count: 100), state: .settled,
      filed: .init(project: wedding, kind: Filed.memo))
    var fields = sent(mine)
    fields["name"] = String((mine.text ?? "").prefix(60))
    mine.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(mine.text?.count == 60)
  }

  /// What was read of a link gave it its name, and not the words it came with.
  @Test(arguments: [nil, "長い投稿の本文"]) func aMemoKeepsTheNameItWasRead(_ text: String?) {
    var mine = hall()
    mine.text = text
    let name = mine.name
    var fields = sent(mine)
    (fields["kind"], fields["summary"]) = (Filed.memo, "広い庭")
    mine.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(mine.name == name && sent(mine)["name"] == name)
  }
  @Test func aMemoMayBeCalledWhatHasNoName() {
    var theirs = KeptItem(state: .found)
    theirs.become(
      ["name": "写真", "kind": Filed.memo], in: wedding, nameless: "写真"
    ) { _ in true }
    #expect(theirs.text == "写真")
  }
  @Test func anEmptyTextIsNoName() {
    #expect(KeptItem(text: "").name == nil)
    #expect(KeptItem(link: URL(string: "https://example.com/a"), text: "").name == "example.com")
  }

  @Test func givesNoNameToWhatHasNone() {
    var picture = KeptItem(pictures: ["a.jpg"], filed: .init(project: wedding, kind: Filed.other))
    #expect(sent(picture)["name"] == "写真")
    picture.become(sent(picture), in: wedding, nameless: "写真") { _ in false }
    #expect(picture.name == nil)
  }

  @Test func startsAnewInAnotherProject() {
    var item = hall()
    let trip = UUID()
    item.become(["name": "海の宿", "kind": "宿"], in: trip, nameless: "写真") { _ in true }
    #expect(item.filed == Filed(project: trip, kind: "宿") && item.name == "海の宿")
  }

  @Test func losesTheKindThatWasRemovedThere() {
    var item = hall()
    item.become(["name": "a"], in: wedding, nameless: "写真") { _ in true }
    #expect(item.filed?.kind == nil)
  }

  @Test(
    arguments: [
      (["name": "a", "about": "event"], SharedFinding.Kind.event, nil),
      (["name": "a", "summary": "s"], .other, "s"),
      (["name": "b"], .other, nil),
    ] as [([String: String], SharedFinding.Kind, String?)])
  func takesWhatWasFoundThere(
    _ fields: [String: String], _ kind: SharedFinding.Kind, _ summary: String?
  ) {
    var item = KeptItem(text: "a")
    item.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(item.finding?.kind == kind && item.finding?.summary == summary)
  }

  @Test func aMemoHasItsNameInItsTextAlone() {
    var item = KeptItem()
    let fields = ["name": "a", "kind": Filed.memo, "summary": "s"]
    item.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(item.text == "a" && item.finding?.summary == "s" && item.finding?.name == nil)
  }

  @Test func keepsWhatTheFieldsDoNotTell() {
    var item = KeptItem(
      finding: .init(
        kind: .other, name: "a", summary: nil, places: [.named("店", nil)], starts: "2026-12-24",
        ends: "2026-12-25", hours: "10-18"))
    var renamed = item.finding
    renamed?.name = "b"
    item.become(["name": "b"], in: wedding, nameless: "写真") { _ in true }
    #expect(item.finding == renamed)
  }

  @Test func whoSaidAFactIsToldApart() {
    var item = hall()
    let fields = [
      "name": "x", "fact.費用": "said|10 円", "fact.場所": "いつもの|駅", "fact.人数": "written|5|6",
    ]
    item.become(fields, in: wedding, nameless: "写真") { $0 != "fact.費用" }
    #expect(item.filed?.facts.map(\.source) == [.said, .written, .guessed])
    #expect(item.filed?.text(Filed.people) == "5|6")
  }

  @Test(arguments: ["said|", "said| ", "|", ""]) func aFactWithoutTextIsNone(_ word: String) {
    var item = hall()
    item.become(["name": "x", "fact.費用": word], in: wedding, nameless: "写真") { _ in true }
    #expect(item.filed?.text(Filed.cost) == nil)
  }
  @Test func aFactWithoutASourceIsAGuess() {
    var item = hall()
    item.become(["name": "x", "fact.費用": "10 円"], in: wedding, nameless: "写真") { _ in true }
    #expect(item.filed?.facts == [.init(name: Filed.cost, text: "10 円", source: .guessed)])
  }

  @Test(arguments: [nil, "", "  "]) func withoutANameItKeepsItsOwn(_ name: String?) {
    var item = hall()
    var fields = ["about": "event"]
    fields["name"] = name
    item.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(item.name == "川辺のホール" && item.finding?.kind == .event)
    var new = KeptItem(state: .found)
    new.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(new.name == nil && new.finding?.kind == .event)
    var memo = KeptItem(text: "長いメモ", filed: .init(project: wedding, kind: Filed.memo))
    memo.state = .waiting
    fields["kind"] = Filed.memo
    memo.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(memo.text == "長いメモ" && memo.state == .settled)
    for text in [nil, "", " "] {
      var made = hall()
      made.text = text
      made.become(fields, in: wedding, nameless: "写真") { _ in true }
      #expect(made.name == "川辺のホール")
    }
    var post = hall()
    post.text = "長い投稿の本文"
    post.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(post.text == "川辺のホール")
    var long = KeptItem(text: String(repeating: "長い本文", count: 30))
    long.become(fields, in: wedding, nameless: "写真") { _ in true }
    #expect(long.text?.count == 60)
  }

  @Test func aNameTheOtherGivesInPlaceOfABlankOneIsKept() {
    var item = KeptItem(text: "本文")
    item.finding = .init(
      kind: .other, name: "", summary: nil, places: [], starts: nil, ends: nil, hours: nil)
    item.become(["name": "本文"], in: wedding, nameless: "写真") { _ in true }
    #expect(item.shared(nameless: "写真")["name"] == "本文")
  }

  @Test func anEmptyTextHidesNoNameFromTheOthers() {
    var item = KeptItem(text: "", preview: .init(title: "川辺のホール", words: nil))
    #expect(item.shared(nameless: "写真")["name"] == "川辺のホール")
    item.become(["summary": "別"], in: wedding, nameless: "写真") { _ in true }
    #expect(item.name == "川辺のホール")
  }

  /// Whatever the other sends without a name, they are told nothing they were not shown.
  @Test(arguments: [nil, "", " "], [nil, "event", "place"]) func aBlankNameGivesNothingAway(
    name: String?, about: String?
  ) {
    let hidden = "だれにも見せていない本文"
    var shop = KeptItem(text: hidden)
    shop.shops = [.init(name: "店")]
    var place = KeptItem(text: hidden)
    place.finding = .init(
      kind: .place, name: nil, summary: "店", places: [], starts: nil, ends: nil, hours: nil)
    var blank = KeptItem(text: hidden)
    blank.finding = .init(
      kind: .other, name: "", summary: nil, places: [], starts: nil, ends: nil, hours: nil)
    var (blankShop, blankPlace) = (shop, place)
    blankShop.shops = [.init(name: "")]
    blankPlace.finding = .init(
      kind: .place, name: nil, summary: "", places: [], starts: nil, ends: nil, hours: nil)
    for var item in [shop, place, blank, blankShop, blankPlace] {
      let told = item.shared(nameless: "写真")["name"]
      #expect(told == (item == shop || item == place ? "店" : "写真"))
      for kind in [nil, Filed.memo, nil] {
        var fields = ["name": name, "about": about, "kind": kind].compactMapValues(\.self)
        fields["summary"] = kind.map { _ in "別" }
        item.become(fields, in: wedding, nameless: "写真") { _ in true }
        #expect(item.shared(nameless: "写真")["name"] == told)
      }
    }
  }

  @Test func plansTellOnlyWhatBothNeed() {
    let starts = Date(timeIntervalSince1970: 1_797_908_400)
    var plan = Arrival(
      title: "下見", place: "home", at: .now, event: "e1", starts: starts, answer: .yes,
      kept: wedding)
    #expect(
      plan.shared == [
        "title": "下見", "starts": "2026-12-22T03:00:00Z", "item": wedding.uuidString, "done": nil,
        "link": nil,
      ])
    plan.starts = nil
    #expect(plan.shared["done"] == "1" && plan.shared["starts"] == .some(nil))
    plan.answer = .no
    #expect(plan.shared["done"] == .some(nil))
  }
}

struct KeptRulesTests {
  @Test func factsStayInOneOrder() {
    var filed = Filed(project: UUID())
    filed.set(Filed.place, "駅", .looked)
    filed.set("ほか", "x", .said)
    filed.set(Filed.cost, " 10 円\n", .written)
    filed.set(Filed.cost, "20 円", .said)
    filed.set(Filed.people, "  ", .said)
    #expect(filed.facts.map(\.name) == [Filed.cost, Filed.place, "ほか"])
    #expect(filed.text(Filed.cost) == "20 円")
    filed.set(Filed.cost, nil, .said)
    #expect(filed.text(Filed.cost) == nil)
  }

  /// The server and the other iPhone know these words.
  @Test func theWordsThatAreWrittenDownStayAsTheyAre() {
    #expect(Filed.names == ["費用", "人数", "日時", "場所", "ひとこと"])
    #expect(Filed.other == "そのほか" && Filed.memo == "メモ")
  }

  @Test(arguments: [
    ("2026-12-24", false), ("2026-12-24T18:05", true),
  ]) func readsADay(_ said: String, _ hasTime: Bool) throws {
    let day = try #require(KeptItem.day(said))
    let parts = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: day.date)
    #expect(day.hasTime == hasTime && parts.month == 12 && parts.day == 24)
    #expect(parts.hour == (hasTime ? 18 : 0) && parts.minute == (hasTime ? 5 : 0))
  }
  @Test(arguments: [
    "明日", "2026-02-30", "2026-13-01", "2026-12-24T25:00", "2026-12-24T18:60", "２０２６-12-24",
  ])
  func readsNoOtherDay(_ said: String) {
    #expect(KeptItem.day(said) == nil && KeptItem.day(nil) == nil)
  }
  @Test func writesADayAsItIsRead() throws {
    let day = try #require(KeptItem.day("2026-02-03")).date
    #expect(KeptItem.written(day) == "2026-02-03")
    // 2026-02-03T00:00Z is at most 14 hours away, wherever this runs.
    #expect(abs(day.timeIntervalSince1970 - 1_770_076_800) <= 14 * 3600)
  }

  @Test func daysAreWrittenInOneCalendar() {
    #expect(KeptItem.calendar.identifier == .gregorian)
    // `Calendar.current` is another one even where the iPhone shows this calendar.
    #expect(KeptItem.calendar == Calendar(identifier: .gregorian))
  }
  /// What is stored or sent must not follow the settings of the iPhone that writes it.
  @Test func nothingStoredFollowsTheSettings() throws {
    let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    for name in ["Kept", "Together"] {
      let folder = package.appending(path: "Sources/\(name)/Storage")
      let files = try FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil
      ).filter { $0.pathExtension == "swift" }
      #expect(!files.isEmpty)
      for file in files {
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(
          !text.contains(/\.(current|autoupdatingCurrent)(?![A-Za-z])/),
          "\(file.lastPathComponent)")
      }
    }
  }

  @Test func aPictureIsItsOwnUnlessItCameWithALink() {
    let link = URL(string: "https://example.com")
    #expect(KeptItem(pictures: ["a.jpg"]).hasOwnPicture && !KeptItem().hasOwnPicture)
    var linked = KeptItem(link: link, pictures: ["a.jpg"])
    #expect(!linked.hasOwnPicture)
    linked.isPictured = true
    #expect(linked.hasOwnPicture)
    var plain = KeptItem(pictures: ["a.jpg"])
    plain.isPictured = false
    #expect(!plain.hasOwnPicture)
  }

  @Test func aMemoIsCalledByAllItsWords() {
    let long = String(repeating: "a", count: 61)
    let memo = KeptItem(text: long, filed: .init(project: UUID(), kind: Filed.memo))
    #expect(memo.name == long)
  }
  @Test func severalShopsGiveNoName() {
    #expect(KeptItem(shops: [.init(name: "a"), .init(name: "b")]).name == nil)
  }
  @Test func whatIsBlankIsNoName() {
    let link = URL(string: "https://example.com/a"), blank = " \n\u{3000}"
    #expect(KeptItem(link: link, text: blank).name == "example.com")
    #expect(KeptItem(link: link, preview: .init(title: "題", words: "")).name == "題")
    #expect(KeptItem(link: link, preview: .init(title: blank, words: blank)).name == "example.com")
    #expect(KeptItem(text: "文", shops: [.init(name: blank)]).name == "文")
    let nameless = SharedFinding(
      kind: .place, name: "", summary: "", places: [], starts: nil, ends: nil, hours: nil)
    #expect(KeptItem(text: "文", finding: nameless).name == "文")
    #expect(KeptItem(text: blank, filed: .init(project: UUID(), kind: Filed.memo)).name == nil)
  }
  @Test func aSummaryIsTheNameOfAPlaceBeforeItsTextIs() {
    func found(_ kind: SharedFinding.Kind) -> SharedFinding {
      .init(
        kind: kind, name: nil, summary: "s", places: [], starts: nil, ends: nil, hours: nil)
    }
    #expect(KeptItem(text: "t", finding: found(.place)).name == "s")
    #expect(KeptItem(text: "t", finding: found(.other)).name == "t")
    #expect(KeptItem(preview: .init(title: "t"), finding: found(.other)).name == "s")
  }

  @Test func takesANameFromWhatItHas() {
    #expect(KeptItem(link: URL(string: "https://example.com/a")).name == "example.com")
    #expect(KeptItem(link: URL(string: "https://example.com/a"), note: "n").name == "n")
    #expect(KeptItem(shops: [.init(name: "店")]).name == "店")
    #expect(KeptItem(text: String(repeating: "あ", count: 80)).name?.count == 60)
    #expect(KeptItem(preview: .init(title: "題", words: "説明")).name == "説明")
    let long = PagePreview(words: String(repeating: "あ", count: 80))
    #expect(KeptItem(preview: long).name?.count == 60)
  }
}

struct StaysTests {
  private let start = Date(timeIntervalSinceReferenceDate: 788_000_000)
  private let park = Position(latitude: 35, longitude: 139)
  private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
  private func visit(
    _ from: Double?, _ to: Double?, north metres: Double = 0, accuracy: Double = 20
  ) -> Visit {
    Visit(
      position: .init(latitude: 35 + metres / 111_195, longitude: 139), accuracy: accuracy,
      from: from.map(at), to: to.map(at))
  }
  private func heard(_ visits: Visit...) -> Stays {
    visits.reduce(into: Stays()) { $0.hear($1) }
  }

  @Test func measuresAlongTheGround() {
    #expect(abs(park.distance(to: .init(latitude: 36, longitude: 139)) - 111_195) < 10)
    #expect(abs(park.distance(to: .init(latitude: 35, longitude: 140)) - 91_085) < 10)
    #expect(park.distance(to: park) == 0)
  }
  @Test func endsTheStayThatBegan() {
    let stays = heard(visit(0, nil), visit(0, 60))
    #expect(stays.all.count == 1 && stays.all[0].to == at(60))
    #expect(heard(visit(0, nil), visit(nil, 60)).all.map(\.to) == [at(60)])
    #expect(heard(visit(nil, nil)).all.isEmpty)
  }
  @Test func aVisitToldAgainHalfAMinuteOffIsTheSame() {
    #expect(heard(visit(1, 60), visit(0.5, 61)).all.map(\.to) == [at(61)])
    let two = heard(visit(0, 60), visit(70, 130), visit(69.5, 200))
    #expect(two.all.map(\.to) == [at(60), at(200)])
  }
  @Test func anArrivalToldLateOpensNothing() {
    #expect(heard(visit(0, 60), visit(0, nil)).all.map(\.to) == [at(60)])
  }
  @Test func anEarlierStopToldLateIsAnother() {
    #expect(heard(visit(100, nil), visit(0, 50)).all.map(\.to) == [at(50), nil])
    #expect(heard(visit(100, 160), visit(0, 50)).all.map(\.to) == [at(50), at(160)])
    let elsewhere = heard(visit(100, nil), visit(0, 50, north: 500))
    #expect(elsewhere.all.map(\.to) == [at(50), nil])
  }
  @Test func anEndAloneEndsOnlyWhatWasOpenBefore() {
    #expect(heard(visit(0, 60), visit(nil, 200)).all.map(\.to) == [at(60), at(200)])
    #expect(heard(visit(100, nil), visit(nil, 50)).all.map(\.to) == [at(50), nil])
  }
  @Test(arguments: [(150, 80, 80, 1), (150, 10, 90, 1), (300, 500, 500, 2)])
  func theWorsePositionWidensTheSamePlaceUpToAPoint(
    metres: Double, first: Double, second: Double, stays: Int
  ) {
    let all = heard(visit(0, nil, accuracy: first), visit(0, 60, north: metres, accuracy: second))
    #expect(all.all.count == stays)
  }
  @Test func aShortAbsenceIsNoLeaving() {
    #expect(heard(visit(0, 60), visit(65, nil)).all.map(\.to) == [nil])
    #expect(heard(visit(0, 60), visit(70, nil)).all.count == 2)
  }
  @Test func keepsStaysInTheOrderTheyBegan() {
    let stays = heard(visit(200, 260), visit(0, 60, north: 500), visit(100, 150, north: 900))
    #expect(stays.all.map(\.from) == [at(0), at(100), at(200)])
    #expect(heard(visit(60, nil), visit(60, 30)).all.map(\.to) == [at(60)])
  }
  @Test func beingElsewhereEndsTheLast() {
    let stays = heard(visit(0, nil), visit(90, nil, north: 500))
    #expect(stays.all.map(\.to) == [at(90), nil])
    #expect(heard(visit(0, nil), visit(90, nil, north: 90)).all.count == 1)
    #expect(heard(visit(0, nil), visit(90, nil, north: 125)).all.count == 2)
  }
  @Test func takesTheSurerPosition() {
    let stays = heard(visit(0, nil, accuracy: 60), visit(0, 60, north: 30, accuracy: 10))
    #expect(stays.all[0].accuracy == 10 && stays.all[0].latitude > 35)
  }
  @Test func whatWasDeletedStaysAway() {
    var stays = heard(visit(0, nil))
    stays.remove(Set(stays.all.map(\.id)), now: at(10))
    stays.hear(visit(0, 60))
    stays.hear(visit(0.5, 60))
    #expect(stays.all.isEmpty && stays.gone == [at(0)])
    stays.remove([], now: at(6.5 * 24 * 60))
    #expect(stays.gone == [at(0)])
    stays.remove([], now: at(8 * 24 * 60))
    #expect(stays.gone.isEmpty)
    var two = heard(visit(0, 60), visit(200, 260))
    two.remove([two.all[0].id], now: at(300))
    two.remove(Set(two.all.map(\.id)), now: at(300))
    #expect(two.gone == [at(0), at(200)])
  }
  @Test func findsTheDaysStaysAndTheirNames() {
    var stays = heard(visit(0, 60), visit(200, nil))
    stays.change(stays.all[0].id) { $0.name = "公園" }
    #expect(stays.called(near: stays.all[1]) == "公園")
    let early = DateInterval(start: at(-60), end: at(100))
    #expect(stays.on(early, now: at(300)).count == 1)
    #expect(stays.on(.init(start: at(100), end: at(400)), now: at(300)).count == 1)
    #expect(stays.on(.init(start: at(100), end: at(200)), now: at(300)).isEmpty)
  }
  @Test func aPlaceIsCalledWhatItWasLastCalledThere() {
    var stays = heard(visit(0, 60), visit(200, 260), visit(300, 360, north: 500))
    stays.change(stays.all[0].id) { $0.name = "a" }
    stays.change(stays.all[1].id) { $0.name = "b" }
    #expect(stays.called(near: stays.all[0]) == "b")
    #expect(stays.called(near: stays.all[2]) == nil)
  }
}
