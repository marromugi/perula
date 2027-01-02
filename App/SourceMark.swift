import ImageIO
import Kept
import LinkPresentation
import SwiftUI

extension KeptItem {
  var site: Site? { link.flatMap(Site.init) }
}

/// The icons of the sites that things were found at. Each comes from the site itself, and nobody else is asked.
@Observable final class SiteIcons {
  static let shared = SiteIcons()
  private nonisolated enum Stored { case icon(Data), none, unknown }
  private(set) var icons: [Site: UIImage] = [:]
  @ObservationIgnored private var tried: [Site: Date] = [:]
  @ObservationIgnored private var waiting: [(site: Site, link: URL)] = []
  @ObservationIgnored private var isFetching = false

  /// Without a link, only what is here already is looked for.
  func seek(_ site: Site, from link: URL?) {
    guard !site.isInstagram, icons[site] == nil,
      (tried[site] ?? .distantPast) < .now.addingTimeInterval(-600)
    else { return }
    if link != nil { tried[site] = .now }
    Task {
      switch await Self.read(site.file) {
      case .icon(let data): icons[site] = UIImage(data: data)
      case .none: break
      case .unknown:
        guard let link else { return }
        waiting.append((site, link))
        await fetch()
      }
    }
  }

  /// One page at a time: each is opened whole to find its icon.
  private func fetch() async {
    guard !isFetching else { return }
    isFetching = true
    defer { isFetching = false }
    while !waiting.isEmpty {
      let (site, link) = waiting.removeFirst()
      let provider = LPMetadataProvider()
      provider.timeout = 12
      // A page that could not be reached says nothing of its icon, so it is asked again later.
      guard let found = try? await provider.startFetchingMetadata(for: link) else { continue }
      var icon: Data?
      // The icon of where a short address leads is not that of the address.
      if let source = found.iconProvider, found.url.flatMap(Site.init)?.isSame(as: site) != false {
        guard let data = await Self.load(source) else { continue }
        icon = await Self.draw(data)
      }
      await Self.write(icon ?? Data(), as: site.file)
      if let icon { icons[site] = UIImage(data: icon) }
    }
  }

  static func load(_ source: NSItemProvider) async -> Data? {
    await withCheckedContinuation { done in
      _ = source.loadDataRepresentation(for: .image) { data, _ in done.resume(returning: data) }
    }
  }

  /// The largest that the file holds, small and as it is seen through. Nothing when the mark could not show it.
  @concurrent private static func draw(_ data: Data) async -> Data? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let sizes = (0..<CGImageSourceGetCount(source)).map { index in
      let about = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
      return (
        index: index, width: about?[kCGImagePropertyPixelWidth] as? Int ?? 0,
        height: about?[kCGImagePropertyPixelHeight] as? Int ?? 0
      )
    }
    guard let best = sizes.max(by: { $0.width < $1.width }),
      Site.isFine(width: best.width, height: best.height),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, best.index,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 128,
        ] as CFDictionary),
      isSeen(image)
    else { return nil }
    return UIImage(cgImage: image).pngData()
  }
  nonisolated private static func isSeen(_ image: CGImage) -> Bool {
    let side = 32, whole = CGRect(x: 0, y: 0, width: side, height: side)
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let isDrawn = pixels.withUnsafeMutableBytes { bytes in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return false }
      context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
      context.fill(whole)
      context.draw(image, in: whole)
      return true
    }
    return isDrawn && Site.isSeen(onWhite: pixels)
  }

  // MARK: What is here

  nonisolated private static var folder: URL { .cachesDirectory.appending(path: "sites") }
  /// A file with nothing in it is a site that had no icon to show. After a month it is asked again.
  @concurrent private static func read(_ name: String) async -> Stored {
    let url = folder.appending(path: name)
    guard let data = try? Data(contentsOf: url) else { return .unknown }
    guard data.isEmpty else { return .icon(data) }
    let at = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    return (at ?? .distantPast) > .now.addingTimeInterval(-30 * 86400) ? .none : .unknown
  }
  /// What can't be written is only fetched again another time.
  @concurrent private static func write(_ icon: Data, as name: String) async {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? icon.write(
      to: folder.appending(path: name),
      options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}

/// Where a thing was found: the icon of the site, or its first letter.
struct SourceMark: View {
  let item: KeptItem
  var size = 28.0

  var body: some View {
    if let site = item.site {
      // A page that this iPhone has not opened yet, such as one from someone else, is not opened for its icon.
      SiteMark(site: site, size: size, link: item.preview == nil ? nil : item.link)
    }
  }
}

/// The icon of a site, or its first letter. Without a link, only an icon that is here already is shown.
struct SiteMark: View {
  let site: Site
  let size: Double
  let link: URL?

  var body: some View {
    mark(site).frame(width: size, height: size)
      .background(.white.opacity(size < 28 ? 1 : 0.92), in: .circle)
      .overlay { Circle().stroke(.black.opacity(0.12), lineWidth: 0.5) }
      .accessibilityElement().accessibilityLabel(site.name)
      .task(id: Sought(site: site, link: link)) { SiteIcons.shared.seek(site, from: link) }
  }
  private struct Sought: Equatable { let site: Site, link: URL? }
  @ViewBuilder private func mark(_ site: Site) -> some View {
    if site.isInstagram {
      ZStack {
        RoundedRectangle(cornerRadius: 4.5).stroke(lineWidth: 1.8).frame(width: 15, height: 15)
        Circle().stroke(lineWidth: 1.8).frame(width: 6.5, height: 6.5)
        Circle().frame(width: 2, height: 2).offset(x: 4.2, y: -4.2)
      }.foregroundStyle(Color.both(0xC13584, 0xC13584)).scaleEffect(size / 28)
    } else if let icon = SiteIcons.shared.icons[site] {
      let side = size * (size < 28 ? 0.72 : 0.64)
      Image(uiImage: icon).resizable().interpolation(.high).scaledToFit()
        .frame(width: side, height: side).clipShape(.rect(cornerRadius: side * 0.2))
    } else {
      Text(site.initial).font(.system(size: size / 2, weight: .bold))
        .foregroundStyle(Color.both(0x3A1A1C, 0x3A1A1C))
    }
  }
}

/// What the button to the page a thing was found at says.
struct OriginLabel: View {
  let item: KeptItem
  /// Where there is room for it, the site is named too.
  var isNamed = true
  var body: some View {
    HStack(spacing: 8) {
      SourceMark(item: item, size: 20)
      Text(.tileOrigin)
      if isNamed {
        if let origin = item.origin {
          Text(origin).font(.subheadline).opacity(0.75).lineLimit(1)
        }
        Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold))
      }
    }
  }
}
