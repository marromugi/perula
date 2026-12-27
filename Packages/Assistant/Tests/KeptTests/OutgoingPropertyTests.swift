import Assistant
import Foundation
import Testing
import Together
@testable import Kept

/// The same runs every time, so that one that fails can be looked at again.
struct Seeded: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
/// One iPhone's side of a shared notebook, doing what `App/Sharing.swift` does.
private struct Side {
  var book: Notebook, entries: [Entry] = [], space: SharedProject, name: String
  func outgoing() -> Outgoing { Outgoing(book, entries, to: space, mine: ["自分"], name: name) }
  mutating func notice() { outgoing().tell(&space, others: []) }
  mutating func write(_ item: String) {
    let f = space.replica.fields(item)
    if item == "book" { book.become(f); return }
    guard let id = UUID(uuidString: String(item.dropFirst(6))) else { return }
    if space.replica.isGone(item) { entries.removeAll { $0.id == id }; return }
    var e = entries.first { $0.id == id } ?? Entry(id: id, notebook: book.id)
    e.become(item, of: space, in: book, me: "自分", name: name)
    entries.removeAll { $0.id == id }; entries.append(e)
  }
  mutating func receive(_ c: [Change]) {
    var t: [String] = []
    for x in c { if !space.take(x).fields.isEmpty, !t.contains(x.item) { t.append(x.item) } }
    for i in t.filter({ $0 == "book" }) + t.filter({ $0 != "book" }) { write(i) }
  }
}
private func even(_ a: inout Side, _ b: inout Side, rounds: Int = 6) {
  for _ in 0..<rounds {
    a.notice(); let x = a.space.outbox.map(\.change); a.space.outbox = []; b.notice(); b.receive(x)
    b.notice(); let y = b.space.outbox.map(\.change); b.space.outbox = []; a.notice(); a.receive(y)
  }
}
private func pair(_ fields: [Field], here: Set<UUID> = [], hers: [Entry] = []) -> (Side, Side) {
  let b = Notebook(name: "会計", isMoney: true, fields: fields)
  return (
    Side(
      book: b,
      space: SharedProject(
        id: "s", companion: "y", project: b.id, isMade: true, isHosted: true, isBook: true),
      name: "A"),
    Side(
      book: Notebook(id: b.id, name: "会計", isMoney: false), entries: hers,
      space: SharedProject(
        id: "s", companion: "a", project: b.id, hidden: here, isMade: true, isHosted: false,
        isBook: true), name: "Y")
  )
}

struct OutgoingPropertyTests {
  let shop = Field(name: "店", type: .place), sum = Field(name: "合計", type: .money)
  func entry(_ b: Notebook, _ s: String) -> Entry {
    Entry(notebook: b.id, values: [shop.id: .init(text: s, source: .written)])
  }

