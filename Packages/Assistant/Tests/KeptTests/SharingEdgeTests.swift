import Assistant
import Foundation
import Testing
import Together
@testable import Kept

/// What only one line each decides about sharing.
struct SharingEdgeTests {
  private let p = UUID(), q = UUID(), a = UUID(), b = UUID()
  private var f = TogetherFile(companions: [
    Companion(id: "y", name: "Y"), Companion(id: "o", name: "O"),
  ])
  @discardableResult private mutating func pub(_ w: Wish, _ t: Set<UUID> = []) -> [String:
    SealingKey]
  { f.publish(p, called: "W", isBook: false, to: w, things: t) }
  private mutating func newcomer() {
    f.companions.append(Companion(id: "h", name: "H")); f.showsNext = [p];
    _ = f.welcome("h") { _ in ("W", false) }
  }
  private func sees(_ t: UUID, _ c: String) -> Bool { f.seers(of: t, in: p).contains(c) }
  private func offer(_ s: String, view: Bool = false, _ id: UUID? = nil) -> Companion.Offer {
    .init(space: s, key: SealingKey(), project: id ?? p, name: "W", isViewing: view ? true : nil)
  }
  private func space(host: Bool = true, view: Bool? = nil, book: Bool? = nil, id: UUID? = nil)
    -> SharedProject
  {
    .init(
      id: "s", companion: "y", project: id ?? p, isMade: true, isHosted: host, isViewing: view,
      isBook: book, name: "old")
  }

