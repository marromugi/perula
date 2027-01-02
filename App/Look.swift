import Kept
import SwiftUI

/// What the pages of a pocket, a card and a record share: plain grounds, one size of words for each part they play.
extension ShapeStyle where Self == Color {
  /// Behind the cards.
  static var page: Color { .both(0xF4F3F0, 0x121212) }
  /// For what comes second. It stands out from the page and the cards by more than 5 to 1.
  static var quiet: Color { .both(0x5F5C56, 0xB9B6AE) }
  /// How long it is until a day.
  static var soon: Color { .both(0xA63A1C, 0xF0A583) }
}

extension Font {
  /// The name of the page.
  static var pageTitle: Font { .title2.bold() }
  /// Over a card.
  static var head: Font { .subheadline.bold() }
  /// What a line is about.
  static var line: Font { .subheadline.weight(.medium) }
  /// A number at the end of a line.
  static var amount: Font { .subheadline.weight(.semibold) }
}

/// A plain card under what is read.
struct Sheeted: ViewModifier {
  var isOn = true
  /// Lines that keep their own distance need little here.
  var vertical: CGFloat = 8
  func body(content: Content) -> some View {
    if isOn {
      content.padding(.horizontal, 14).padding(.vertical, vertical)
        .foregroundStyle(.ink).background(.surface, in: .rect(cornerRadius: 16))
    } else {
      content
    }
  }
}

/// Closes a page or takes something away, in one of its upper corners.
struct RoundButton: View {
  let title: LocalizedStringResource, symbol: String, press: () -> Void
  init(_ title: LocalizedStringResource, _ symbol: String, _ press: @escaping () -> Void) {
    (self.title, self.symbol, self.press) = (title, symbol, press)
  }
  var body: some View {
    Button(title, systemImage: symbol, action: press).labelStyle(.iconOnly)
      .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(.circle)
      .glassEffect(.regular.interactive(), in: .circle).buttonStyle(.plain)
  }
}

/// Keeps what was changed on a page. It is there only once something was.
struct KeepButton: View {
  let isReady: Bool, press: () -> Void
  var body: some View {
    Button(.handedKeep, action: press).font(.body.weight(.semibold))
      .padding(.horizontal, 18).frame(minHeight: 44).contentShape(.capsule)
      .glassEffect(.regular.interactive(), in: .capsule).buttonStyle(.plain)
      .disabled(!isReady).opacity(isReady ? 1 : 0.5)
  }
}

extension Date {
  /// Of another year, and too far from now to be told without it.
  var needsYear: Bool {
    !Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
      && abs(timeIntervalSinceNow) > 180 * 86400
  }
}

/// Things of one day, in the order they were given.
struct Daily<Thing>: Identifiable {
  let id: Date?
  var things: [Thing]

  static func grouped(_ things: [Thing], by day: (Thing) -> Date?) -> [Daily] {
    things.reduce(into: []) { days, thing in
      let id = day(thing).map { Calendar.current.startOfDay(for: $0) }
      if let index = days.firstIndex(where: { $0.id == id }) {
        days[index].things.append(thing)
      } else {
        days.append(Daily(id: id, things: [thing]))
      }
    }
  }
}

/// The day stands in a narrow column of its own, and what is on it to the right. Only between two days is there a line.
struct DayRows<Rows: View>: View {
  let day: Date?
  let isFirst: Bool
  @ViewBuilder let rows: Rows
  @ScaledMetric(relativeTo: .subheadline) private var column = 52.0

  var body: some View {
    VStack(spacing: 0) {
      if !isFirst { Divider() }
      HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 1) {
          if let day {
            Text(day, format: .dateTime.month(.defaultDigits).day()).font(.head)
            Text(day, format: .dateTime.weekday(.abbreviated)).font(.footnote)
              .foregroundStyle(.quiet)
            if day.needsYear {
              Text(day, format: .dateTime.year()).font(.caption2).foregroundStyle(.quiet)
            }
          }
        }.monospacedDigit().lineLimit(1).fixedSize().padding(.vertical, 12)
          .frame(width: column, alignment: .leading)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(day.map { KeptItem.say($0, false) } ?? "")
          .accessibilityHidden(day == nil)
        VStack(alignment: .leading, spacing: 0) { rows }
          .frame(maxWidth: .infinity, alignment: .leading)
      }.padding(.vertical, 8)
    }
  }
}

/// One line on a day, as high as a finger needs.
struct LineOfDay: ViewModifier {
  func body(content: Content) -> some View {
    content.padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
      .contentShape(.rect)
  }
}
