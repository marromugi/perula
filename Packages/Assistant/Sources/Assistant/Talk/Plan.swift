import Foundation

/// An event on the person's calendar.
public nonisolated struct Plan: Hashable, Sendable {
  public let title: String
  public let start: Date
  public let end: Date
  public let isAllDay: Bool

  public init(title: String, start: Date, end: Date, isAllDay: Bool) {
    self.title = title
    self.start = start
    self.end = end
    self.isAllDay = isAllDay
  }
}
