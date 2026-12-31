import CoreImage
import Posters
import SwiftUI

/// How far the page has gone up: 0 where it began, 1 where only the colour of the sky is left.
@Observable final class PosterScroll {
  private(set) var part = 0.0
  func move(to offset: Double) {
    let new = min(max(offset / 180, 0), 1)
    if new != part { part = new }
  }
}

/// The picture of a pocket. As the page goes up it blurs, thins, and melts into its own sky.
struct PosterGround: View {
  let poster: Poster
  var scroll = PosterScroll()
  @State private var print: PosterPress.Print?
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var isStill

  var body: some View {
    let part = scroll.part
    GeometryReader { screen in
      ZStack(alignment: .top) {
        Color(poster.sky(isDark: scheme == .dark))
        if let print {
          Group {
            // Blurred beforehand, so that only how much of each is seen changes on the way.
            if !isStill { picture(print.soft).opacity((1 - part) * 1.6) }
            picture(print.sharp).opacity(1 - part * (isStill ? 1 : 1.9))
          }
          .scaleEffect(isStill ? 1 : 1 + part * 0.12, anchor: .top)
          .offset(y: isStill ? 0 : part * -56)
          .transition(.opacity)
        }
      }
      .frame(width: screen.size.width, height: screen.size.height).clipped()
      .task(id: job(screen.size)) {
        let made = await PosterPress.shared.print(job(screen.size))
        guard !Task.isCancelled else { return }
        withAnimation(.smooth(duration: 0.35)) { print = made }
      }
    }
    .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
  }

  private func job(_ size: CGSize) -> PosterPress.Job {
    .init(
      poster: poster, isDark: scheme == .dark,
      // As tall as the screen is to its width; steps of a hundredth keep one picture for one screen.
      tall: size.width > 0 ? (size.height / size.width * 100).rounded() / 100 : 0)
  }
  private func picture(_ image: CGImage) -> some View {
    Image(decorative: image, scale: 1).resizable()
  }
}

/// Draws the pictures away from the screen, one after another, and keeps the last few.
actor PosterPress {
  nonisolated struct Job: Equatable, Sendable {
    let poster: Poster, isDark: Bool, tall: Double
  }
  nonisolated struct Print: Sendable { let sharp, soft: CGImage }
  static let shared = PosterPress()
  private var made: [(job: Job, print: Print)] = []

  func print(_ job: Job) -> Print? {
    if let index = made.firstIndex(where: { $0.job == job }) {
      let found = made.remove(at: index)
      made.append(found)
      return found.print
    }
    guard !Task.isCancelled, let sharp = draw(job, width: 780), let small = draw(job, width: 195),
      let soft = blurred(small)
    else { return nil }
    let new = Print(sharp: sharp, soft: soft)
    made = Array(made.suffix(4)) + [(job, new)]
    return new
  }

  private func draw(_ job: Job, width: Int) -> CGImage? {
    let height = Int(Double(width) * job.tall)
    guard height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let bytes = CGDataProvider(
        data: Data(job.poster.pixels(width: width, height: height, isDark: job.isDark)) as CFData)
    else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: bytes, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
  private func blurred(_ image: CGImage) -> CGImage? {
    let whole = CIImage(cgImage: image)
    return CIContext().createCGImage(
      whole.clampedToExtent().applyingGaussianBlur(sigma: 12), from: whole.extent)
  }
}

extension Color {
  init(_ paint: Paint) {
    self.init(red: Double(paint.x), green: Double(paint.y), blue: Double(paint.z))
  }
}

extension Still {
  /// The picture behind what is open. The whole of a pocket has one, and a card in it only the sky.
  var poster: Poster? {
    guard shown == nil, let pocket else { return nil }
    switch place {
    case .project, .shelf, .notebook: return .usual(pocket.id)
    case .item:
      var calm = Poster.usual(pocket.id)
      calm.isCalm = true
      return calm
    default: return nil
    }
  }
}

/// A sheet of glass under what is read, so that it can be read over any picture.
struct Sheeted: ViewModifier {
  var isOn = true
  func body(content: Content) -> some View {
    if isOn {
      content.padding(.horizontal, 16).padding(.vertical, 8)
        .glassEffect(.regular.tint(.surface.opacity(0.72)), in: .rect(cornerRadius: 28))
    } else {
      content
    }
  }
}
