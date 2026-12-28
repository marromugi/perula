import Foundation
import PhoneLog

/// Entries of the log in words.
nonisolated enum LogText {
  static let time = Date.FormatStyle.dateTime.month().day().hour().minute().second()

  private static let exact = Date.ISO8601FormatStyle(
    timeZoneSeparator: .colon, includingFractionalSeconds: true, timeZone: .current)

  @concurrent static func of(_ entries: [Entry]) async -> String {
    entries.map(full).joined(separator: "\n\n")
  }

  static func full(_ entry: Entry) -> String {
    let about = [
      entry.at.formatted(exact),
      String(localized: .logBuild(entry.build)),
      entry.message.map { String(localized: .logMessage($0.uuidString.lowercased())) },
    ]
    return (about.compactMap(\.self) + [summary(of: entry.event)] + details(of: entry.event))
      .joined(separator: "\n")
  }

  static func summary(of event: Event) -> String {
    switch event {
    case .asked(let text): String(localized: .logAsked(text))
    case .calendarRead(_, _, .denied, _): String(localized: .logCalendarDenied)
    case .calendarRead(_, _, .plans(let plans), _):
      String(localized: .logCalendarRead(plans.count))
    case .answer(let answer): String(localized: .logAnswer(answer.state, answer.text))
    case .conversationRead(let count, _, _): String(localized: .logConversationRead(count))
    case .conversationDeleted: String(localized: .logConversationDeleted)
    case .requestStarted(let operation, true): String(localized: .logRequestAgain(operation))
    case .requestStarted(let operation, false): String(localized: .logRequestStarted(operation))
    case .requestEnded(let operation, let end, let seconds):
      String(localized: .logRequestEnded(operation, name(of: end), duration(seconds)))
    case .bookCompared(let cards, let differences, let seconds) where differences.isEmpty:
      String(localized: .logBookSame(cards, duration(seconds)))
    case .bookCompared(let cards, let differences, let seconds):
      String(localized: .logBookDiffers(differences.count, cards, duration(seconds)))
    case .bookFailed(let error): String(localized: .logBookFailed(name(of: error)))
    case .signIn(.done): String(localized: .logSignInDone)
    case .signIn(.canceled): String(localized: .logSignInCanceled)
    case .signIn(.failed(let error)): String(localized: .logSignInFailed(name(of: error)))
    }
  }

  private static func details(of event: Event) -> [String] {
    switch event {
    case .calendarRead(let from, let to, let found, let seconds):
      var plans: [LoggedPlan] = []
      if case .plans(let found) = found { plans = found }
      return [span(from, to), duration(seconds)] + plans.map(line)
    case .answer(let answer): return answer.plans.map(line)
    case .conversationRead(_, let question, let answer):
      return [question, answer.map { summary(of: .answer($0)) }].compactMap(\.self)
        + (answer?.plans ?? []).map(line)
    case .bookCompared(_, let differences, _):
      return differences.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
    case .asked, .conversationDeleted, .requestStarted, .requestEnded, .signIn, .bookFailed:
      return []
    }
  }

  private static func name(of end: Event.RequestEnd) -> String {
    switch end {
    case .status(let code): "HTTP \(code)"
    case .unreached(let error): String(localized: .logEndUnreached(name(of: error)))
    case .broken(let error): String(localized: .logEndBroken(name(of: error)))
    case .unreadable(let error): String(localized: .logEndUnreadable(name(of: error)))
    case .unfinished: String(localized: .logEndUnfinished)
    case .stopped: String(localized: .logEndStopped)
    }
  }

  private static func name(of error: LoggedError) -> String {
    ["\(error.domain) \(error.code)", error.words].compactMap(\.self).joined(separator: ": ")
  }

  private static func duration(_ seconds: Double) -> String {
    Duration.seconds(seconds).formatted(
      .units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 2)))
  }

  private static func line(_ plan: LoggedPlan) -> String {
    // One that ends at midnight belongs to the day before.
    let span =
      plan.isAllDay
      ? span(plan.start, plan.end - 1, .interval.year().month().day())
      : span(plan.start, plan.end)
    return "\(plan.title)\n  \(span)"
  }

  private static func span(
    _ from: Date, _ to: Date,
    _ style: Date.IntervalFormatStyle = .interval.year().month().day().hour().minute()
  ) -> String {
    (from..<max(from, to)).formatted(style)
  }
}
