import Foundation
import ServerAPI

/// Something the person said, and how far its answer has come.
public struct Exchange: Identifiable, Equatable {
  public enum Answer: Equatable {
    /// `text` is as much of the answer as there is, and empty while the calendar is being looked at.
    case working(text: String)
    case answered(text: String, plans: [Plan])
    case calendarDenied
    /// The server or Claude failed. The message has been used up, so asking again is a new one.
    case unanswered
    /// Never heard back. The message may or may not have arrived, and can be sent again as the same one.
    case unreached
    case dailyLimit
  }

  public let id: UUID
  /// Nil for something that came from outside, such as a timer.
  public let question: String?
  public internal(set) var answer: Answer

  public var isWorking: Bool {
    if case .working = answer { true } else { false }
  }
}

extension Exchange {
  init?(_ exchange: Components.Schemas.Exchange) {
    guard let id = UUID(uuidString: exchange.id) else { return nil }
    self.init(
      id: id, question: exchange.author == .person ? exchange.text : nil,
      answer: Answer(exchange.answer))
  }
}

extension Exchange.Answer {
  init(_ answer: Components.Schemas.Answer) {
    self =
      switch answer.state {
      case .working, .waitingForPhone: .working(text: answer.text)
      case .answered: .answered(text: answer.text, plans: answer.events.map(Plan.init))
      case .calendarDenied: .calendarDenied
      case .unanswered: .unanswered
      }
  }
}

extension Plan {
  package nonisolated init(_ event: Components.Schemas.CalendarEvent) {
    self.init(title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay)
  }
}
