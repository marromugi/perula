import Assistant
import EventKit
import OSLog

/// The calendar of this iPhone.
public final class PhoneCalendar: CalendarReader {
  private static let logger = Logger(subsystem: "com.marromugi.perula", category: "calendar")
  private let store = EKEventStore()

  private let hidden: () -> Set<String>

  /// `hidden` gives the identifiers of the calendars not to look at.
  public init(hidden: @escaping () -> Set<String>) { self.hidden = hidden }

  public func plans(from: Date, to: Date) async -> CalendarReading {
    do {
      guard try await store.requestFullAccessToEvents() else { return .denied }
    } catch {
      Self.logger.error("access could not be asked for: \(error)")
      return .denied
    }
    return await Self.read(from: from, to: to, hidden: hidden())
  }

  /// Off the main actor, since EventKit answers only once it has read everything.
  @concurrent private nonisolated static func read(
    from: Date, to: Date, hidden: Set<String>
  ) async -> CalendarReading {
    let store = EKEventStore()
    let shown = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
    // Given no calendars, EventKit would look at all of them.
    guard !shown.isEmpty else { return .plans([]) }
    var plans: [String: Plan] = [:]
    var start = from
    while start < to {
      let end = min(start + longestSpan, to)
      let span = store.predicateForEvents(withStart: start, end: end, calendars: shown)
      for event in store.events(matching: span) {
        // One that touches two parts is read twice.
        let key = "\(event.calendarItemIdentifier) \(event.startDate.timeIntervalSince1970)"
        plans[key] = Plan(
          title: event.title ?? "", start: event.startDate, end: event.endDate,
          isAllDay: event.isAllDay)
      }
      start = end
    }
    return .plans(Array(plans.values))
  }

  /// EventKit reads no more than the first four years of a span, so a longer one is read in parts.
  private nonisolated static let longestSpan: TimeInterval = 4 * 365 * 24 * 60 * 60
}
