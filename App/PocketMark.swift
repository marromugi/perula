import Posters
import SwiftUI

/// The picture of a pocket, small beside its name. This is the only place where it shows.
struct PocketMark: View {
  let id: Pocket.ID
  var size: CGFloat = 52
  @State private var picture: CGImage?

  var body: some View {
    let poster = Poster.usual(id)
    Rectangle().fill(.quiet.opacity(0.2))
      .overlay(alignment: .bottom) {
        if let picture {
          Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill()
            .transition(.opacity)
        }
      }
      .frame(width: size, height: size).clipShape(.rect(cornerRadius: size / 4))
      .accessibilityHidden(true)
      .task(id: poster) {
        let made = await PosterPress.shared.print(poster)
        guard !Task.isCancelled else { return }
        picture = made
      }
  }
}

/// Draws the pictures away from the screen, one after another, and keeps the last few.
actor PosterPress {
  static let shared = PosterPress()
  private var made: [(poster: Poster, picture: CGImage)] = []

  func print(_ poster: Poster) -> CGImage? {
    if let index = made.firstIndex(where: { $0.poster == poster }) {
      let found = made.remove(at: index)
      made.append(found)
      return found.picture
    }
    guard !Task.isCancelled, let new = draw(poster) else { return nil }
    made = Array(made.suffix(11)) + [(poster, new)]
    return new
  }

  /// Down to where its ground begins, so that a square cut from the foot holds the whole figure.
  private func draw(_ poster: Poster) -> CGImage? {
    let width = 390, height = Int(Poster.ground(width: 390))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let bytes = CGDataProvider(
        data: Data(poster.pixels(width: width, height: height, isDark: false)) as CFData)
    else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: bytes, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}

extension Still {
  /// A pocket, or a card in one, lies on a plain page.
  var isOnPage: Bool {
    guard shown == nil, pocket != nil else { return false }
    switch place {
    case .project, .shelf, .notebook, .item: return true
    default: return false
    }
  }
}
