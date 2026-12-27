import Assistant
import Foundation

/// A calendar whose every reading is put in the log.
@MainActor public struct WatchedCalendar: CalendarReader {
  private let calendar: any CalendarReader
  private let log: PhoneLog

  public init(_ calendar: any CalendarReader, log: PhoneLog) {
    self.calendar = calendar
    self.log = log
  }

  public func plans(from: Date, to: Date) async -> CalendarReading {
    let talk = log.talk
    let clock = Stopwatch()
    let reading = await calendar.plans(from: from, to: to)
    let found: Event.Found =
      switch reading {
      case .denied: .denied
      case .plans(let plans): .plans(plans.sorted { $0.start < $1.start }.map(LoggedPlan.init))
      }
    log.add(
      .calendarRead(from: from, to: to, found: found, seconds: clock.seconds), in: talk)
    return reading
  }
}

extension LoggedPlan {
  init(_ plan: Plan) {
    self.init(title: plan.title, start: plan.start, end: plan.end, isAllDay: plan.isAllDay)
  }
}

struct Stopwatch {
  private let start = ContinuousClock.now
  var seconds: Double { (ContinuousClock.now - start) / .seconds(1) }
}
