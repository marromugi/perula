import Foundation

extension Arrival {
  /// Whether it is brought and not answered yet. A plan is over once it is well under way.
  public func isWaiting(_ now: Date) -> Bool {
    guard answer == nil, let at, at <= now else { return false }
    return starts.map { now < max($0, at).addingTimeInterval(3600) } ?? true
  }
  public func isAhead(_ now: Date) -> Bool {
    answer == nil && (at.map { $0 > now } ?? true)
  }
  /// What was answered is kept two weeks, and for as long as its project when it is in one.
  public func isOver(_ now: Date) -> Bool {
    project == nil && answer != nil
      && (answered ?? .distantPast) < now.addingTimeInterval(-14 * 86400)
  }
}

/// How long to put off what was asked for. The names are the notifications' buttons.
public enum Later: String, CaseIterable, Sendable {
  case minutes, hour, evening, tomorrow

  public func date(after now: Date, calendar: Calendar = .current) -> Date {
    switch self {
    case .minutes: now.addingTimeInterval(600)
    case .hour: now.addingTimeInterval(3600)
    case .evening:
      calendar.nextDate(
        after: now, matching: DateComponents(hour: 20, minute: 0), matchingPolicy: .nextTime)
        ?? now.addingTimeInterval(3600)
    case .tomorrow:
      calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        .flatMap { calendar.date(bySettingHour: 8, minute: 0, second: 0, of: $0) }
        ?? now.addingTimeInterval(86400)
    }
  }
}
