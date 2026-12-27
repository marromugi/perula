import Foundation
import Testing

@testable import Kept

private nonisolated func at(_ hour: Int, _ minute: Int = 0) -> Date {
  Date(timeIntervalSince1970: 1_800_000_000 + Double(hour * 3600 + minute * 60))
}

struct DayLineTests {
  private var stays = Stays(), drives = Drives(), places = 0.0

  private mutating func stay(_ from: Date?, _ to: Date?) {
    places += 1
    stays.hear(
      .init(
        position: .init(latitude: 35 + places, longitude: 139), accuracy: 20, from: from, to: to))
  }
  private mutating func drive(_ from: Date, _ to: Date?) {
    drives.connected(at: from)
    if let to { drives.disconnected(at: to) }
  }
  /// Stops by number, drives as D, and minutes between.
  private func lines(_ now: Date) -> [String] {
    let day = DateInterval(start: at(0), end: at(24))
    return DayLine.all(stays.on(day, now: now), drives.on(day, stays: stays, now: now)).map {
      switch $0 {
      case .stay(let number, _): "\(number)"
      case .drive: "D"
      case .moving(let gap, _): "\(Int(gap / 60))m"
      }
    }
  }

  @Test mutating func aDriveStandsBetweenItsStops() {
    stay(at(7), at(9, 10))
    drive(at(9, 12), at(9, 40))
    stay(at(9, 42), at(10, 20))
    drive(at(10, 22), nil)
    #expect(lines(at(10, 30)) == ["1", "D", "2", "D"])
  }

  @Test mutating func withoutADriveTheTimeBetweenIsSaid() {
    stay(at(7), at(9))
    stay(at(9, 5), at(10))
    stay(at(10, 4), at(11))
    #expect(lines(at(12)) == ["1", "5m", "2", "3"])
  }

  /// A stop too short to part the drive stands below it.
  @Test mutating func aDriveThatWentOnAfterTheStopSaysTheWayFromItToo() {
    drive(at(9), at(10))
    stay(at(9, 30), at(9, 33))
    stay(at(10, 1), at(11))
    stay(at(11, 10), at(12))
    #expect(lines(at(12)) == ["D", "1", "2", "10m", "3"])
  }

  @Test mutating func startedBeforeLeavingItComesAfterTheStop() {
    stay(at(7), at(9, 10))
    drive(at(9), at(9, 40))
    #expect(lines(at(12)) == ["1", "D"])
  }

  @Test mutating func begunTogetherTheStopComesFirst() {
    stay(at(9), at(9, 4))
    drive(at(9), at(9, 40))
    #expect(lines(at(12)) == ["1", "D"])
  }

  @Test mutating func aDriveOverWhenAStopWithOnlyItsEndIsComesFirst() {
    drive(at(8), at(9, 10))
    stay(nil, at(9, 10))
    #expect(lines(at(12)) == ["D", "1"])
  }

  @Test mutating func theWayBelongsToTheStopItLeadsTo() {
    stay(at(7), at(9))
    stay(at(9, 30), at(10))
    #expect(
      DayLine.all(stays.all, []).map(\.id) == [
        .stay(stays.all[0].id), .moving(stays.all[1].id), .stay(stays.all[1].id),
      ])
  }

  @Test mutating func drivesBeforeTheFirstStopComeFirst() {
    drive(at(6), at(6, 30))
    drive(at(7), at(7, 30))
    stay(at(7, 32), nil)
    #expect(lines(at(8)) == ["D", "D", "1"])
  }

  @Test(arguments: [(9, 9, ["1", "D"]), (8, 8, ["D", "1"])])
  mutating func aStopWithOnlyItsEndStandsBeforeWhatWentOnPastIt(
    from: Int, to: Int, expected: [String]
  ) {
    stay(nil, at(9, 10))
    drive(at(from), at(to, 30))
    #expect(lines(at(12)) == expected)
  }

  @Test mutating func aStopWithOnlyItsEndStandsBeforeTheDriveStillGoingOn() {
    stay(nil, at(9, 10))
    drive(at(9), nil)
    #expect(lines(at(9, 30)) == ["1", "D"])
  }

  @Test(arguments: [(at(8), ["D", "1"]), (at(9, 10), ["1", "D"])])
  mutating func aDriveWithNoEndToldGoesByItsStart(from: Date, expected: [String]) {
    stay(nil, at(9, 10))
    drive(from, nil)
    #expect(lines(at(23, 59)) == expected)
  }

  @Test mutating func onlyDrivesAreADayToo() {
    drive(at(9), at(10))
    #expect(lines(at(12)) == ["D"] && DayLine.all([], []).isEmpty)
  }

  @Test mutating func eachLineHasItsOwnID() {
    stay(at(7), at(9))
    stay(at(9, 30), at(10))
    drive(at(10, 1), at(11))
    let day = DateInterval(start: at(0), end: at(24))
    let all = DayLine.all(
      stays.on(day, now: at(12)), drives.on(day, stays: stays, now: at(12)))
    #expect(all.count == 4 && Set(all.map(\.id)).count == 4)
  }
}

struct ListeningTests {
  private func isDue(_ keepsStays: Bool?, places: Bool = false) -> [Listening.Permission] {
    Listening.Permission.allCases.filter {
      Listening.isDue(hasPlaces: places, keepsStays: keepsStays, permission: $0)
    }
  }

  @Test func staysAreKeptUnaskedWhereAlwaysAllowed() { #expect(isDue(nil) == [.always]) }
  @Test func whatWasSwitchedOffStaysOff() { #expect(isDue(false).isEmpty) }
  @Test func openingTheAppAsksForNothing() { #expect(isDue(true) == [.always, .less]) }
  @Test(arguments: [true, false, nil])
  func placesAreWatchedWhateverIsKept(_ keepsStays: Bool?) {
    #expect(isDue(keepsStays, places: true) == [.always, .less])
  }
}

struct CarNameTests {
  @Test(arguments: ["車", "クルマ", "くるま", "マイカー", "愛車", "Car", "car", "うちの車", "自分のクルマ"])
  func noPlaceGoesByTheNameOfTheCar(_ name: String) { #expect(Place.isCar(name)) }
  @Test(arguments: ["駐車場", "会社", "Carl's", "洗車", "友達の車"])
  func otherNamesAreFree(_ name: String) { #expect(!Place.isCar(name)) }
}
