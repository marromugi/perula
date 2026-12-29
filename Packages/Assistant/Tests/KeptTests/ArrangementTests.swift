import Assistant
import Cards
import Foundation
import Testing

@testable import Kept

struct ArrangementTests {
  private let noon = Date(timeIntervalSince1970: 1_800_000_000), shop = UUID(), other = UUID(),
    id = UUID()
  private let page = URL(string: "https://example.com/a")
  private var lunch: Arrival {
    Arrival(
      id: id, title: "ご飯", at: noon.addingTimeInterval(-1800), event: "e", starts: noon, kept: other
    )
  }
  private func read(_ json: String) throws -> CardEdits.Edit {
    try JSONDecoder().decode(CardEdits.Edit.self, from: Data(json.utf8))
  }
  private func after(_ new: CardEdits.Arrangement, _ old: Arrival? = nil) -> Arrival {
    var one = old ?? lunch
    one.take(new)
    return one
  }

  @Test func readsWhatAScriptDid() throws {
    let at = try #require(KeptItem.day("2027-01-16T12:00")).date
    #expect(
      try read(
        #"{"does":"change","kind":"予定","id":"A","name":"x","at":"2027-01-16T12:00","about":"B","link":"https://example.com/a"}"#
      ) == .arrange(.init(id: "A", name: "x", starts: at, about: "B", link: page)))
    #expect(
      try read(#"{"does":"change","kind":"やること","id":"A","about":null,"link":null}"#)
        == .arrange(.init(id: "A", about: .some(nil), link: .some(nil))))
    #expect(
      try read(#"{"does":"change","kind":"予定","id":"A","name":"x"}"#)
        == .arrange(.init(id: "A", name: "x")))
    #expect(
      try read(#"{"does":"remove","kind":"予定","id":"A"}"#)
        == .arrange(.init(id: "A", isRemoved: true)))
    #expect(
      try read(#"{"does":"add","id":"n","kind":"やること","name":"x","link":"https://example.com/a"}"#)
        == .add(.init(id: "n", name: "x", link: page)))
  }
  @Test(arguments: [
    #"{"does":"change","kind":"予定","id":"A","at":"2027-01-16"}"#,
    #"{"does":"change","kind":"予定","id":"A","at":null}"#,
    #"{"does":"change","kind":"予定","id":"A","link":"javascript:alert(1)"}"#,
    #"{"does":"add","id":"n","name":"x"}"#,
  ])
  func refusesWhatItDoesNotKnow(_ json: String) {
    #expect(throws: DecodingError.self) { try read(json) }
  }
  @Test func opensOnlyPagesOnTheWeb() {
    #expect(Arrival.page("https://example.com/a") == page && Arrival.page("HTTP://a.jp") != nil)
    for words in ["", "example.com", "tel:110", "file:///etc", "https://", "shortcuts://x"] {
      #expect(Arrival.page(words) == nil, "\(words)")
    }
  }

  @Test func gathersWhatIsDoneToOne() {
    var edits = CardEdits()
    #expect(edits.isEmpty)
    edits.take([
      .arrange(.init(id: "A", name: "x", about: .some(nil))), .arrange(.init(id: "B", name: "b")),
      .arrange(.init(id: "A", starts: noon, link: page)),
    ])
    #expect(!edits.isEmpty)
    #expect(
      edits.arrangements == [
        .init(id: "A", name: "x", starts: noon, about: .some(nil), link: page),
        .init(id: "B", name: "b"),
      ])
    edits.take([.arrange(.init(id: "A", isRemoved: true)), .arrange(.init(id: "A", name: "y"))])
    #expect(edits.arrangements.first?.isRemoved == true && edits.arrangements.first?.name == "y")
  }

  @Test func changesOnlyWhatIsSaid() {
    var wanted = lunch
    wanted.title = "昼"
    #expect(after(.init(id: "", name: "昼")) == wanted)
    wanted = lunch
    (wanted.kept, wanted.link) = (shop, page)
    #expect(after(.init(id: "", about: shop.uuidString, link: page)) == wanted)
    #expect(after(.init(id: "", about: .some(nil), link: .some(nil)), wanted).kept == nil)
    #expect(after(.init(id: "", about: .some(nil), link: .some(nil)), wanted).link == nil)
  }
  @Test func isToldOfAsLongBeforeAsItWas() {
    let later = noon.addingTimeInterval(86400)
    let moved = after(.init(id: "", starts: later))
    #expect(moved.starts == later && moved.at == later.addingTimeInterval(-1800))
    // Put off until after it began, it is told of as it begins.
    var late = lunch
    late.at = noon.addingTimeInterval(600)
    #expect(after(.init(id: "", starts: later), late).at == later)
    late.at = nil
    #expect(after(.init(id: "", starts: later), late).at == later.addingTimeInterval(-3600))
    late.at = noon.addingTimeInterval(600)
    #expect(after(.init(id: "", starts: noon), late) == late)
  }

  @Test func givesBackOnlyWhatNoOneChangedSince() {
    let new = CardEdits.Arrangement(
      id: "", name: "昼", starts: noon.addingTimeInterval(3600), about: shop.uuidString, link: page)
    let wrote = after(new)
    var one = wrote
    one.giveBack(new, from: lunch, wrote: wrote)
    #expect(one == lunch)

    one = wrote
    one.title = "本人の名前"
    (one.starts, one.at) = (noon.addingTimeInterval(7200), noon)
    (one.kept, one.link) = (nil, nil)
    let touched = one
    one.giveBack(new, from: lunch, wrote: wrote)
    #expect(one == touched)

    // Put off by the person: as long before as they have it by now.
    one = wrote
    one.at = wrote.starts?.addingTimeInterval(-600)
    one.giveBack(new, from: lunch, wrote: wrote)
    #expect(one.starts == noon && one.at == noon.addingTimeInterval(-600))

    let named = CardEdits.Arrangement(id: "", name: "昼")
    one = after(named)
    one.kept = nil
    one.giveBack(named, from: lunch, wrote: after(named))
    #expect(one.title == "ご飯" && one.kept == nil)
  }

  @Test func showsWhatItComesTo() {
    let names = { [shop, other] (id: UUID) in [shop: "そば処", other: "麺処"][id] }
    let when = { (date: Date) in Worth.words(KeptItem.moment(date, in: .current)) }
    let later = noon.addingTimeInterval(3600)
    let new = CardEdits.Arrangement(
      id: "A", name: "昼", starts: later, about: shop.uuidString, link: page)
    #expect(
      lunch.rows(new, names) == [
        .init(card: "A", name: "ご飯", what: "名前", was: .words("ご飯"), now: .words("昼")),
        .init(card: "A", name: "ご飯", what: "始まる時", was: when(noon), now: when(later)),
        .init(card: "A", name: "ご飯", what: "について", was: .words("麺処"), now: .words("そば処")),
        .init(card: "A", name: "ご飯", what: "リンク", now: .words("https://example.com/a")),
      ])
    #expect(lunch.rows(.init(id: "A", name: "ご飯", starts: noon), names).isEmpty)
    let gone = lunch.rows(.init(id: "A", isRemoved: true, name: "x"), names)
    #expect(gone == [.init(card: "A", name: "ご飯", what: "消す", was: when(noon))])
    #expect(
      Block.changes(.init(rows: gone, state: .asked)).told
        == "[カードの変更(本人の返事を待っている。まだ変えていない): 「ご飯」を消す]")
  }

  @Test func asksBeforeAPlanIsChangedAndBeforeAnythingIsTakenAway() {
    let trip = UUID()
    let edits = { (new: CardEdits.Arrangement) in
      var edits = CardEdits()
      edits.take([.arrange(new)])
      return edits
    }
    let named = edits(.init(id: "A", name: "x")), gone = edits(.init(id: "A", isRemoved: true))
    #expect(!named.needsWord(seenIn: [], isPlan: { _ in false }))
    #expect(named.needsWord(seenIn: [], isPlan: { $0 == "A" }))
    #expect(gone.needsWord(seenIn: [], isPlan: { _ in false }))
    #expect(edits(.init(id: "A", starts: noon)).needsWord(seenIn: [], isPlan: { _ in false }))
    #expect(
      named.seenIn(homeOf: { _ in trip }, isHidden: { _ in false }, isSeen: { _ in true }) == [trip]
    )
    #expect(
      named.seenIn(homeOf: { _ in trip }, isHidden: { _ in true }, isSeen: { _ in true }).isEmpty)
  }

  @Test func theOthersGetItsLinkOnlyWhenItIsAPage() {
    var plan = lunch
    plan.link = page
    #expect(plan.shared["link"] == "https://example.com/a")
    var theirs = Arrival()
    theirs.become(["title": "x", "link": "https://example.com/a"], in: shop, isNew: true)
    #expect(theirs.link == page)
    theirs.become(["title": "x", "link": "tel:110"], in: shop, isNew: false)
    #expect(theirs.link == nil)
  }
  @Test func aThingFromTheOthersHasNoLinkThatIsNotAPage() {
    for (words, isKept) in [("https://example.com/a", true), ("tel:110", false)] {
      var theirs = KeptItem(text: "")
      theirs.become(["name": "x", "link": words], in: shop, nameless: "写真") { _ in true }
      #expect((theirs.link != nil) == isKept)
    }
  }
}