  @Test func aFieldPutAwayAndTakenBackKeepsWhatTheOtherWrote() {
    var (a, y) = pair([shop, sum]); even(&a, &y)
    y.book.fields[0].isHidden = true; even(&a, &y)
    a.entries = [entry(a.book, "みどり")]; even(&a, &y)
    #expect(a.entries[0].values[shop.id]?.text == "みどり")
    y.book.fields[y.book.fields.firstIndex { $0.id == shop.id }!].isHidden = false; even(&a, &y)
    #expect(a.entries[0].values[shop.id]?.text == "みどり")
  }
  @Test func aFieldEmptiedWhileItWasPutAwayStaysEmpty() {
    var (a, y) = pair([shop, sum]); a.entries = [entry(a.book, "みどり")]; even(&a, &y)
    y.book.fields[0].isHidden = true; even(&a, &y)
    a.entries[0].values = [:]; even(&a, &y)
    y.book.fields[0].isHidden = false; even(&a, &y)
    #expect(a.entries[0].values.isEmpty && y.entries[0].values.isEmpty)
  }
  /// What the one who shares it put away is theirs alone.
  @Test func aFieldTheOwnerPutAwayKeepsItsValuesThere() {
    var (a, y) = pair([shop, sum]); a.entries = [entry(a.book, "みどり")]; even(&a, &y)
    a.book.fields[0].isHidden = true; even(&a, &y)
    y.entries[0].at = .distantPast; even(&a, &y)
    #expect(a.entries[0].values[shop.id]?.text == "みどり" && y.book.fields.count == 1)
  }
  @Test func whatWasEmptiedBeforeItWasHiddenIsEmptyForBoth() {
    var (a, y) = pair([shop]); var e = entry(a.book, "old"); a.entries = [e]; even(&a, &y)
    e.values = [:]; a.entries = [e]; a.notice()
    a.space.hidden = [e.id]; even(&a, &y); a.space.hidden = []; even(&a, &y)
    #expect(y.entries.first?.values == a.entries[0].values)
  }
  @Test func whatIsHiddenAndShownAgainIsTakenFromNobody() {
    let b = Notebook(name: "会計", isMoney: true, fields: [shop]); let e = entry(b, "x")
    var a = Side(
      book: b, entries: [e],
      space: SharedProject(
        id: "s", companion: "y", project: b.id, isMade: true, isHosted: true, isBook: true),
      name: "A")
    var y = Side(
      book: b, entries: [e],
      space: SharedProject(
        id: "s", companion: "a", project: b.id, hidden: [e.id], isMade: true, isHosted: false,
        isBook: true), name: "Y")
    a.notice()  // written down, offline
    a.space.hidden = [e.id]; even(&a, &y)
    a.space.hidden = []; even(&a, &y)
    #expect(a.entries.map(\.id) == [e.id], "the owner's own entry")
    #expect(!y.space.hidden.contains(e.id))
  }
  @Test func whateverTheTwoDoBothEndUpWithTheSame() {
    var bad: [String: Int] = [:], shown: [String: String] = [:]
    var dice = Seeded(state: 64)
    for _ in 0..<4000 {
      var (a, y) = pair([shop, sum]); even(&a, &y, rounds: 2); var log: [String] = []
      for _ in 0..<Int.random(in: 1...6, using: &dice) {
        let mine = Bool.random(using: &dice)
        func act(_ s: inout Side) {
          switch Int.random(in: 0..<6, using: &dice) {
          case 0:
            s.entries.append(entry(s.book, "v\(Int.random(in: 0..<99, using: &dice))"));
            log.append("add")
          case 1:
            if let i = s.entries.indices.randomElement(using: &dice) {
              s.entries[i].values[shop.id] =
                Bool.random(using: &dice)
                ? nil : .init(text: "e\(Int.random(in: 0..<99, using: &dice))", source: .written);
              log.append("edit \(s.entries[i].values[shop.id]?.text ?? "nil")")
            }
          case 2:
            if let e = s.entries.randomElement(using: &dice), !s.space.theirs.contains(e.id) {
              if s.space.hidden.remove(e.id) == nil {
                s.space.hidden.insert(e.id); log.append("hide")
              } else {
                log.append("show")
              }
            }
          case 3:
            if let i = s.entries.indices.randomElement(using: &dice) {
              s.entries.remove(at: i); log.append("delete")
            }
          case 4:
            if !s.space.isHosted, let i = s.book.fields.indices.randomElement(using: &dice) {
              s.book.fields[i].isHidden.toggle(); log.append("field")
            }
          default: s.notice(); log.append("notice")
          }
        }
        log.append(mine ? "A" : "Y"); if mine { act(&a) } else { act(&y) }
        if Bool.random(using: &dice) { even(&a, &y, rounds: 1); log.append("sync") }
      }
      for i in y.book.fields.indices { y.book.fields[i].isHidden = false }
      even(&a, &y)
      let av = Dictionary(
        uniqueKeysWithValues: a.entries.filter { !a.space.hidden.contains($0.id) }.map {
          ($0.id, $0.values)
        })
      let yv = Dictionary(
        uniqueKeysWithValues: y.entries.filter { !y.space.hidden.contains($0.id) }.map {
          ($0.id, $0.values)
        })
      var k: String?
      if Set(av.keys) != Set(yv.keys) {
        k = "things differ"
      } else if av != yv {
        k = "values differ"
      }
      if let k {
        bad[k, default: 0] += 1; let l = log.joined(separator: " ");
        if l.count < (shown[k]?.count ?? 9999) { shown[k] = l }
      }
    }
    #expect(bad.isEmpty, "\(bad) \(shown)")
  }

  // MARK: Both had it before

