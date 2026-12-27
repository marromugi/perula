import Foundation

/// Something shared, as it came. The share sheet writes it, and the app takes it from there.
public struct Drop: Codable, Identifiable {
  public var id = UUID()
  public var at = Date.now
  public var link: URL?
  public var text: String?
  public var note: String?
  public var preview: PagePreview?
  /// Files next to this one, the shared pictures in their order.
  public var pictures: [String] = []
  /// False while the share sheet is still up and a note may follow.
  public var isClosed = false
  /// The project it was handed to.
  public var project: UUID?
  public init() {}

  /// A project the share sheet can put something into.
  public struct Choice: Codable, Identifiable {
    public let id: UUID, name: String
    public init(id: UUID, name: String) { (self.id, self.name) = (id, name) }
  }
}
