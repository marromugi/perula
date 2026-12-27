import Foundation

#if canImport(CryptoKit)
  import CryptoKit
#else
  import Crypto
#endif

/// Something was not sealed with this key, or was changed on the way.
public struct Unreadable: Error {}

/// Keeps what is shared from everyone but the two iPhones that have the key.
public struct SealingKey: Codable, Equatable, Sendable {
  let bytes: Data
  public init() { bytes = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }
  init(bytes: Data) { self.bytes = bytes }

  /// `place` is where the sealed thing belongs. It cannot be opened as if it stood anywhere else.
  public func seal(_ value: some Encodable, at place: String) throws -> String {
    try ChaChaPoly.seal(
      JSONEncoder().encode(value), using: SymmetricKey(data: bytes),
      authenticating: Data(place.utf8)
    ).combined.base64EncodedString()
  }
  public func open<T: Decodable>(_ sealed: String, at place: String, as type: T.Type = T.self)
    throws(Unreadable) -> T
  {
    do {
      guard let data = Data(base64Encoded: sealed) else { throw Unreadable() }
      let plain = try ChaChaPoly.open(
        ChaChaPoly.SealedBox(combined: data), using: SymmetricKey(data: bytes),
        authenticating: Data(place.utf8))
      return try JSONDecoder().decode(type, from: plain)
    } catch { throw Unreadable() }
  }
}

public func freshID() -> String { SymmetricKey(size: .bits128).withUnsafeBytes { hex(Data($0)) } }
func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
func derive(_ secret: some ContiguousBytes, _ what: String, salt: Data = Data(), _ count: Int = 32)
  -> Data
{
  HKDF<SHA256>.deriveKey(
    inputKeyMaterial: SymmetricKey(data: secret), salt: salt, info: Data("perula 1 \(what)".utf8),
    outputByteCount: count
  ).withUnsafeBytes { Data($0) }
}
