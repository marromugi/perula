import Assistant
import Foundation
import Testing
import Together

@testable import Kept

/// What was here before the other told of it, and what becomes of it.
struct OwnCopyTests {
  private let p = UUID(), t = UUID(), u = UUID()
  private func space(host: Bool, _ hidden: Set<UUID> = []) -> SharedProject {
    .init(id: "s", companion: "y", project: p, hidden: hidden, isMade: true, isHosted: host)
  }
  private func item(_ id: UUID) -> KeptItem {
    KeptItem(id: id, state: .found, filed: .init(project: p, kind: "式場"))
  }
  private func tell(_ s: inout SharedProject, _ items: [KeptItem]) {
    Outgoing(Project(id: p, name: "W"), items, [], to: s, isForAgent: false, nameless: "").tell(
      &s, others: [])
  }
  private func n(_ id: UUID) -> String { "item:\(id)" }

  @Test func broughtBackByThemWhatIKeepStaysMine() throws {
    var s = space(host: false, [t]), h = Replica(me: "y");
    _ = s.replica.set(n(t), ["gone": "withheld"]); _ = h.set(n(t), ["gone": "1"]);
    let c = h.set(n(t), ["gone": nil]); _ = s.take(try #require(c)); #expect(s.hidden == [t])
  }
  @Test func whatTheyToldOfFirstIsNotMyOwn() throws {
    var s = space(host: true), h = Replica(me: "y");
    let a = h.set(n(t), ["name": "a"]), b = h.set(n(t), ["name": "b"]); _ = s.take(try #require(a));
    s.hidden = [t]; _ = s.take(try #require(b)); #expect(s.own?.contains(t) != true)
  }
  @Test func eachThingThatWasHereIsMyOwn() throws {
    var s = space(host: true, [t, u]), h = Replica(me: "y");
    let a = h.set(n(t), ["name": "a"]), b = h.set(n(u), ["name": "b"]); _ = s.take(try #require(a));
    _ = s.take(try #require(b)); #expect(s.own == [t, u])
  }
  @Test func whatIPutInStaysHiddenWhenTheyBringItBack() throws {
    var s = space(host: false, [t]), h = Replica(me: "y");
    _ = s.replica.set(n(t), ["by": s.replica.me]); _ = h.set(n(t), ["z": "1"]);
    let g = h.set(n(t), ["gone": "1"]), c = h.set(n(t), ["gone": nil]); _ = s.take(try #require(g));
    _ = s.take(try #require(c)); #expect(s.hidden == [t])
  }
  @Test func shownAgainByMeItIsNotHiddenByAnotherWord() throws {
    var s = space(host: false, [t]), h = Replica(me: "y");
    _ = s.replica.set(n(t), ["gone": "withheld"]); s.hidden = [];
    let c = h.set(n(t), ["name": "a"]); _ = s.take(try #require(c)); #expect(s.hidden.isEmpty)
  }
  @Test func whatTheyDeleteIsNotHiddenButGone() throws {
    var s = space(host: true), h = Replica(me: "y"); tell(&s, [item(t)]);
    _ = h.set(n(t), ["z": "1"]); _ = h.set(n(t), ["z": "2"]); _ = h.set(n(t), ["z": "3"]);
    let g = h.set(n(t), ["gone": "1"]); let r = s.take(try #require(g));
    #expect(s.hidden.isEmpty && r.fields == ["gone"])
  }
  @Test func theirPlanAboutWhatIHidIsStillTheirs() throws {
    var f = TogetherFile(companions: [Companion(id: "y", name: "Y")]);
    var s = space(host: true, [u]), h = Replica(me: "y"); let c = h.set("plan:\(t)", ["by": "y"]);
    _ = s.take(try #require(c)); f.spaces = [s]; #expect(f.seers(ofPlan: t, for: u, in: p) == ["y"])
  }
  @Test func eachThingIToldOfIsMyOwn() {
    var s = space(host: true); tell(&s, [item(t), item(u)]); #expect(s.own == [t, u])
  }
  @Test func nothingIsSaidOfWhatOnlyTheyToldOf() throws {
    var s = space(host: true, [t]), h = Replica(me: "y"); let c = h.set(n(t), ["name": "a"]);
    _ = s.take(try #require(c)); tell(&s, [item(t)]); #expect(!s.replica.isGone(n(t)))
  }
  @Test func whatIsHereWhenItIsTakenUpIsMyOwn() { #expect(space(host: false, [t]).own == [t]) }

  /// Shared before the iPhone kept track of what was here first.
  @Test func inAnOlderSpaceWhatIPutInStaysHere() throws {
    for isMine in [true, false] {
      var s = space(host: true), h = Replica(me: "y")
      _ = s.replica.set(n(t), ["by": isMine ? s.replica.me : "y"])
      s.own = nil
      _ = h.set(n(t), ["z": "1"])
      let kept = h.set(n(t), ["gone": Replica.withheld])
      let taken = s.take(try #require(kept))
      #expect((s.hidden == [t]) == isMine && taken.fields.isEmpty == isMine)
    }
  }
}