  @Test mutating func everyoneIsMeantBeforeAnyoneIsMet() {
    f.companions = []; pub(Wish(.everyone)); #expect(f.wish(p).range == .everyone)
  }
  @Test mutating func allIsMeantBeforeAnyoneIsMet() {
    f.companions = []; pub(Wish(.everyone, isAll: true)); #expect(f.wish(p).isAll)
  }
  @Test mutating func fromNowOnWhatWasThereIsKeptFromSomeoneNew() {
    pub(Wish(.everyone, isAll: true), [a]); pub(Wish(.everyone), [a]); newcomer();
    #expect(!sees(a, "h"))
  }
  @Test mutating func anOfferFromSomeoneElseReachesNothing() {
    f.join(offer("s"), from: "o", here: nil); f.end("s");
    #expect(f.join(offer("t"), from: "y", here: []) == nil)
  }
  @Test mutating func havingSeenItGivesNoWayInToEditIt() {
    f.join(offer("s", view: true), from: "y", here: []);
    #expect(f.join(offer("t"), from: "y", here: []) == nil)
  }
  @Test mutating func anotherProjectGivesNoWayIn() {
    f.join(offer("s", view: false, q), from: "y", here: nil);
    #expect(f.join(offer("t"), from: "y", here: []) == nil)
  }
  @Test mutating func declinedTwiceItIsLeftOnce() {
    f.join(offer("t"), from: "y", here: []); f.join(offer("t"), from: "y", here: []);
    #expect(f.leaving == ["t"])
  }
  @Test mutating func takenUpFromThemItIsNoLongerShownToThem() {
    f.join(offer("s"), from: "y", here: nil); f.end("s"); pub(Wish(.some, people: ["y": .edit]));
    f.join(offer("t"), from: "y", here: []); #expect(f.shown(p).map(\.id) == ["t"])
  }
  @Test mutating func takenUpFromSomeoneItIsNotForEveryone() {
    pub(Wish(.everyone)); f.join(offer("t"), from: "y", here: nil); #expect(!f.audience(p).isForAll)
  }
  @Test mutating func shownAgainAThingIsAmongAll() {
    f.hide(a, true, in: p); f.hide(a, false, in: p);
    pub(Wish(.some, people: ["y": .view], isAll: true), [a]); #expect(sees(a, "y"))
  }
  @Test mutating func hiddenAgainAThingIsKeptFromSomeoneNew() {
    pub(Wish(.everyone)); f.hide(a, true, in: p); let was = f.before(p); f.hide(a, false, in: p);
    newcomer(); f.goBack(to: was, of: a, in: p); #expect(!sees(a, "h"))
  }
  @Test func whatIsStillReadIsNotCounted() {
    var s = space(); let i = KeptItem(state: .waiting, filed: .init(project: p, kind: "式場"));
    let o = Outgoing(Project(id: p, name: "W"), [i], [], to: s, isForAgent: false, nameless: "");
    o.tell(&s, others: []); #expect(o.count == 0)
  }
  @Test func whatTheyPutInStaysTheirs() throws {
    var s = space(), h = Replica(me: "y");
    let i = KeptItem(state: .found, filed: .init(project: p, kind: "式場"));
    let c = h.set("item:\(i.id)", ["by": "y"]); _ = s.take(try #require(c))
    Outgoing(Project(id: p, name: "W"), [i], [], to: s, isForAgent: false, nameless: "").tell(
      &s, others: []);
    #expect(s.theirs == [i.id])
  }
  @Test func aGuestMayRenameIt() throws {
    var s = space(host: false), h = Replica(me: "y"); let c = h.set("project", ["name": "W"]);
    _ = s.take(try #require(c))
    Outgoing(Project(id: p, name: "New"), [], [], to: s, isForAgent: false, nameless: "").tell(
      &s, others: []);
    #expect(s.replica.text("project", "name") == "New")
  }
  @Test func toldTwiceABookIsSentOnce() {
    let x = Field(name: "x", type: .place);
    let n = Notebook(name: "n", isMoney: false, fields: [x]); var s = space(book: true, id: n.id);
    let o = Outgoing(n, [], to: s, mine: [], name: ""); o.tell(&s, others: []);
    o.tell(&s, others: []); #expect(s.outbox.count == 1)
  }
  @Test func aFieldTheGuestNoLongerHasIsGone() throws {
    let x = Field(name: "x", type: .place);
    let n = Notebook(name: "n", isMoney: false, fields: [x]);
    var s = space(host: false, book: true, id: n.id), h = Replica(me: "y");
    let c = h.set("book", n.shared); _ = s.take(try #require(c)); var less = n; less.fields = []
    Outgoing(less, [], to: s, mine: [], name: "").tell(&s, others: []);
    #expect(s.replica.text("book", "field.\(x.id)") == nil)
  }
  @Test func aFieldTheOwnerPutsAwayIsGoneForTheOther() {
    var n = Notebook(name: "n", isMoney: false, fields: [Field(name: "x", type: .place)]);
    let k = "field.\(n.fields[0].id)"; var s = space(book: true, id: n.id);
    Outgoing(n, [], to: s, mine: [], name: "").tell(&s, others: []); n.fields[0].isHidden = true;
    Outgoing(n, [], to: s, mine: [], name: "").tell(&s, others: []);
    #expect(s.replica.text("book", k) == nil)
  }
  @Test func unsayingLeavesALaterWord() throws {
    var m = Replica(me: "a"), h = Replica(me: "y"); let mine = m.set("i", ["n": "1"]);
    _ = h.set("i", ["z": "0"]); let c = h.set("i", ["n": "2"]); m.take(try #require(c));
    m.unsay(try #require(mine)); #expect(m.text("i", "n") == "2")
  }
  @Test func unsaidNoEarlierWordTakesItsPlace() throws {
    var m = Replica(me: "z"), h = Replica(me: "y"); let mine = m.set("i", ["n": "1"]);
    let c = h.set("i", ["n": "2"]); m.unsay(try #require(mine)); m.take(try #require(c));
    #expect(m.text("i", "n") == nil)
  }
  @Test func fieldsKeepTheirPlaceAmongHiddenOnes() {
    var x = Field(name: "x", type: .place); x.isHidden = true;
    let y = Field(name: "y", type: .place);
    #expect(
      Notebook(name: "n", isMoney: false, fields: [x, y]).shared["field.\(y.id)"]??.hasPrefix("1|")
        == true)
  }
  @Test func fieldsInOnePlaceComeInOneOrder() {
    for _ in 0..<20 {
      let ids = [UUID(), UUID(), UUID()]; var n = Notebook(name: "n", isMoney: false, fields: []);
      n.become(
        Dictionary(
          uniqueKeysWithValues: ids.map { ("field.\($0)", "0|\(FieldType.place.rawValue)|x") }));
      #expect(n.fields.map(\.id.uuidString) == ids.map(\.uuidString).sorted())
    }
  }
  @Test func aFieldTheOtherDroppedIsGone() {
    var n = Notebook(name: "n", isMoney: false, fields: [Field(name: "x", type: .place)]);
    n.become([:]); #expect(n.fields.isEmpty)
  }
  @Test func anEmptyValueIsToldAsEmpty() {
    let x = Field(name: "x", type: .place);
    let n = Notebook(name: "n", isMoney: false, fields: [x]);
    #expect(Entry(notebook: n.id).shared(in: n, mine: [], name: "")["value.\(x.id)"] == .some(nil))
  }
  @Test func aHiddenFieldKeepsItsValue() {
    var x = Field(name: "x", type: .place); x.isHidden = true;
    let n = Notebook(name: "n", isMoney: false, fields: [x]);
    var e = Entry(notebook: n.id, values: [x.id: .init(text: "t", source: .written)]);
    e.become([:], in: n, me: "", name: ""); #expect(e.values[x.id]?.text == "t")
  }
  @Test func aDoneDayIsNotAskedAboutAgain() {
    let d = Date(timeIntervalSince1970: 1_577_836_800); var r = Arrival(starts: d, answer: .yes);
    r.become(["starts": d.formatted(.iso8601)], in: p, isNew: false); #expect(r.answer == .yes)
  }
  @Test func aBookShowsItsNewName() throws {
    var s = space(host: false, view: true, book: true), h = Replica(me: "y");
    let c = h.set("book", ["name": "new"]); _ = s.take(try #require(c));
    #expect(Seen(s, nameless: "", me: "", name: "")?.project.name == "new")
  }
  @Test func anUndatedPlanShowsItsTime() throws {
    var s = space(host: false, view: true), h = Replica(me: "y");
    let c = h.set("plan:\(a)", ["title": "t", "at": "2020-01-01T00:00:00Z"]);
    _ = s.take(try #require(c));
    #expect(Seen(s, nameless: "", me: "", name: "")?.plans.first?.at != nil)
  }
  @Test func aThingStaysInItsPlaceWhenItIsChanged() throws {
    var s = space(host: false, view: true), h = Replica(me: "y");
    for (i, k) in [(a, "name"), (b, "name"), (a, "note")] {
      let c = h.set("item:\(i)", [k: "n"]); _ = s.take(try #require(c))
    }; #expect(Seen(s, nameless: "", me: "", name: "")?.items.map(\.id) == [b, a])
  }
  @Test func claudeIsToldNobodysName() {
    #expect(
      SplitTool.asked(title: "zz", decide: "d")
        == SplitTool.plain(title: "zz", notes: [], decide: "d"))
  }
  @Test func aSplitWaitsUntilEachIsChosen() {
    #expect(SplitTool.plain(title: "", notes: [], decide: "").contains("== 0) == 0"))
  }
}
