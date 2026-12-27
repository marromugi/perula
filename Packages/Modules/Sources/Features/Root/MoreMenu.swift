import SwiftUI

struct MoreMenu<Items: View>: View {
  @ViewBuilder let items: Items

  var body: some View {
    Menu {
      items
    } label: {
      Image(systemName: "ellipsis")
    }
    .accessibilityLabel(Text(.conversationMenu))
  }
}
