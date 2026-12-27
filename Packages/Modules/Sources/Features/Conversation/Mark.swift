import SwiftUI

/// The icon's two circles. The small one goes around the big one while perula is at work.
struct Mark: View {
  var isWorking = false
  @Environment(\.accessibilityReduceMotion) private var isMotionReduced

  private static let restingAngle = -0.73
  private static let radiansPerSecond = 1.9

  var body: some View {
    let isTurning = isWorking && !isMotionReduced
    TimelineView(.animation(paused: !isTurning)) { time in
      let turn =
        isTurning ? time.date.timeIntervalSinceReferenceDate * Self.radiansPerSecond : 0
      Circles(angle: Self.restingAngle + turn, isCentered: isWorking).fill()
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityHidden(true)
  }
}

/// Drawn on the icon's own grid of 720, as `App/AppIcon.icon/Assets/circles.svg` is.
private nonisolated struct Circles: Shape {
  let angle: Double
  /// Around the big circle, and smaller, so that the small one stays inside all the way round.
  let isCentered: Bool

  func path(in rect: CGRect) -> Path {
    let big = CGPoint(x: 298.2, y: 415.6)
    let small = CGPoint(x: big.x + 269 * cos(angle), y: big.y + 269 * sin(angle))
    var path = Path()
    path.addPath(disc(big, 269).subtracting(disc(small, 181.3)))
    path.addPath(disc(small, 166.3).subtracting(disc(big, 284)))
    path.addPath(disc(big, 254).intersection(disc(small, 151.3)))

    let center = isCentered ? big : CGPoint(x: 360, y: 360)
    let scale = rect.width / 720 * (isCentered ? 0.8 : 1)
    return path.applying(
      CGAffineTransform(translationX: -center.x, y: -center.y)
        .concatenating(.init(scaleX: scale, y: scale))
        .concatenating(.init(translationX: rect.midX, y: rect.midY)))
  }

  private func disc(_ center: CGPoint, _ radius: Double) -> Path {
    Path(
      ellipseIn: CGRect(
        x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
  }
}

#Preview {
  VStack {
    Mark()
    Mark(isWorking: true)
  }
  .frame(width: 92)
}
