import Foundation
import Testing

@testable import Assistant

struct PaceTests {
  private let start = Date(timeIntervalSince1970: 0)
  /// What was on screen, and when it came there, with the clock looked at every hundredth of a second.
  private func shown(_ came: [(at: Double, Doing)], until end: Double) -> [(Double, Doing)] {
    var pace = Pace(at: start), left = came, all: [(Double, Doing)] = []
    for tick in 0..<Int((end * 100).rounded()) {
      let now = Double(tick) / 100
      while let first = left.first, first.at <= now { pace.take(first.1); left.removeFirst() }
      let before = pace.shown
      pace.pass(to: start + now)
      if let new = pace.shown, new != before { all.append((now, new)) }
    }
    return all
  }

  @Test func tellsNothingOfWhatIsSoonOver() {
    #expect(shown([(0.2, Doing(.look, "A")), (0.4, Doing(.write, "B"))], until: 0.6).isEmpty)
  }

  @Test func showsEachForLongEnoughToRead() {
    let all = shown([(1, Doing(.look, "A")), (4, Doing(.sum, "B"))], until: 6)
    #expect(all.map(\.1) == [Doing(.think), Doing(.look, "A"), Doing(.sum, "B")])
    #expect(all.map(\.0) == [0.6, 1.5, 4])
  }

  @Test func tellsWhatIsOverInItsOwnWords() {
    var pace = Pace(at: start)
    pace.pass(to: start + 1)
    for (at, doing) in [
      (2.0, Doing(.look, "A")), (3, Doing(.write)), (4, Doing(.read, "B")), (5, Doing(.sum, "C")),
    ] {
      pace.take(doing)
      pace.pass(to: start + at)
    }
    #expect(pace.shown == Doing(.sum, "C"))
    #expect(pace.past == [Doing(.look, "A"), Doing(.read, "B")])
  }

  @Test func skipsToTheNewestWhenManyCome() {
    let many = (0..<6).map { (0.7 + Double($0) * 0.1, Doing(.look, "\($0)")) }
    #expect(shown(many, until: 5).map(\.1) == [Doing(.think), Doing(.look, "5")])
  }

  @Test func keepsTheWordsWhenTheSameIsToldWithout() {
    let all = shown(
      [(0.7, Doing(.write, "A")), (0.8, Doing(.write)), (3, Doing(.write))], until: 5)
    #expect(all.map(\.1) == [Doing(.think), Doing(.write, "A")])
  }

  @Test func staysWhenWhatIsShownComesBackBeforeItsTurn() {
    let all = shown(
      [(1, Doing(.look, "A")), (1.6, Doing(.sum, "B")), (1.7, Doing(.look, "A"))], until: 5)
    #expect(all.map(\.1) == [Doing(.think), Doing(.look, "A")])
  }

  @Test func isDueOnlyWhileSomethingWaits() {
    var pace = Pace(at: start)
    #expect(pace.due == start + 0.6)
    pace.pass(to: start + 0.6)
    #expect(pace.due == nil)
    pace.take(Doing(.look))
    #expect(pace.due == start + 1.5)
  }
}
