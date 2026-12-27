import Foundation
import Testing

@testable import Kept

private func at(_ hour: Int, _ minute: Int = 0) -> Date {
  Date(timeIntervalSince1970: 1_800_000_000 + Double(hour * 3600 + minute * 60))
}

/// Places far from each other.
private enum Spot: Double, CaseIterable { case home, shop, park, office }

private struct Span: Equatable, CustomStringConvertible {
  var spot: Spot?
  var from: Date?
  var to: Date?
  var description: String {
    let hours = [from, to].map { date in
      date.map { "\(($0.timeIntervalSince1970 - 1_800_000_000) / 3600)" } ?? "?"
    }
    return "\(spot.map { "\($0)" } ?? "nowhere") \(hours[0])-\(hours[1])"
  }
}
private func span(_ spot: Spot, _ from: Date?, _ to: Date? = nil) -> Span {
  .init(spot: spot, from: from, to: to)
}

extension Stays {
  fileprivate mutating func hear(
    _ spot: Spot, _ from: Date?, _ to: Date? = nil, accuracy: Double = 20
  ) {
    let position = Position(latitude: 35 + spot.rawValue, longitude: 139)
    hear(.init(position: position, accuracy: accuracy, from: from, to: to))
  }
  fileprivate var spans: [Span] {
    all.map { stay in
      let spot = Spot.allCases.first { abs(35 + $0.rawValue - stay.latitude) < 0.01 }
      return .init(spot: spot, from: stay.from, to: stay.to)
    }
  }
  fileprivate mutating func delete(_ index: Int, _ now: Date) { remove([all[index].id], now: now) }
  /// As it is after the app was started again.
  fileprivate func reread() throws -> Stays {
    try JSONDecoder().decode(Stays.self, from: JSONEncoder().encode(self))
  }
}

struct HeardStaysTests {
  private var stays = Stays()

  // MARK: What was deleted stays away

  @Test mutating func whatWasStillOpenStaysAwayWhenOnlyItsEndIsTold() throws {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays = try stays.reread()
    stays.hear(.home, nil, at(10))
    stays.hear(.home, nil, at(10))
    #expect(stays.all.isEmpty)
  }

