import Together

/// A picture on this iPhone that others have too, and what it is known by between them.
public struct PictureFile: Codable, Equatable {
  /// Its name in the app's folder.
  public var name: String
  public var key: PictureKey
  /// Sent by this person. What came from someone else goes on to others under a key of this person's own.
  public var isMine: Bool

  public init(name: String, key: PictureKey, isMine: Bool) {
    (self.name, self.key, self.isMine) = (name, key, isMine)
  }
}

extension [PictureFile] {
  /// What this person sends it as.
  public func sent(_ name: String) -> PictureKey? { first { $0.name == name && $0.isMine }?.key }
  /// The file that holds what someone else sent.
  public func came(_ key: PictureKey) -> String? {
    first { $0.key.id == key.id && !$0.isMine }?.name
  }
  public func isFromOther(_ name: String) -> Bool { contains { $0.name == name && !$0.isMine } }
}
