import Foundation
import ServerAPI

/// What the iPhone's calendar gave for a span of time.
public enum CalendarReading: Sendable {
  case denied
  case plans([Plan])
}

public protocol CalendarReader {
  /// Every plan that touches the span, asking the person for access first when they haven't been asked.
  func plans(from: Date, to: Date) async -> CalendarReading
}

extension Components.Schemas.PhoneReply {
  private static let mostEvents = 200
  private static let longestTitle = 500

  /// What leaves the iPhone of a reading: titles and times inside the span that was asked for, and nothing else.
  init(_ reading: CalendarReading, for request: Components.Schemas.PhoneRequest) {
    switch reading {
    case .denied:
      self.init(access: .denied, events: [], isComplete: true)
    case .plans(let plans):
      let asked =
        plans
        .filter { $0.start < request.to && ($0.end > request.from || $0.start >= request.from) }
        .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
      self.init(
        access: .granted,
        events: asked.prefix(Self.mostEvents).map { plan in
          .init(
            title: plan.title.cut(toUTF16: Self.longestTitle), start: plan.start, end: plan.end,
            isAllDay: plan.isAllDay)
        },
        isComplete: asked.count <= Self.mostEvents)
    }
  }
}
