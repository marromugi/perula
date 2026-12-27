import Assistant
import SwiftUI

struct ExchangeView: View {
  let exchange: Exchange
  let sendAgain: () -> Void
  @Environment(\.openURL) private var openURL

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      if let question = exchange.question {
        Text(question)
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
          .frame(maxWidth: .infinity, alignment: .trailing)
          .padding(.leading, 60)
      }
      answer
    }
  }

  @ViewBuilder private var answer: some View {
    switch exchange.answer {
    case .working(text: ""):
      HStack(spacing: 10) {
        Mark(isWorking: true).frame(width: 30)
        Text(.conversationLooking).foregroundStyle(.secondary)
      }
    case .working(let text):
      Text(text).lineSpacing(4)
    case .answered(let text, let plans):
      Text(text).lineSpacing(4).textSelection(.enabled)
      if !plans.isEmpty { PlanList(plans: plans) }
    case .calendarDenied:
      trouble(.conversationCalendarDenied, .conversationOpenSettings) {
        if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
      }
    case .unanswered, .unreached:
      trouble(.conversationUnreached, .conversationSendAgain, action: sendAgain)
    case .dailyLimit:
      Text(.conversationDailyLimit)
    }
  }

  private func trouble(
    _ text: LocalizedStringResource, _ label: LocalizedStringResource, action: @escaping () -> Void
  ) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(text)
      Button(action: action) { Text(label) }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }
  }
}
