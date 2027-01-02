import Kept
import LinkPresentation
import MapKit
import SwiftUI

// The parts of a screen that show what was found on the web, which is no card yet.

/// The pictures of pages that an answer shows. Each comes from the page itself, and is kept only while the app is open.
@Observable final class PagePictures {
  static let shared = PagePictures()
  private(set) var pictures: [URL: UIImage] = [:]
  @ObservationIgnored private var sought: Set<URL> = []
  @ObservationIgnored private var waiting: [URL] = []
  @ObservationIgnored private var isFetching = false

  func seek(_ page: URL) async {
    guard sought.insert(page).inserted else { return }
    waiting.append(page)
    guard !isFetching else { return }
    isFetching = true
    defer { isFetching = false }
    // One at a time: each is opened whole to find its picture.
    while !waiting.isEmpty {
      let page = waiting.removeFirst()
      let provider = LPMetadataProvider()
      provider.timeout = 12
      guard let found = try? await provider.startFetchingMetadata(for: page) else {
        // It may only have been out of reach.
        sought.remove(page)
        continue
      }
      guard let source = found.imageProvider, let data = await SiteIcons.load(source),
        let picture = UIImage(data: data)
      else { continue }
      pictures[page] = await picture.byPreparingThumbnail(ofSize: Self.fitting(picture.size))
    }
  }
  private static func fitting(_ size: CGSize) -> CGSize {
    let scale = min(1, 900 / max(size.width, size.height, 1))
    return CGSize(width: size.width * scale, height: size.height * scale)
  }
}

/// The picture of a page, or the first letter of what was found there.
struct PagePhoto: View {
  let page: String, name: String
  let shape: String?
  private static let grounds: [UInt32] = [0x2F6279, 0xA8502C, 0x5B5487, 0x3F6B4F]

  var body: some View {
    let url = URL(string: page), isTiny = shape == "tiny"
    let picture = url.flatMap { PagePictures.shared.pictures[$0] }
    let ground = Self.grounds[name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 4]
    Color.both(ground, ground).overlay {
      if let picture {
        Image(uiImage: picture).resizable().scaledToFill()
      } else {
        Text(name.prefix(1)).font(isTiny ? .body.bold() : .largeTitle.bold())
          .foregroundStyle(.white)
      }
    }.aspectRatio(shape == "wide" ? 16 / 9 : 1, contentMode: .fit)
      .frame(width: isTiny ? 44 : nil)
      .clipShape(.rect(cornerRadius: isTiny ? 12 : 18, style: .continuous))
      .accessibilityHidden(true)
      .task(id: url) { if let url { await PagePictures.shared.seek(url) } }
  }
}

/// The site something was read at. It opens the page.
struct PageLink: View {
  let page: String
  @Environment(\.openURL) private var openURL

  var body: some View {
    if let url = URL(string: page), let site = Site(url) {
      Button {
        openURL(url)
      } label: {
        HStack(spacing: 8) {
          SiteMark(site: site, size: 20, link: url)
          Text(verbatim: site.name).lineLimit(1)
          Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
            .accessibilityHidden(true)
        }.font(.footnote).foregroundStyle(.primary.opacity(0.7)).frame(minHeight: 44)
          .contentShape(.rect)
      }.buttonStyle(Sinking()).accessibilityAddTraits(.isLink).accessibilityIdentifier("source")
    }
  }
}

/// Puts what was found among the person's own things. It shows when it is there.
struct AddButton: View {
  let words: String
  let does: [String: String]
  @Environment(\.take) private var take

  var body: some View {
    let isThere = does["add"] == "もの" && isKept
    Button {
      take?(does)
    } label: {
      HStack(spacing: 6) {
        if isThere { Image(systemName: "checkmark").accessibilityHidden(true) }
        Text(words)
      }.frame(maxWidth: .infinity)
    }.buttonStyle(Small()).disabled(isThere || take == nil).opacity(isThere ? 0.6 : 1)
      .accessibilityAddTraits(isThere ? .isSelected : []).accessibilityIdentifier("add")
  }
  private var isKept: Bool {
    let link = does["link"] ?? ""
    return Bag.shared.items.contains {
      link.isEmpty ? $0.title == does["name"] : $0.link?.absoluteString == link
    }
  }
}
extension EnvironmentValues {
  /// Adds what a button names. Nothing where nothing can be added.
  @Entry var take: (([String: String]) -> Void)?
}

/// Where places are, each under its number when there are more than one.
struct FoundMap: View {
  let places: [Node.Place]
  @State private var spots: [Spot] = []
  private struct Spot {
    var number: Int, name: String, at: CLLocationCoordinate2D
  }

  var body: some View {
    // A group with nothing in it yet would never begin to look.
    VStack(spacing: 0) {
      if !spots.isEmpty {
        Map(
          initialPosition: spots.count == 1
            ? .region(
              .init(center: spots[0].at, latitudinalMeters: 700, longitudinalMeters: 700))
            : .automatic, interactionModes: []
        ) {
          ForEach(spots, id: \.number) { spot in
            if places.count > 1 {
              Marker(
                spot.name, monogram: Text(spot.number, format: .number), coordinate: spot.at)
            } else {
              Marker(spot.name, coordinate: spot.at)
            }
          }
        }.mapStyle(.standard(emphasis: .muted)).frame(height: 190)
          .clipShape(.rect(cornerRadius: 26, style: .continuous)).accessibilityIdentifier("map")
      }
    }.task(id: places) { await look() }
  }
  /// One that can't be found is left off the map. Its card is there still.
  private func look() async {
    var found: [Spot] = []
    for (index, place) in places.enumerated() {
      guard let item = await find(place) else { continue }
      found.append(
        Spot(number: index + 1, name: place.name, at: item.location.coordinate))
    }
    if !Task.isCancelled { withAnimation(.smooth) { spots = found } }
  }
  private func find(_ place: Node.Place) async -> MKMapItem? {
    if !place.address.isEmpty { return try? await Bag.search(place.address).first }
    guard let area = place.area, !area.isEmpty else { return nil }
    // With the town, the map at times leaves out the very place.
    for words in ["\(place.name) \(area)", place.name] {
      guard let items = try? await Bag.search(words) else { continue }
      let fitting = Names.fitting(
        place.name, in: area,
        among: items.map { (name: $0.name, address: $0.address?.fullAddress) }
      ).map { items[$0] }
      guard !fitting.isEmpty else { continue }
      return Names.only(place.name, of: fitting.map(\.name)).map { fitting[$0] }
    }
    return nil
  }
}
