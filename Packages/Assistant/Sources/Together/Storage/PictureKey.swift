import Foundation

#if canImport(CryptoKit)
  import CryptoKit
#else
  import Crypto
#endif

/// Where a picture lies on the server, and the key that opens it. Each picture has a key of its own, so that it lies there
/// once, however many people are given it.
public struct PictureKey: Codable, Equatable, Sendable {
  public let id: String
  let key: SealingKey
  public init() { (id, key) = (freshID(), SealingKey()) }

  /// Nothing when it was not written by this app. The id is asked for at the server and names a file here.
  public init?(_ words: String) {
    let parts = words.split(separator: "|", omittingEmptySubsequences: false)
    guard parts.count == 2, parts[0].wholeMatch(of: /[0-9a-f]{32}/) != nil,
      let bytes = Data(base64Encoded: String(parts[1])), bytes.count == 32
    else { return nil }
    (id, key) = (String(parts[0]), SealingKey(bytes: bytes))
  }
  public var words: String { "\(id)|\(key.bytes.base64EncodedString())" }

  private var place: Data { Data("picture \(id)".utf8) }
  public func seal(_ picture: Data) throws -> Data {
    try ChaChaPoly.seal(picture, using: SymmetricKey(data: key.bytes), authenticating: place)
      .combined
  }
  public func open(_ sealed: Data) throws(Unreadable) -> Data {
    do {
      return try ChaChaPoly.open(
        ChaChaPoly.SealedBox(combined: sealed), using: SymmetricKey(data: key.bytes),
        authenticating: place)
    } catch { throw Unreadable() }
  }
}
