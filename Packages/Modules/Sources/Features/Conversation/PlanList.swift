import Assistant
import SwiftUI

/// The plans an answer is about.
struct PlanList: View {
  let plans: [Plan]

  var body: some View {
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 14) {
      // Two calendars can hold the same plan twice, so its place in the answer is what tells it apart.
      ForEach(Array(plans.enumerated()), id: \.offset) { row($0.element) }
    }
    .monospacedDigit()
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
  }

  @ViewBuilder private func row(_ plan: Plan) -> some View {
    if let days = days(of: plan) {
      Text(days)
        .font(.footnote).foregroundStyle(.secondary)
        .padding(.bottom, -10)
    }
    GridRow {
      Group {
        if plan.isAllDay { Text(.planAllDay) } else { Text(plan.start, format: Self.time) }
      }
      .fontWeight(.semibold)
      .fixedSize()
      .gridColumnAlignment(.trailing)
      Text(plan.title).frame(maxWidth: .infinity, alignment: .leading)
      if !plan.isAllDay {
        Text(.planUntil(plan.end.formatted(Self.time)))
          .font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// The day or days of a plan, or nil when it is all within today.
  private func days(of plan: Plan) -> String? {
    // One that ends at midnight belongs to the day before.
    let last = max(plan.start, plan.end - 1)
    let calendar = Calendar.current
    if calendar.isDate(plan.start, inSameDayAs: last) {
      guard !calendar.isDateInToday(plan.start) else { return nil }
      return plan.start.formatted(.dateTime.month().day().weekday())
    }
    return (plan.start..<last).formatted(.interval.month().day().weekday())
  }

  private static let time = Date.FormatStyle.dateTime.hour().minute()
}
