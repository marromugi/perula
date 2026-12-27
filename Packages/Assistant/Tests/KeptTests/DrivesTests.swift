import Foundation
import Testing

@testable import Kept

private func at(_ hour: Int, _ minute: Int = 0) -> Date {
  Date(timeIntervalSince1970: 1_800_000_000 + Double(hour * 3600 + minute * 60))
}
private func day(_ number: Int) -> DateInterval {
  DateInterval(start: at(number * 24), end: at(number * 24 + 24))
}

/// What the iPhone was told, in the order it was told. Midnight is hour 0, and tomorrow begins at hour 24.
private struct Told {
  var drives = Drives(), stays = Stays()

  mutating func connected(_ dates: Date...) { dates.forEach { drives.connected(at: $0) } }
  mutating func disconnected(_ dates: Date...) { dates.forEach { drives.disconnected(at: $0) } }
  /// Each place is far from the others.
  mutating func stay(_ from: Date?, _ to: Date? = nil, place: Double = 0) {
    let visit = Visit(
      position: .init(latitude: 35 + place, longitude: 139), accuracy: 20, from: from, to: to)
    stays.hear(visit)
    drives.hear(visit)
  }
  func all(_ now: Date) -> [Drive] {
    drives.on(DateInterval(start: at(-1000), end: at(1000)), stays: stays, now: now)
  }
  /// `until` is nothing where the end is not known, and `now` while driving.
  func spans(_ now: Date) -> [[Date?]] {
    all(now).map { drive in
      switch drive.end {
      case .driving: [drive.from, now]
      case .at(let to): [drive.from, to]
      case .unknown: [drive.from, nil]
      }
    }
  }
  mutating func delete(_ index: Int, _ now: Date) {
    drives.remove([all(now)[index].id], now: now)
  }
  func written() throws -> String {
    String(decoding: try JSONEncoder().encode(drives), as: UTF8.self)
  }
  var remembers: Bool { get throws { try !written().contains(#""gone":[]"#) } }
}

struct DrivesTests {
  private var told = Told()

  @Test mutating func lastsFromConnectingToDisconnecting() {
    told.connected(at(9, 12))
    #expect(told.all(at(9, 20)).map(\.end) == [.driving])
    told.disconnected(at(9, 40))
    #expect(told.spans(at(9, 41)) == [[at(9, 12), at(9, 40)]])
  }

  @Test mutating func aStayAfterItChangesNothing() {
    told.connected(at(9, 12))
    told.disconnected(at(9, 40))
    told.stay(at(9, 42), at(10, 20))
    #expect(told.spans(at(11)) == [[at(9, 12), at(9, 40)]])
  }

  @Test mutating func whatBeganAndEndedAtOnceIsNotKept() {
    let nothing = Drives()
    told.connected(at(9))
    told.disconnected(at(9))
    #expect(told.drives == nothing)
  }

  @Test mutating func connectingAgainSoonAfterAStayBeganGoesOn() {
    told.connected(at(9))
    told.stay(at(9, 1))
    told.connected(at(9, 4))
    #expect(told.spans(at(9, 10)) == [[at(9), at(9, 10)]])
  }

  @Test mutating func connectingAgainDuringALongStayDrivesFromThen() {
    told.connected(at(9))
    told.stay(at(9, 20))
    told.disconnected(at(10))
    told.connected(at(10, 3))
    told.stay(at(9, 20), at(10, 6))
    #expect(told.spans(at(10, 5)) == [[at(9), at(9, 20)], [at(10, 3), at(10, 5)]])
  }

  @Test mutating func connectingAgainWithinFiveMinutesGoesOn() {
    told.connected(at(9))
    told.disconnected(at(9, 10))
    told.connected(at(9, 15))
    #expect(told.spans(at(9, 20)) == [[at(9), at(9, 20)]])
    told.disconnected(at(9, 30))
    #expect(told.spans(at(10)) == [[at(9), at(9, 30)]])
    told.connected(at(9, 36))
    #expect(told.spans(at(9, 40)) == [[at(9), at(9, 30)], [at(9, 36), at(9, 40)]])
  }

  @Test mutating func alsoAShortOneGoesOn() {
    told.connected(at(9))
    told.disconnected(at(9, 2))
    told.connected(at(9, 4))
    #expect(told.spans(at(9, 5)) == [[at(9), at(9, 5)]])
  }

  /// CarPlay and Bluetooth may both tell of the same car, in any order.
  @Test mutating func toldTwiceIsOneDrive() {
    told.connected(at(9, 1), at(9))
    told.disconnected(at(9, 30), at(9, 31))
    told.connected(at(9, 33), at(9, 34))
    told.disconnected(at(10))
    #expect(told.spans(at(11)) == [[at(9, 1), at(10)]])
    told.connected(at(10))
    #expect(told.spans(at(10, 1)) == [[at(9, 1), at(10, 1)]])
  }

  @Test mutating func theNextStayEndsWhatWasNotToldToEnd() {
    told.connected(at(9, 12))
    told.stay(at(8), at(9, 10))
    told.stay(nil, at(9, 14), place: 3)
    #expect(told.spans(at(9, 30)) == [[at(9, 12), at(9, 30)]])
    told.stay(at(11), place: 1)
    told.stay(at(9, 42), at(10), place: 2)
    #expect(told.spans(at(12)) == [[at(9, 12), at(9, 42)]])
    // Deleting the stay does not make the drive longer.
    told.stays.remove(Set(told.stays.all.map(\.id)), now: at(12))
    #expect(told.spans(at(12)) == [[at(9, 12), at(9, 42)]])
    told.connected(at(9, 46))
    #expect(told.spans(at(9, 50)) == [[at(9, 12), at(9, 50)]])
  }

  /// Whatever order it is told in.
  @Test(arguments: 0..<24)
  mutating func stillConnectedAfterAStayTheNextDriveBeginsWithItsEnd(order: Int) {
    var left = Array(0..<4), order = order
    told.connected(at(9))
    for count in (1...4).reversed() {
      switch left.remove(at: order % count) {
      case 0: told.disconnected(at(10, 32))
      case 1: told.stay(at(9, 20), at(9, 40))
      case 2: told.stay(at(10), at(10, 10), place: 1)
      default: told.stay(at(10, 30), place: 2)
      }
      order /= count
    }
    #expect(
      told.spans(at(12)) == [
        [at(9), at(9, 20)], [at(9, 40), at(10)], [at(10, 10), at(10, 30)],
      ])
    #expect(Set(told.all(at(12)).map(\.id)).count == 3)
  }

  @Test mutating func goesOnAfterAStayAndAShortBreak() {
    told.connected(at(9))
    told.stay(at(9, 20))
    told.disconnected(at(10))
    #expect(told.spans(at(10, 1)) == [[at(9), at(9, 20)]])
    told.connected(at(10, 3))
    told.stay(at(9, 20), at(9, 40))
    #expect(told.spans(at(10, 5)) == [[at(9), at(9, 20)], [at(9, 40), at(10, 5)]])
    told.disconnected(at(10, 30))
    #expect(told.spans(at(11)) == [[at(9), at(9, 20)], [at(9, 40), at(10, 30)]])
  }

  @Test mutating func aStayInsideAnotherPartsNothingMore() {
    told.connected(at(9))
    told.stay(at(9, 20), at(10))
    told.stay(at(9, 30), at(9, 40), place: 1)
    told.disconnected(at(10, 30))
    #expect(told.spans(at(11)) == [[at(9), at(9, 20)], [at(10), at(10, 30)]])
  }

  @Test mutating func fromStayToStayWithoutAWayBetweenIsNoDrive() {
    told.connected(at(9))
    told.stay(at(9, 20))
    told.stay(at(10), at(10, 20), place: 1)
    told.disconnected(at(11))
    #expect(told.spans(at(12)) == [[at(9), at(9, 20)], [at(10, 20), at(11)]])
  }

  @Test mutating func disconnectedDuringTheStayNothingIsAdded() {
    told.connected(at(9))
    told.stay(at(9, 20), at(17))
    told.disconnected(at(9, 25), at(17, 30))
    #expect(told.spans(at(18)) == [[at(9), at(9, 20)]])
  }

  /// Walking from stay to stay is no drive.
  @Test mutating func withoutADisconnectionNothingIsAdded() {
    told.connected(at(9))
    told.stay(at(9, 20), at(12))
    told.stay(at(12, 20), at(13), place: 1)
    told.connected(at(13, 10))
    told.disconnected(at(13, 30))
    #expect(told.spans(at(14)) == [[at(9), at(9, 20)], [at(13, 10), at(13, 30)]])
  }

  /// iOS tells of a stay again once it ended.
  @Test mutating func aStayInAShortBreakPartsNothing() {
    told.connected(at(9))
    told.disconnected(at(9, 40))
    told.stay(at(9, 41))
    told.connected(at(9, 44))
    #expect(told.spans(at(10)) == [[at(9), at(10)]])
    told.stay(at(9, 41), at(9, 44))
    told.disconnected(at(10, 20))
    #expect(told.spans(at(11)) == [[at(9), at(10, 20)]])
  }

  /// The car may be connected before leaving.
  @Test mutating func beginsWithConnectingAlsoDuringAStay() {
    told.stay(at(8), at(9, 10))
    told.connected(at(9))
    told.disconnected(at(9, 30))
    #expect(told.spans(at(10)) == [[at(9), at(9, 30)]])
  }

  @Test mutating func onlyAnEndKeepsNothing() {
    told.disconnected(at(9))
    #expect(told.all(at(10)).isEmpty)
    told.connected(at(10))
    told.disconnected(at(9, 30))
    #expect(told.spans(at(10, 1)) == [[at(10), at(10, 1)]])
  }

  @Test mutating func isOverAfterTwelveHoursWithNoLength() {
    told.connected(at(9))
    #expect(told.all(at(20, 59)).map(\.end) == [.driving])
    #expect(told.all(at(21)).map(\.end) == [.unknown])
    told.disconnected(at(21))
    told.stay(at(22))
    #expect(told.spans(at(23)) == [[at(9), nil]])
  }

  @Test mutating func twelveHoursAreCountedFromTheLastConnection() {
    told.connected(at(9))
    told.disconnected(at(20, 58))
    told.connected(at(21, 1))
    #expect(told.spans(at(21, 2)) == [[at(9), at(21, 2)]])
    told.disconnected(at(21, 30))
    #expect(told.spans(at(22)) == [[at(9), at(21, 30)]])
  }

  /// What came between is not known, so the first is given no length.
  @Test mutating func connectingAnewLeavesTheFirstWithoutAnEnd() {
    told.connected(at(9), at(12))
    #expect(told.spans(at(12, 1)) == [[at(9), nil], [at(12), at(12, 1)]])
    // iOS tells of a stay long after it began.
    told.stay(at(9, 30), at(11))
    told.disconnected(at(12, 30))
    #expect(told.spans(at(13)) == [[at(9), at(9, 30)], [at(12), at(12, 30)]])
  }

  @Test mutating func toldLateItTakesItsPlace() {
    told.connected(at(12))
    told.disconnected(at(12, 30))
    told.connected(at(12, 10), at(9))
    told.disconnected(at(9, 20))
    #expect(told.spans(at(13)) == [[at(9), at(9, 20)], [at(12), at(12, 30)]])
  }

  @Test mutating func whatWasDeletedDoesNotComeBack() {
    told.connected(at(7), at(9))
    told.delete(1, at(9, 10))
    #expect(told.spans(at(9, 11)) == [[at(7), nil]])
    told.disconnected(at(9, 30))
    told.stay(at(9, 32))
    #expect(told.spans(at(10)) == [[at(7), nil]])
    told.connected(at(11))
    told.disconnected(at(11, 20))
    #expect(told.spans(at(12)) == [[at(7), nil], [at(11), at(11, 20)]])
  }

  /// A stay told late, before or after the drive that followed it was deleted.
  @Test(arguments: [true, false])
  mutating func whatWasDeletedIsNoPartOfTheOneBefore(isToldBefore: Bool) {
    told.connected(at(9), at(11))
    if isToldBefore { told.stay(at(9, 20), at(9, 40)) }
    told.delete(1, at(11, 10))
    if !isToldBefore { told.stay(at(9, 20), at(9, 40)) }
    told.disconnected(at(11, 30))
    #expect(told.spans(at(12)) == [[at(9), at(9, 20)]])
  }

  /// Each deleted one is remembered, also when its stay is told of again a day later.
  @Test mutating func noEndOfWhatWasDeletedGoesToAnEarlierOne() {
    told.connected(at(7), at(9), at(11))
    told.delete(1, at(33))
    told.delete(1, at(33))
    told.stay(at(9, 32), at(33))
    told.stay(at(11, 32), at(33), place: 1)
    #expect(told.spans(at(34)) == [[at(7), nil]])
    // Before the deleted ones began, the stay is the end of this one.
    told.stay(at(7, 30), at(8, 50), place: 2)
    #expect(told.spans(at(34)) == [[at(7), at(7, 30)]])
  }

  @Test mutating func alsoAfterAShortBreakAnEarlierOneIsNotGivenTheEndOfADeletedOne() {
    told.connected(at(9))
    told.disconnected(at(20, 58))
    told.connected(at(21, 1), at(22))
    told.delete(1, at(22, 10))
    told.disconnected(at(22, 30))
    #expect(told.spans(at(23)) == [[at(9), nil]])
  }

  @Test mutating func allPartsOfAConnectionAreDeletedTogether() {
    told.connected(at(9))
    told.stay(at(9, 20), at(9, 40))
    told.disconnected(at(10))
    told.delete(1, at(11))
    #expect(told.all(at(11)).isEmpty)
  }

  @Test mutating func whatWasDeletedLeavesNoTime() throws {
    let nothing = Drives()
    told.connected(at(9), at(10))
    told.drives.remove(Set(told.all(at(10, 10)).map(\.id)), now: at(10, 10))
    #expect(told.drives == nothing)
    told.disconnected(at(10, 30))
    #expect(told.drives == nothing)
    // One after it, or one too long before it, is never given its end.
    told.connected(at(9), at(22), at(23))
    told.delete(1, at(23, 10))
    #expect(try !told.remembers)
  }

  @Test(arguments: [true, false])
  mutating func itsTimeGoesOnceNoEarlierOneWaits(isEnded: Bool) throws {
    told.connected(at(9), at(10))
    told.delete(1, at(10, 10))
    #expect(try told.remembers)
    if isEnded {
      told.disconnected(at(9, 30))
    } else {
      told.stay(at(9 + 7 * 24))
      #expect(try told.remembers)
      var other = told
      other.connected(at(10 + 7 * 24))
      #expect(try !other.remembers)
      told.stay(at(10 + 7 * 24))
    }
    #expect(try !told.remembers)
  }

  @Test mutating func isOnEachDayItTouches() {
    func days(_ number: Int, _ now: Date) -> [Date] {
      told.drives.on(day(number), stays: told.stays, now: now).map(\.from)
    }
    told.connected(at(10), at(23, 50))
    #expect(days(0, at(23, 55)) == [at(10), at(23, 50)] && days(1, at(23, 55)).isEmpty)
    #expect(days(1, at(24, 5)) == [at(23, 50)] && days(1, at(36)).isEmpty)
    told.disconnected(at(24, 10))
    #expect(days(1, at(36)) == [at(23, 50)] && days(-1, at(36)).isEmpty && days(2, at(60)).isEmpty)
  }

  @Test mutating func midnightBelongsToTheDayItBegins() {
    told.connected(at(23))
    told.disconnected(at(24))
    told.connected(at(48))
    func count(_ number: Int) -> Int {
      told.drives.on(day(number), stays: told.stays, now: at(70)).count
    }
    #expect(count(0) == 1 && count(1) == 0 && count(2) == 1)
  }

  @Test mutating func switchedOffItEndsThere() {
    told.connected(at(9))
    told.drives.switchedOff(at: at(9, 20))
    #expect(told.spans(at(10)) == [[at(9), at(9, 20)]])
    told.disconnected(at(9, 40))
    #expect(told.spans(at(10)) == [[at(9), at(9, 20)]])
  }

  /// Otherwise the way from stay to stay, on foot perhaps, would become a drive.
  @Test mutating func switchedOffAfterAStayNothingIsAdded() {
    told.connected(at(9))
    told.stay(at(9, 20), at(12))
    told.drives.switchedOff(at: at(14))
    #expect(told.spans(at(15)) == [[at(9), at(9, 20)]])
    // Told once it is kept again, but of a drive no one saw.
    told.disconnected(at(16))
    #expect(told.spans(at(17)) == [[at(9), at(9, 20)]])
  }

  /// The stay had kept the end of the connection, after midnight, out of the day.
  @Test mutating func nothingIsLeftOfADeletedDay() {
    told.connected(at(23))
    told.stay(at(23, 40), at(31, 30))
    told.disconnected(at(24, 5))
    told.connected(at(32))
    told.disconnected(at(33))
    #expect(told.drives.on(day(1), stays: told.stays, now: at(34)).count == 1)
    told.drives.remove(on: day(1), stays: &told.stays, now: at(34))
    #expect(told.drives.on(day(1), stays: told.stays, now: at(34)).isEmpty)
    #expect(told.stays.all.isEmpty)
  }

  @Test mutating func anEndToldAfterADayWasDeletedBringsNothingBack() {
    told.connected(at(23))
    told.stay(at(23, 50))
    told.drives.remove(on: day(1), stays: &told.stays, now: at(24, 5))
    told.disconnected(at(24, 10))
    #expect(told.spans(at(24, 11)) == [[at(23), at(23, 50)]])
  }

  /// Neither with a drive before it, nor where the stay began at midnight.
  @Test mutating func anEndToldLaterStaysOutOfTheDeletedDay() {
    told.connected(at(9))
    told.disconnected(at(10))
    told.connected(at(23))
    told.stay(at(24))
    told.drives.remove(on: day(1), stays: &told.stays, now: at(24, 5))
    told.disconnected(at(24, 10))
    #expect(told.spans(at(24, 11)) == [[at(9), at(10)], [at(23), at(24)]])
  }

  @Test mutating func aDriveThatEndsWhereItBeganGoesWithTheDay() {
    told.connected(at(23))
    told.stay(at(23))
    told.drives.remove(on: day(1), stays: &told.stays, now: at(24, 5))
    #expect(told.drives == Drives())
  }

  @Test mutating func aDriveWithNoEndToldStaysOutOfTheDayAfterALaterOneGoes() {
    told.connected(at(20), at(23))
    told.stay(at(23))
    told.drives.remove(on: day(1), stays: &told.stays, now: at(24, 5))
    told.disconnected(at(24, 10))
    #expect(told.drives.on(day(1), stays: told.stays, now: at(24, 11)).isEmpty)
  }

  @Test mutating func theEndOfADeletedDriveIsNotTakenForTheOneBefore() {
    told.connected(at(23), at(24, 30))
    told.drives.remove(on: day(1), stays: &told.stays, now: at(24, 40))
    told.disconnected(at(24, 50))
    #expect(told.drives.on(day(1), stays: told.stays, now: at(24, 51)).isEmpty)
  }

  @Test mutating func aDeletedDriveIsRememberedOnlyWhileAnotherWaitsForItsEnd() throws {
    told.connected(at(23))
    told.stay(at(23, 50))
    told.connected(at(24, 30))
    told.drives.remove(on: day(1), stays: &told.stays, now: at(24, 40))
    #expect(try !told.remembers)
  }

  @Test mutating func deletingADayLeavesALaterDriveItsEnd() {
    told.connected(at(33))
    told.stay(at(33, 30), at(33, 32))
    told.drives.remove(on: day(0), stays: &told.stays, now: at(33, 40))
    told.disconnected(at(34))
    #expect(told.spans(at(35)) == [[at(33), at(34)]])
  }

  @Test mutating func deletingADayKeepsTheOthers() {
    told.connected(at(9))
    told.stay(at(9, 20), at(12))
    told.disconnected(at(9, 21))
    told.connected(at(33))
    told.drives.remove(on: day(1), stays: &told.stays, now: at(34))
    #expect(told.spans(at(34)) == [[at(9), at(9, 20)]] && told.stays.all.count == 1)
  }
}

struct EarlyDrivesTests {
  private func moved(isOn: Bool) -> [Drive.End] {
    var early = EarlyDrives(), drives = Drives()
    early.add { $0.connected(at: at(9)) }
    early.add { $0.disconnected(at: at(10)) }
    early.move(into: &drives, isOn: isOn)
    #expect(early.isEmpty)
    return drives.on(day(0), stays: Stays(), now: at(11)).map(\.end)
  }

  @Test func whatCameEarlyIsTakenUpInOrder() { #expect(moved(isOn: true) == [.at(at(10))]) }
  @Test func whatCameEarlyIsDroppedWhereNothingIsKept() { #expect(moved(isOn: false) == []) }
}
