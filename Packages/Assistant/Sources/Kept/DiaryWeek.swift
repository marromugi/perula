import Foundation

/// A week of the diary, to pick a day from.
public struct DiaryWeek: Identifiable, Equatable {
  public struct Day: Identifiable, Equatable {
    /// Like 2026-12-24.
    public let id: String
    public let date: Date
    /// Something of the person's own came about.
    public let isTheirs: Bool
    public let isToday: Bool
    /// Only a day that is over can be read of.
    public let isOver: Bool
  }
  public let days: [Day]
  public var id: String { days.first?.id ?? "" }

  /// The newest last: this week and the one before, and back to the oldest page.
  public static func all(
    _ now: Date, pages: [DayPage], calendar: Calendar = .current, cameAbout: (Date) -> Bool
  ) -> [DiaryWeek] {
    let today = calendar.startOfDay(for: now)
    let start = { (date: Date) in calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date }
    let before = calendar.date(byAdding: .day, value: -7, to: today) ?? today
    let oldest = pages.compactMap { KeptItem.day($0.day)?.date }.min()
    var weeks: [DiaryWeek] = [], first = start(min(oldest ?? before, before))
    while first <= today {
      let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
      weeks.append(
        DiaryWeek(
          days: days.map { date in
            let id = name(of: date, calendar), isOver = date < today
            let page = pages.first { $0.day == id }
            return Day(
              id: id, date: date,
              isTheirs: isOver && (page.map { !$0.isQuiet } ?? cameAbout(date)),
              isToday: date == today, isOver: isOver)
          }))
      guard let next = calendar.date(byAdding: .day, value: 7, to: first) else { break }
      first = next
    }
    return weeks
  }

  /// The day before, which the diary opens at.
  public static func yesterday(_ now: Date, calendar: Calendar = .current) -> String {
    let today = calendar.startOfDay(for: now)
    return name(of: calendar.date(byAdding: .day, value: -1, to: today) ?? today, calendar)
  }
  private static func name(of date: Date, _ calendar: Calendar) -> String {
    String(KeptItem.moment(date, in: calendar.timeZone).prefix(10))
  }
}
