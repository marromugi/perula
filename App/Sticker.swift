import Kept
import SwiftUI

/// An ordinary thing that says what kind of news it is. Cut out as it is, and set down a little askew.
struct Sticker: View {
  let sign: Deed.Sign
  let size: Double
  /// The day the news is about, ringed on the calendar's page.
  var day: Date?
  @State private var isOn = false
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    Image("sticker-\(sign.rawValue)").resizable().scaledToFit().frame(width: size, height: size)
      .overlay(alignment: .topLeading) {
        if sign == .day { CalendarPage(day: day).projectionEffect(CalendarPage.lying(in: size)) }
      }
      .rotationEffect(.degrees(isOn || isStill ? -3 : 12)).scaleEffect(isOn || isStill ? 1 : 1.5)
      .opacity(isOn ? 1 : 0)
      .rotation3DEffect(.degrees(isOn || isStill ? 0 : 40), axis: (x: 1, y: -0.6, z: 0))
      .onAppear {
        withAnimation(isStill ? .smooth : .spring(duration: 0.55, bounce: 0.38).delay(0.12)) {
          isOn = true
        }
      }
      .sensoryFeedback(.impact(weight: .light), trigger: isOn)
      .accessibilityHidden(true)
  }
}

/// The month of a day, written on the empty page of the calendar's picture.
private struct CalendarPage: View {
  let day: Date?
  private static let side = 200.0
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale

  var body: some View {
    Canvas { [calendar] page, _ in
      let shown = day ?? .now
      guard let month = calendar.dateInterval(of: .month, for: shown)?.start,
        let days = calendar.range(of: .day, in: .month, for: shown)
      else { return }
      func write(_ words: String, _ size: Double, _ color: Color, x: Double, y: Double) {
        page.draw(
          Text(words).font(.system(size: size, weight: .bold)).foregroundStyle(color),
          at: CGPoint(x: x, y: y))
      }
      let (red, ink) = (
        Color(red: 0.8, green: 0.16, blue: 0.17), Color(red: 0.13, green: 0.14, blue: 0.18)
      )
      write(month.formatted(.dateTime.month(.wide).locale(locale)), 30, .white, x: 100, y: 27)
      let names = calendar.veryShortStandaloneWeekdaySymbols
      let before = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
      func x(_ column: Int) -> Double { 19 + Double(column) * 27 }
      func isSunday(_ column: Int) -> Bool { (column + calendar.firstWeekday - 1) % 7 == 0 }
      let gap = 122 / Double((before + days.count + 6) / 7)
      for column in 0..<7 {
        write(
          names[(column + calendar.firstWeekday - 1) % 7], 13,
          isSunday(column) ? red : ink.opacity(0.6), x: x(column), y: 59)
      }
      for number in days {
        let place = before + number - 1
        let at = CGPoint(x: x(place % 7), y: 70 + gap * (Double(place / 7) + 0.5))
        write("\(number)", min(17, gap * 0.76), isSunday(place % 7) ? red : ink, x: at.x, y: at.y)
        if let day, calendar.component(.day, from: day) == number {
          page.stroke(
            Path(ellipseIn: CGRect(x: at.x - 14.5, y: at.y - 12, width: 29, height: 24)),
            with: .color(red), lineWidth: 3.4)
        }
      }
    }
    .frame(width: Self.side, height: Self.side)
    .environment(\.colorScheme, .light)
  }

  /// Lays the page between the corners that Model/things/cutout.py found in the picture.
  static func lying(in size: Double) -> ProjectionTransform {
    let (a, b, c, d) = (
      CGPoint(x: 0.2142, y: 0.1079), CGPoint(x: 0.8164, y: 0.1467), CGPoint(x: 0.7373, y: 0.8427),
      CGPoint(x: 0.1435, y: 0.7423)
    )
    let (across, down, left) = (
      CGPoint(x: b.x - c.x, y: b.y - c.y), CGPoint(x: d.x - c.x, y: d.y - c.y),
      CGPoint(x: a.x - b.x + c.x - d.x, y: a.y - b.y + c.y - d.y)
    )
    let whole = across.x * down.y - down.x * across.y
    let (g, h) = (
      (left.x * down.y - down.x * left.y) / whole, (across.x * left.y - left.x * across.y) / whole
    )
    var lying = ProjectionTransform()
    (lying.m11, lying.m12, lying.m13) = (
      (b.x - a.x + g * b.x) * size / side, (b.y - a.y + g * b.y) * size / side, g / side
    )
    (lying.m21, lying.m22, lying.m23) = (
      (d.x - a.x + h * d.x) * size / side, (d.y - a.y + h * d.y) * size / side, h / side
    )
    (lying.m31, lying.m32, lying.m33) = (a.x * size, a.y * size, 1)
    return lying
  }
}
