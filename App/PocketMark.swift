import Kept
import SwiftUI

/// The sign of a pocket, on a pale ground of its colour.
struct PocketMark: View {
  let pocket: Pocket
  var size: CGFloat = 52
  @State private var pockets = Pockets.shared

  var body: some View {
    let look = pockets.look(pocket)
    Image(look.icon.picture).resizable().scaledToFit()
      .frame(width: size * 0.6, height: size * 0.6).foregroundStyle(look.ink)
      .frame(width: size, height: size)
      .background(look.pale, in: .rect(cornerRadius: size / 4))
      .accessibilityHidden(true)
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
