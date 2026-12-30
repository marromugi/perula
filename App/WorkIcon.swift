import Assistant
import SwiftUI

/// What the agent does, as a shape that moves, and melts into the next when the work changes.
struct WorkIcon: View {
  let kind: Doing.Kind
  @State private var began: [Doing.Kind: Date] = [:]
  @ScaledMetric(relativeTo: .body) private var side = 32
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    Group {
      if isStill {
        // A picture of each, which gives way to the next.
        WorkShape(shares: Self.share(of: kind), times: Self.poses).id(kind).transition(.opacity)
      } else {
        TimelineView(.animation(minimumInterval: 1 / 30)) { clock in
          WorkShape(
            shares: Self.share(of: kind),
            times: Doing.Kind.allCases.map {
              Float(max(0, clock.date.timeIntervalSince(began[$0] ?? clock.date)))
            }
          ).animation(.smooth(duration: 0.5), value: kind)
        }
      }
    }
    .frame(width: side, height: side)
    .onChange(of: kind, initial: true) { began[kind] = .now }
    .accessibilityHidden(true)
  }

  private static func share(of kind: Doing.Kind) -> Numbers {
    Numbers(values: Doing.Kind.allCases.map { $0 == kind ? 1 : 0 })
  }
  /// The moment at which each shape says most, in the order of the kinds.
  private static let poses: [Float] = [0.5, 0.35, 1.9, 0.35, 0.6, 0.2, 0.75, 0.9, 0]
}

private struct WorkShape: View, Animatable {
  /// How much of each kind there is in the shape. More than one has a share only while it changes.
  var shares: Numbers
  let times: [Float]
  var animatableData: Numbers {
    get { shares }
    set { shares = newValue }
  }

  private static let mass = Color.both(0x2F6279, 0xA9D0DE), deep = Color.both(0x1F4557, 0x5D93AA)
  /// Cream in the dark, where the ground glows orange behind it.
  private static let point = Color.both(0xE0532F, 0xFFF1DC)

  var body: some View {
    GeometryReader { space in
      Rectangle().colorEffect(
        ShaderLibrary.default.work(
          .float2(space.size), .floatArray(shares.values.map(Float.init)), .floatArray(times),
          .color(Self.mass), .color(Self.deep), .color(Self.point)))
    }
  }
}