  private func two(hidesHost: Bool) -> (Side, Side, Entry) {
    let b = Notebook(name: "会計", isMoney: true, fields: [shop]);
    let e = Entry(notebook: b.id, values: [shop.id: .init(text: "x", source: .written)])
    var (a, y) = pair([shop], here: [e.id], hers: [e]); a.book = b; y.book = b
    a = Side(
      book: b, entries: [e],
      space: SharedProject(
        id: "s", companion: "y", project: b.id, hidden: hidesHost ? [e.id] : [], isMade: true,
        isHosted: true, isBook: true), name: "A")
    y = Side(
      book: b, entries: [e],
      space: SharedProject(
        id: "s", companion: "a", project: b.id, hidden: [e.id], isMade: true, isHosted: false,
        isBook: true), name: "Y")
    return (a, y, e)
  }
  /// Shared again from now on; the other shows an entry of their own copy.
  @Test func showingOnesOwnCopyTakesItFromNobody() {
    var (a, y, e) = two(hidesHost: true); even(&a, &y)
    y.space.hidden = []; even(&a, &y)
    #expect(y.entries.map(\.id) == [e.id]); #expect(a.entries.map(\.id) == [e.id])
  }
  /// The other shows and hides theirs before it goes out; then the owner shows it.
  @Test func shownAndHiddenAgainItIsTakenFromNobody() {
    var (a, y, e) = two(hidesHost: true); even(&a, &y)
    y.space.hidden = []; y.notice(); y.space.hidden = [e.id]; even(&a, &y)
    a.space.hidden = []; even(&a, &y)
    #expect(a.entries.map(\.id) == [e.id])
  }
  @Test func aWordAboutWhatIsGoneOpensNothing() throws {
    let t = UUID();
    var s = SharedProject(
      id: "s", companion: "a", project: UUID(), hidden: [t], isMade: true, isHosted: false)
    var h = Replica(me: "a");
    let g = h.set("item:\(t)", ["gone": "1"]), l = h.set("item:\(t)", ["like.a": "1"])
    _ = s.take(try #require(g)); _ = s.take(try #require(l)); #expect(s.hidden == [t])
  }
  @Test func anUndatedPlanShownAgainHasItsTime() {
    let p = Project(name: "W");
    let plan = Arrival(title: "t", at: Date(timeIntervalSince1970: 1_800_000_000), project: p.id)
    var s = SharedProject(id: "s", companion: "y", project: p.id, isMade: true, isHosted: true)
    func tell(_ s: inout SharedProject) {
      Outgoing(p, [], [plan], to: s, isForAgent: false, nameless: "").tell(&s, others: [])
    }
    tell(&s); s.hidden = [plan.id]; tell(&s); s.outbox = []; s.hidden = []; tell(&s)
    #expect(s.replica.text("plan:\(plan.id)", "at") != nil)
  }
  @Test func whateverTheTwoDoNobodyLosesTheirCopy() {
    var lost: [String: Int] = [:], short: [String: String] = [:]
    var dice = Seeded(state: 73)
    for _ in 0..<4000 {
      var (a, y, e) = two(hidesHost: Bool.random(using: &dice));
      var log = [a.space.hidden.isEmpty ? "all" : "fromNow"]
      for _ in 0..<Int.random(in: 1...6, using: &dice) {
        switch Int.random(in: 0..<5, using: &dice) {
        case 0:
          if a.space.hidden.remove(e.id) == nil {
            a.space.hidden = [e.id]; log.append("A hides")
          } else {
            log.append("A shows")
          }
        case 1:
          if y.space.replica.text("entry:\(e.id)", "by").map({ $0 != y.space.replica.me }) != true {
            if y.space.hidden.remove(e.id) == nil {
              y.space.hidden = [e.id]; log.append("Y hides")
            } else {
              log.append("Y shows")
            }
          }
        case 2: a.notice(); log.append("A notice")
        case 3: y.notice(); log.append("Y notice")
        default: even(&a, &y, rounds: 1); log.append("sync")
        }
      }
      even(&a, &y)
      for k in [a.entries.isEmpty ? "A lost" : nil, y.entries.isEmpty ? "Y lost" : nil].compactMap({
        $0
      }) {
        lost[k, default: 0] += 1; let l = log.joined(separator: ", ");
        if l.count < (short[k]?.count ?? 999) { short[k] = l }
      }
      _ = e.at; e.at = .now
    }
    #expect(lost.isEmpty, "\(lost) \(short)")
  }
}
