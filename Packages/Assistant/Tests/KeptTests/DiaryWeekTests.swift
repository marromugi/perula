import Foundation
import Testing

@testable import Kept

struct DiaryWeekTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    calendar.firstWeekday = 2
    return calendar
  }
  private func at(_ day: Int, _ hour: Int = 0) throws -> Date {
    try #require(
      calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
  }

  @Test func showsThisWeekAndTheOneBefore() throws {
    let weeks = DiaryWeek.all(try at(29, 9), pages: [], calendar: calendar) { _ in false }
    #expect(weeks.map(\.id) == ["2026-12-21", "2026-12-28"])
    #expect(weeks.allSatisfy { $0.days.count == 7 })
    let last = try #require(weeks.last?.days)
    #expect(last.map(\.isOver) == [true] + Array(repeating: false, count: 6))
    #expect(last.filter(\.isToday).map(\.id) == ["2026-12-29"])
  }

  @Test func goesBackToTheOldestPage() throws {
    let page = DayPage(day: "2026-12-08", title: "題", parts: [])
    let weeks = DiaryWeek.all(try at(29), pages: [page], calendar: calendar) { _ in false }
    #expect(weeks.map(\.id) == ["2026-12-07", "2026-12-14", "2026-12-21", "2026-12-28"])
  }

  /// A quiet page tells of nothing of theirs, even if something is found there later.
  @Test func marksTheDaysThatAreTheirs() throws {
    let link = try #require(URL(string: "https://example.com"))
    let pages = [
      DayPage(day: "2026-12-28", title: "題", parts: [.init(heading: nil, words: "文")]),
      DayPage(
        day: "2026-12-27", title: "題",
        parts: [.init(heading: nil, words: "文", sources: [.init(title: "雑誌", link: link)])]),
    ]
    let came = [try at(27), try at(25), try at(29)]
    let weeks = DiaryWeek.all(
      try at(29, 9), pages: pages, calendar: calendar, cameAbout: came.contains)
    #expect(weeks.flatMap(\.days).filter(\.isTheirs).map(\.id) == ["2026-12-25", "2026-12-28"])
  }

  @Test func opensAtTheDayBefore() throws {
    #expect(DiaryWeek.yesterday(try at(1, 0), calendar: calendar) == "2026-11-30")
  }
}
