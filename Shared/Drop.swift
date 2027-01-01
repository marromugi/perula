import ImageIO
import Kept
import LinkPresentation
import SwiftUI

extension ShapeStyle where Self == Color {
  static var ground: Color {
    Color(
      uiColor: UIColor { @Sendable in
        $0.userInterfaceStyle == .dark
          ? UIColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 1) : UIColor.white
      })
  }
  static var ink: Color {
    Color(
      uiColor: UIColor { @Sendable in
        $0.userInterfaceStyle == .dark
          ? UIColor(red: 0.957, green: 0.953, blue: 0.937, alpha: 1)
          : UIColor(red: 0.067, green: 0.067, blue: 0.067, alpha: 1)
      })
  }
}

struct Pill: ButtonStyle {
  let isFilled: Bool
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
      .frame(maxWidth: .infinity).frame(height: 62)
      // Its words can be read also while it can't be pressed.
      .foregroundStyle(!isEnabled ? .ink.opacity(0.66) : isFilled ? .ground : .ink)
      .background(
        !isEnabled ? .ink.opacity(0.1) : isFilled ? Color.ink : .clear, in: .capsule
      )
      .overlay { Capsule().stroke(.ink, lineWidth: 1.5).opacity(isEnabled ? 1 : 0) }
      .opacity(configuration.isPressed ? 0.6 : 1)
      .contentShape(.capsule)
  }
}

extension Drop {
  private static let choices = FileManager.default.containerURL(
    forSecurityApplicationGroupIdentifier: "group.com.marromugi.perula")?.appending(
      path: "projects.json")
  /// The projects the share sheet can put something into.
  static func offer(_ all: [Choice]) {
    if let choices, let data = try? JSONEncoder().encode(all) {
      try? data.write(
        to: choices, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
  }
  static func offered() -> [Choice] {
    choices.flatMap { try? Data(contentsOf: $0) }.flatMap {
      try? JSONDecoder().decode([Choice].self, from: $0)
    } ?? []
  }

  private static let inbox = FileManager.default.containerURL(
    forSecurityApplicationGroupIdentifier: "group.com.marromugi.perula")?.appending(path: "inbox")
  struct NoRoom: Error {}
  func folder() throws -> URL {
    guard let inbox = Self.inbox else { throw NoRoom() }
    return inbox.appending(path: id.uuidString)
  }

  func write() throws {
    let folder = try folder()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(
      to: folder.appending(path: "drop.json"),
      options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }

  mutating func add(_ picture: Data) throws {
    let name = "\(pictures.count).jpg", folder = try folder()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try picture.write(
      to: folder.appending(path: name),
      options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    pictures.append(name)
  }

  /// Those whose sheet is gone, also when iOS ended it before it could say so.
  static func waiting() -> [Drop] {
    guard let inbox,
      let folders = try? FileManager.default.contentsOfDirectory(
        at: inbox, includingPropertiesForKeys: nil)
    else { return [] }
    return folders.compactMap { folder in
      (try? Data(contentsOf: folder.appending(path: "drop.json"))).flatMap {
        try? JSONDecoder().decode(Drop.self, from: $0)
      }
    }
    .filter { $0.isClosed || $0.at < .now.addingTimeInterval(-120) }.sorted { $0.at < $1.at }
  }

  func remove() {
    if let folder = try? folder() { try? FileManager.default.removeItem(at: folder) }
  }
}

extension PagePreview {
  static func fetch(_ link: URL) async -> (PagePreview, Data?)? {
    let provider = LPMetadataProvider()
    provider.timeout = 12
    guard let found = try? await provider.startFetchingMetadata(for: link) else { return nil }
    async let words = Page.description(of: link)
    var picture: Data?
    if let source = found.imageProvider { picture = await load(source) }
    return await (PagePreview(title: found.title, words: words), picture)
  }

  /// A picture small enough for the share sheet's little memory, and with nothing of where it was taken.
  static func load(_ source: NSItemProvider) async -> Data? {
    await withCheckedContinuation { done in
      _ = source.loadDataRepresentation(for: .image) { data, _ in
        done.resume(returning: data.flatMap { shrink($0) })
      }
    }
  }

  nonisolated static func shrink(_ data: Data, to size: Int = 1800) -> Data? {
    guard
      let source = CGImageSourceCreateWithData(
        data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: size,
        ] as CFDictionary)
    else { return nil }
    return UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
  }
}
