import Assistant
import Foundation
import Testing
import Together
@testable import Kept

/// What one line each decides once a thing was taken back, left, or put away.
struct TakenBackTests {
  private let p = UUID(), t = UUID(), k = UUID()
  private let x = Field(name: "x", type: .place)
  private var f = TogetherFile(companions: [Companion(id: "y", name: "Y")])
  private func offer(_ s: String) -> Companion.Offer {
    .init(space: s, key: SealingKey(), project: p, name: "W")
  }
  private func space(host: Bool, _ hidden: Set<UUID> = [], id: UUID? = nil) -> SharedProject {
    .init(
      id: "s", companion: "y", project: id ?? p, hidden: hidden, isMade: true, isHosted: host,
      isBook: true)
  }
  private var put: Field { var y = x; y.isHidden = true; return y }

  @Test func keptByMeAThingIsNotOpenedByTheOthersWord() throws {
    var s = space(host: false, [t]), h = Replica(me: "y"); let n = "item:\(t)";
    _ = s.replica.set(n, ["gone": "1"]); _ = h.set(n, ["z": "1"]); let c = h.set(n, ["name": "n"]);
    _ = s.take(try #require(c)); #expect(s.hidden == [t])
  }
  @Test func whatIPutInAndHidIsNotOpenedByTheOther() throws {
    var s = space(host: false, [t]), h = Replica(me: "y"); let n = "item:\(t)";
    _ = s.replica.set(n, ["by": s.replica.me]); _ = h.set(n, ["z": "1"]);
    let g = h.set(n, ["gone": "1"]), c = h.set(n, ["name": "n"]); _ = s.take(try #require(g));
    _ = s.take(try #require(c)); #expect(s.hidden == [t])
  }
  @Test mutating func leftByMeItIsNotTakenUp() {
    f.join(offer("1"), from: "y", here: nil); f.leave("1");
    #expect(f.join(offer("2"), from: "y", here: []) == nil)
  }
  @Test mutating func theLatestTimeSaysWhoLeft() {
    f.join(offer("1"), from: "y", here: nil); f.leave("1");
    f.join(offer("2"), from: "y", here: nil); f.end("2");
    #expect(f.join(offer("3"), from: "y", here: []) != nil)
  }
  @Test mutating func endedByThemItIsNotLeftByMe() {
    f.join(offer("1"), from: "y", here: nil); f.end("1"); f.leave("1");
    #expect(f.join(offer("2"), from: "y", here: []) != nil)
  }
  @Test mutating func leavingEndsIt() {
    f.join(offer("1"), from: "y", here: nil); f.leave("1");
    #expect(f.spaces[0].isEnded && f.leaving == ["1"])
  }
  @Test mutating func aHiddenPlanIsSeenByNobody() {
    _ = f.publish(p, called: "W", isBook: false, to: Wish(.some, people: ["y": .view]), things: []);
    f.hide(t, true, in: p); #expect(f.seers(ofPlan: t, for: k, in: p).isEmpty)
  }
  @Test func aFieldPutAwayMeanwhileIsToldAsEmpty() {
    var n = Notebook(name: "n", isMoney: false, fields: [x]);
    var e = Entry(notebook: n.id, values: [x.id: .init(text: "a", source: .written)]);
    var s = space(host: true, id: n.id)
    func tell(_ s: inout SharedProject) {
      Outgoing(n, [e], to: s, mine: [], name: "").tell(&s, others: [])
    }
    tell(&s); s.outbox = []; e.values[x.id]?.text = "b"; tell(&s); s.hidden = [e.id]; tell(&s);
    s.outbox = []; n.fields = [put]; s.hidden = []; tell(&s)
    #expect(s.outbox.contains { $0.change.fields["value.\(x.id)"] == .some(nil) })
  }
  @Test func theOwnersPutAwayValueIsNotWrittenOver() throws {
    let n = Notebook(name: "n", isMoney: false, fields: [put]);
    var e = Entry(notebook: n.id, values: [x.id: .init(text: "mine", source: .written)]);
    var s = space(host: true, id: n.id), h = Replica(me: "y");
    let c = h.set("entry:\(e.id)", ["value.\(x.id)": "written|g"]); _ = s.take(try #require(c));
    e.become("entry:\(e.id)", of: s, in: n, me: "", name: "");
    #expect(e.values[x.id]?.text == "mine")
  }
  @Test func nothingHeardOfAPutAwayFieldItStays() {
    let n = Notebook(name: "n", isMoney: false, fields: [put]);
    var e = Entry(notebook: n.id, values: [x.id: .init(text: "mine", source: .written)]);
    e.become("entry:\(e.id)", of: space(host: false, id: n.id), in: n, me: "", name: "");
    #expect(e.values[x.id]?.text == "mine")
  }
  @Test func aBrokenValueIsNone() {
    let n = Notebook(name: "n", isMoney: false, fields: [x]); var e = Entry(notebook: n.id);
    e.become(["value.\(x.id)": "abc"], in: n, me: "", name: ""); #expect(e.values.isEmpty)
  }
  @Test func whatIEmptiedIsNotByTheOther() {
    var r = Replica(me: "a"); _ = r.set("i", ["n": "1"]); _ = r.set("i", ["n": nil]);
    #expect(r.emptiedByOther("i").isEmpty)
  }
  @Test func whatTheyWroteIsNotEmptied() throws {
    var r = Replica(me: "a"), h = Replica(me: "y"); let c = h.set("i", ["n": "1"]);
    r.take(try #require(c)); #expect(r.emptiedByOther("i").isEmpty)
  }
  @Test func takenBackWordsAreKnownForEachThing() throws {
    var r = Replica(me: "a"); let i = r.set("i", ["n": "1"]), j = r.set("j", ["n": "1"]);
    r.unsay(try #require(i)); r.unsay(try #require(j)); #expect(r.unsaid("i") == ["n"])
  }
}
