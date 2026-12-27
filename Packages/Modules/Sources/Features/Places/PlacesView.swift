import SwiftUI

struct PlacesView: View {
  var body: some View {
    ContentUnavailableView(.placesEmpty, systemImage: "mappin.and.ellipse")
      .navigationTitle(Text(.placesTitle))
  }
}

#Preview("English") {
  NavigationStack { PlacesView() }
    .environment(\.locale, Locale(identifier: "en"))
}

#Preview("日本語") {
  NavigationStack { PlacesView() }
    .environment(\.locale, Locale(identifier: "ja"))
}
