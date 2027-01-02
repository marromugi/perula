import Kept
import SwiftUI

extension TalkApp {
  /// Stands in for the service's own mark, which may not be used without its permission.
  var symbol: String {
    switch self {
    case .claude: "c.square"
    }
  }
  /// How the service is told which thing is meant. Claude finds perula by its name.
  func opening(_ thing: String, in pocket: String) -> String {
    switch self {
    case .claude: String(localized: .talkAppClaude(pocket, thing))
    }
  }
}

/// Goes on about a thing in the app of an AI service.
struct TalkAppButton: View {
  let app: TalkApp
  let action: () -> Void

  var body: some View {
    Button(.talkAppOpen(app.name), systemImage: app.symbol, action: action).labelStyle(.iconOnly)
      .font(.title3.weight(.medium)).frame(width: 48, height: 48).contentShape(.circle)
      .glassEffect(.regular.interactive(), in: .circle).buttonStyle(.plain)
      .accessibilityIdentifier("talkApp-\(app.rawValue)")
  }
}