  @Test mutating func onlyOneEndIsTakenForThatOfTheDeleted() {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.home, nil, at(10))
    stays.hear(.shop, nil, at(12))
    #expect(stays.spans == [span(.shop, nil, at(12))])
  }

  @Test mutating func onceTheWholeOfTheDeletedIsToldNoOtherEndIsTakenForIt() {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.home, at(8), at(10))
    stays.hear(.shop, nil, at(12))
    #expect(stays.spans == [span(.shop, nil, at(12))])
  }

  @Test mutating func anEndIsNotTakenForTheDeletedOnceAnotherBegan() {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.shop, at(10), at(11))
    stays.hear(.park, nil, at(12))
    #expect(stays.spans == [span(.shop, at(10), at(11)), span(.park, nil, at(12))])
  }

  @Test mutating func anEndFromBeforeTheDeletedIsNotTakenForIt() {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.shop, nil, at(7))
    #expect(stays.spans == [span(.shop, nil, at(7))])
  }

  @Test mutating func theDeletedTakesNoEndOfWhatIsKept() {
    stays.hear(.home, at(8))
    stays.hear(.shop, at(10))
    stays.delete(0, at(11))
    stays.hear(.shop, nil, at(12))
    stays.hear(.home, nil, at(9, 55))
    stays.hear(.home, nil, at(10, 3))
    #expect(stays.spans == [span(.shop, at(10), at(12))])
  }

  @Test mutating func ofTwoDeletedEachTakesItsOwnEnd() {
    stays.hear(.home, at(8))
    stays.hear(.shop, at(10))
    stays.remove(Set(stays.all.map(\.id)), now: at(11))
    stays.hear(.shop, nil, at(12))
    stays.hear(.home, nil, at(9, 55))
    #expect(stays.all.isEmpty)
    stays.hear(.park, nil, at(14))
    #expect(stays.spans == [span(.park, nil, at(14))])
  }

  @Test mutating func whatHadOnlyAnEndStaysAwayWhenThatIsToldAgain() throws {
    stays.hear(.home, nil, at(10))
    stays.delete(0, at(11))
    stays = try stays.reread()
    stays.hear(.home, nil, at(10))
    stays.hear(.home, at(8), at(10))
    #expect(stays.all.isEmpty)
  }

  @Test mutating func whatBeganLongAgoStaysAwayWhenItEnds() {
    stays.hear(.home, at(0))
    stays.delete(0, at(24 * 8))
    stays.hear(.home, at(0), at(24 * 8 + 1))
    stays.hear(.home, nil, at(24 * 8 + 1))
    #expect(stays.all.isEmpty)
  }

  @Test mutating func whatIsNotOverStaysAwayHoweverLongItLasts() {
    stays.hear(.home, at(0))
    stays.hear(.shop, nil, at(-1))
    stays.delete(1, at(1))
    stays.delete(0, at(2))
    stays.hear(.home, at(0), at(24 * 20 + 1))
    stays.hear(.home, nil, at(24 * 20 + 1))
    #expect(stays.all.isEmpty)
  }

  @Test(arguments: [nil, 8]) func whatBeganLongAgoStaysAwayWhenTheNextArrivalIsToldFirst(
    from: Int?
  ) {
    var stays = Stays()
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.shop, at(24 * 8 + 10))
    stays.hear(.home, from.map { at($0) }, at(24 * 8 + 9))
    #expect(stays.spans == [span(.shop, at(24 * 8 + 10))])
  }

  @Test mutating func whatWasComeBackToStaysAway() {
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(12, 5))
    stays.delete(0, at(13))
    stays.hear(.home, at(8), at(12))
    // The end from before coming back was not the end.
    stays.hear(.home, nil, at(15))
    #expect(stays.all.isEmpty)
    stays.hear(.home, at(12, 5), at(15))
    #expect(stays.all.isEmpty)
  }

  @Test mutating func aStopToldLateEndsWhereTheDeletedBegan() {
    stays.hear(.home, at(8))
    stays.hear(.park, at(13))
    stays.delete(1, at(14))
    stays.hear(.shop, at(12))
    #expect(stays.spans == [span(.home, at(8), at(12)), span(.shop, at(12), at(13))])
  }

  @Test mutating func whatWasFollowedByAnotherDeletedOneIsForgotten() {
    let nothing = Stays()
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.shop, at(10), at(11))
    stays.delete(0, at(12))
    stays.remove([], now: at(24 * 9))
    #expect(stays == nothing)
  }

  @Test mutating func whatIsOverIsForgottenWithoutAnotherBeingDeleted() throws {
    stays.hear(.home, at(8), at(9))
    stays.delete(0, at(10))
    stays.hear(.shop, at(24 * 8), at(24 * 8 + 1))
    let written = String(decoding: try JSONEncoder().encode(stays), as: UTF8.self)
    #expect(!written.contains("removed") && stays.gone.isEmpty)
  }

  @Test mutating func whatIsOverIsForgottenAWeekAfterItWasDeleted() {
    let nothing = Stays()
    stays.hear(.home, at(8), at(9))
    stays.delete(0, at(10))
    stays.remove([], now: at(10 + 24 * 7 - 1))
    #expect(stays != nothing)
    stays.remove([], now: at(10 + 24 * 7))
    #expect(stays == nothing)
  }

  @Test mutating func whatWasFollowedByAnotherIsForgottenToo() throws {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.shop, at(10), at(11))
    stays.remove([], now: at(24 * 9))
    stays.hear(.home, at(8), at(10))
    #expect(stays.all.count == 2)
  }

  @Test mutating func whereTheDeletedWasIsNotKept() throws {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    let written = String(decoding: try JSONEncoder().encode(stays), as: UTF8.self)
    #expect(!written.contains("latitude") && !written.contains("longitude"))
  }

  @Test func whatAnOlderVersionDeletedStaysAway() throws {
    let old = #"{"all":[],"gone":[\#(at(8).timeIntervalSinceReferenceDate)]}"#
    var stays = try JSONDecoder().decode(Stays.self, from: Data(old.utf8))
    stays.hear(.home, at(8), at(9))
    #expect(stays.all.isEmpty)
    stays.remove([], now: at(8 + 24 * 7 - 1))
    #expect(stays.gone == [at(8)])
    stays.remove([], now: at(8 + 24 * 30))
    #expect(stays.gone == [at(8)])
    stays.hear(.shop, at(10))
    stays.remove([], now: at(10 + 24 * 7))
    #expect(stays.gone.isEmpty)
  }

  @Test func whatAnOlderVersionDeletedStaysAwayHoweverLongItLasted() throws {
    let old = #"{"all":[],"gone":[\#(at(8).timeIntervalSinceReferenceDate)]}"#
    var stays = try JSONDecoder().decode(Stays.self, from: Data(old.utf8))
    stays.hear(.shop, at(24 * 8 + 10))
    stays.hear(.home, at(8), at(24 * 8 + 9))
    #expect(stays.spans == [span(.shop, at(24 * 8 + 10))])
  }

  @Test mutating func bothVisitsOfOneDeletedStayAway() {
    stays.hear(.home, at(8))
    stays.hear(.home, at(14))
    stays.delete(0, at(15))
    stays.hear(.home, at(14), at(16))
    stays.hear(.home, at(8), at(12))
    #expect(stays.all.isEmpty)
  }

  @Test mutating func anEndTakenForTheDeletedIsStillGivenToWhatItWasOf() {
    stays.hear(.home, at(8))
    stays.delete(0, at(9))
    stays.hear(.shop, nil, at(12))
    #expect(stays.all.isEmpty)
    stays.hear(.shop, at(10), at(12))
    #expect(stays.spans == [span(.shop, at(10), at(12))])
  }

  // MARK: The same is there once

  @Test mutating func theEndFirstAndThenTheWholeIsOne() {
    stays.hear(.home, nil, at(10))
    stays.hear(.home, at(8), at(10))
    #expect(stays.spans == [span(.home, at(8), at(10))])
  }

  @Test mutating func theEndFirstAndThenTheWholeWithAnotherEndIsOne() {
    stays.hear(.home, nil, at(10))
    stays.hear(.home, at(8), at(9, 55))
    #expect(stays.spans == [span(.home, at(8), at(9, 55))])
  }

  @Test mutating func aVisitThatWasOverLongBeforeIsAnother() {
    stays.hear(.home, nil, at(10))
    stays.hear(.home, at(6), at(7))
    #expect(stays.spans == [span(.home, at(6), at(7)), span(.home, nil, at(10))])
  }

  @Test mutating func theEndFirstAndThenTheArrivalIsOne() {
    stays.hear(.home, nil, at(10))
    stays.hear(.home, at(8))
    #expect(stays.spans == [span(.home, at(8), at(10))])
  }

  @Test mutating func anArrivalWithAnotherStopBeforeTheEndIsAnotherVisit() {
    stays.hear(.home, nil, at(20))
    stays.hear(.shop, at(12), at(13))
    stays.hear(.home, at(8))
    #expect(
      stays.spans == [
        span(.home, at(8), at(12)), span(.shop, at(12), at(13)), span(.home, nil, at(20)),
      ])
  }

  @Test mutating func theSameEndTwiceIsOne() {
    stays.hear(.home, nil, at(10))
    stays.hear(.home, nil, at(10))
    #expect(stays.spans == [span(.home, nil, at(10))])
  }

  @Test mutating func anotherEndLaterIsAnotherVisit() {
    stays.hear(.home, nil, at(10))
    stays.hear(.home, nil, at(12))
    stays.hear(.home, nil, at(8))
    #expect(
      stays.spans == [
        span(.home, nil, at(8)), span(.home, nil, at(10)), span(.home, nil, at(12)),
      ])
  }

  @Test mutating func anEndToldAfterTheNextArrivalIsOfTheOneBefore() {
    stays.hear(.home, at(8))
    stays.hear(.shop, at(12))
    stays.hear(.home, nil, at(11, 50))
    #expect(stays.spans == [span(.home, at(8), at(11, 50)), span(.shop, at(12))])
    stays.hear(.home, nil, at(11, 58))
    #expect(stays.spans == [span(.home, at(8), at(11, 58)), span(.shop, at(12))])
  }

  @Test mutating func whatIsToldAgainAfterComingBackEndsNothing() {
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(12, 5))
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, nil, at(12))
    #expect(stays.spans == [span(.home, at(8))])
    stays.hear(.home, at(12, 5), at(15))
    #expect(stays.spans == [span(.home, at(8), at(15))])
  }

  @Test mutating func comingBackToWhatHadOnlyAnEndIsStillThere() {
    stays.hear(.home, nil, at(12))
    stays.hear(.home, at(12, 5))
    #expect(stays.spans == [span(.home, nil)])
    let day = DateInterval(start: at(0), end: at(24))
    #expect(stays.on(day, now: at(30)).count == 1)
  }

  @Test mutating func anArrivalWithinWhatIsOverOpensNothing() {
    stays.hear(.home, at(8), at(15))
    stays.hear(.home, at(12, 5))
    #expect(stays.spans == [span(.home, at(8), at(15))])
  }

  @Test mutating func anArrivalLongAfterAnEndIsAnotherVisit() {
    stays.hear(.home, nil, at(12))
    stays.hear(.home, at(14))
    #expect(stays.spans == [span(.home, nil, at(12)), span(.home, at(14))])
  }

  @Test(arguments: [nil, 8]) func twoVisitsOfWhichTheSecondWasToldFirstStayTwo(from: Int?) {
    var stays = Stays()
    stays.hear(.home, at(8))
    stays.hear(.home, at(14))
    stays.hear(.home, from.map { at($0) }, at(12))
    #expect(stays.spans == [span(.home, at(8), at(12)), span(.home, at(14))])
    stays.hear(.home, at(14), at(16))
    #expect(stays.spans == [span(.home, at(8), at(12)), span(.home, at(14), at(16))])
  }

  @Test mutating func theFirstEndIsTheFirstVisitsAlsoWhenTheSecondIsOver() {
    stays.hear(.home, at(8))
    stays.hear(.home, at(14), at(16))
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(8), at(12))
    #expect(stays.spans == [span(.home, at(8), at(12)), span(.home, at(14), at(16))])
  }

  @Test mutating func ofThreeArrivalsEachGetsItsOwnEnd() {
    stays.hear(.home, at(8))
    stays.hear(.home, at(14))
    stays.hear(.home, at(20))
    stays.hear(.home, at(14), at(16))
    #expect(stays.spans == [span(.home, at(8), at(16)), span(.home, at(20))])
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(20), at(21))
    #expect(
      stays.spans == [
        span(.home, at(8), at(12)), span(.home, at(14), at(16)), span(.home, at(20), at(21)),
      ])
  }

  @Test mutating func theFirstEndToldFirstLeavesTheOthers() {
    stays.hear(.home, at(8))
    stays.hear(.home, at(14))
    stays.hear(.home, at(20))
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(14), at(16))
    #expect(
      stays.spans == [
        span(.home, at(8), at(12)), span(.home, at(14), at(16)), span(.home, at(20)),
      ])
  }

  @Test mutating func aShortAbsenceWhoseReturnIsToldFirstIsNoLeaving() {
    stays.hear(.home, at(8))
    stays.hear(.home, at(12, 5))
    stays.hear(.home, at(8), at(12))
    #expect(stays.spans == [span(.home, at(8))])
  }

  @Test mutating func anEndToldAgainAfterTwoShortAbsencesEndsNothing() {
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(12, 5), at(15))
    stays.hear(.home, at(15, 5))
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, nil, at(12))
    #expect(stays.spans == [span(.home, at(8))])
  }

  @Test mutating func aSecondVisitKeepsItsOwnShortAbsence() {
    stays.hear(.home, at(8))
    stays.hear(.home, at(14), at(16))
    stays.hear(.home, at(16, 5))
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(14), at(16))
    #expect(stays.spans == [span(.home, at(8), at(12)), span(.home, at(14))])
  }

  @Test mutating func aShortAbsenceBeforeTheSecondVisitStaysWithTheFirst() {
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(12, 5))
    stays.hear(.home, at(20))
    stays.hear(.home, at(8), at(12))
    #expect(stays.spans == [span(.home, at(8))])
    stays.hear(.home, at(12, 5), at(15))
    #expect(stays.spans == [span(.home, at(8), at(15)), span(.home, at(20))])
  }

  @Test mutating func anArrivalToldAgainIsOfTheVisitThatBeganThen() {
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, nil, at(20))
    stays.hear(.home, at(8))
    #expect(stays.spans == [span(.home, at(8), at(12)), span(.home, nil, at(20))])
  }

  @Test mutating func theSameEndHalfAMinuteOffIsOne() {
    stays.hear(.home, nil, at(10))
    stays.hear(.home, nil, at(10).addingTimeInterval(-30))
    #expect(stays.all.count == 1)
  }

  // MARK: In one place at a time

  @Test mutating func theFirstEndsWhenTheSecondBeganAndNotTheThird() {
    stays.hear(.home, at(8))
    stays.hear(.shop, at(12))
    stays.hear(.park, at(13))
    stays.hear(.office, at(7))
    #expect(
      stays.spans == [
        span(.office, at(7), at(8)), span(.home, at(8), at(12)), span(.shop, at(12), at(13)),
        span(.park, at(13)),
      ])
  }

  @Test mutating func anEndTakenFromComingBackIsMovedToo() {
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(12, 8))
    stays.hear(.shop, at(12, 1))
    stays.hear(.park, at(12, 4))
    #expect(
      stays.spans == [
        span(.home, at(8)), span(.shop, at(12, 1), at(12, 4)), span(.park, at(12, 4), at(12, 8)),
      ])
  }

  @Test mutating func anArrivalToldLateEndsWhenTheNextBegan() {
    stays.hear(.shop, at(12))
    stays.hear(.home, at(8))
    #expect(stays.spans == [span(.home, at(8), at(12)), span(.shop, at(12))])
  }

  @Test mutating func anArrivalToldLateEndsTheOneBeforeItSooner() {
    stays.hear(.home, at(8))
    stays.hear(.park, at(13))
    stays.hear(.shop, at(12))
    #expect(
      stays.spans == [
        span(.home, at(8), at(12)), span(.shop, at(12), at(13)), span(.park, at(13)),
      ])
  }

  @Test mutating func anEndThatWasToldIsNotMoved() {
    stays.hear(.home, at(8), at(12, 30))
    stays.hear(.park, at(13))
    stays.hear(.shop, at(12))
    #expect(stays.spans.first == span(.home, at(8), at(12, 30)))
  }

  @Test mutating func comingBackHomeEndsTheStopBetween() {
    stays.hear(.home, at(8))
    stays.hear(.shop, at(12))
    stays.hear(.home, at(12, 5))
    #expect(stays.spans == [span(.home, at(8)), span(.shop, at(12), at(12, 5))])
  }

  @Test mutating func comingBackHomeToldLateEndsWhenTheNextBegan() {
    stays.hear(.home, at(8))
    stays.hear(.shop, at(12))
    stays.hear(.park, at(13))
    stays.hear(.home, at(12, 5))
    #expect(
      stays.spans == [
        span(.home, at(8), at(13)), span(.shop, at(12), at(12, 5)), span(.park, at(13)),
      ])
  }

  @Test mutating func aStopToldAfterComingBackHomeEndsThen() {
    stays.hear(.home, at(8), at(12))
    stays.hear(.home, at(12, 5))
    stays.hear(.shop, at(12, 1))
    #expect(stays.spans == [span(.home, at(8)), span(.shop, at(12, 1), at(12, 5))])
  }

  @Test mutating func theBeginningToldLateEndsTheOneBefore() {
    stays.hear(.shop, at(8))
    stays.hear(.home, nil, at(12))
    stays.hear(.home, at(10), at(12))
    #expect(stays.spans == [span(.shop, at(8), at(10)), span(.home, at(10), at(12))])
  }

  // MARK: Without a position

  @Test mutating func aBadPositionReplacesNoGoodOne() {
    stays.hear(.home, at(8))
    stays.hear(.park, at(8), at(9), accuracy: -1)
    #expect(stays.spans == [span(.home, at(8), at(9))])
    #expect(stays.all.map(\.accuracy) == [20])
  }

  @Test mutating func aBadPositionStillTellsTheEnd() {
    stays.hear(.home, at(8))
    stays.hear(.park, nil, at(9), accuracy: -1)
    #expect(stays.spans == [span(.home, at(8), at(9))])
  }

  @Test mutating func aBadPositionAloneIsNoStop() {
    stays.hear(.home, at(8), at(9))
    stays.hear(.park, at(9, 5), accuracy: -1)
    stays.hear(.park, nil, at(9, 5), accuracy: -1)
    #expect(stays.spans == [span(.home, at(8), at(9))])
  }

  @Test func aGoodPositionReplacesABadOneKeptBefore() throws {
    let old = """
      {"gone":[],"all":[{"id":"AAAAAAAA-0000-4000-8000-000000000050","latitude":0,"longitude":0,
      "accuracy":-1,"from":\(at(8).timeIntervalSinceReferenceDate)}]}
      """
    var stays = try JSONDecoder().decode(Stays.self, from: Data(old.utf8))
    stays.hear(.home, at(8), at(9))
    #expect(stays.spans == [span(.home, at(8), at(9))])
  }

  @Test mutating func aBetterPositionReplacesAWorseOne() {
    stays.hear(.home, at(8), accuracy: 60)
    stays.hear(.home, at(8), at(9), accuracy: 10)
    stays.hear(.home, at(8), at(9), accuracy: 30)
    #expect(stays.all.map(\.accuracy) == [10])
  }

  // MARK: In any order

  /// The same places again and again, always with another between and in any order.
  @Test(arguments: UInt64(0)..<400) func visitsToTheSamePlacesStayApart(seed: UInt64) {
    var random = Seeded(state: seed)
    var truth: [Span] = [], now = 0
    for _ in 0..<6 {
      let from = now + Int.random(in: 15...90, using: &random)
      now = from + Int.random(in: 15...300, using: &random)
      let spot = Spot.allCases.filter { $0 != truth.last?.spot }.randomElement(using: &random)
      truth.append(.init(spot: spot, from: at(0, from), to: at(0, now)))
    }
    var told = truth.flatMap { [Span(spot: $0.spot, from: $0.from), $0] }
    let swapped = Int.random(in: 1..<told.count, using: &random)
    told.swapAt(swapped - 1, swapped)
    var stays = Stays()
    for one in told { if let spot = one.spot { stays.hear(spot, one.from, one.to) } }
    #expect(stays.spans == truth)
  }

  /// One day of stops, each told of as iOS may: the arrival, the whole, only the end, any of them twice.
  @Test(arguments: UInt64(0)..<400) func anyOrderEndsInTheSame(seed: UInt64) throws {
    var random = Seeded(state: seed)
    var truth: [Span] = [], now = 0
    for spot in Spot.allCases.shuffled(using: &random) {
      let from = now + Int.random(in: 10...90, using: &random)
      now = from + Int.random(in: 15...300, using: &random)
      truth.append(span(spot, at(0, from), at(0, now)))
    }
    var told: [Span] = truth
    for one in truth {
      if Bool.random(using: &random) { told.append(.init(spot: one.spot, from: one.from)) }
      if Bool.random(using: &random) { told.append(.init(spot: one.spot, to: one.to)) }
      if Bool.random(using: &random) { told.append(one) }
    }
    let gone = Bool.random(using: &random) ? truth.randomElement(using: &random) : nil
    var stays = Stays()
    for one in told.shuffled(using: &random) {
      let spot = try #require(one.spot)
      stays.hear(spot, one.from, one.to)
      if let index = stays.spans.firstIndex(where: { $0.spot == gone?.spot }) {
        stays.delete(index, at(24))
        stays = try stays.reread()
      }
    }
    #expect(stays.spans == truth.filter { $0 != gone })
  }
}
