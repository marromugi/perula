import Foundation

#if canImport(CryptoKit)
  import CryptoKit
#else
  import Crypto
#endif

/// What the QR code or the link holds: a secret the server never sees.
public struct Invitation: Codable, Equatable, Sendable {
  let secret: Data
  public init() { secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }

  public init?(link: URL) {
    guard link.scheme == "perula", link.host() == "meet", let words = link.fragment() else {
      return nil
    }
    let padded =
      words.replacing("-", with: "+").replacing("_", with: "/")
      + String(repeating: "=", count: (4 - words.count % 4) % 4)
    guard let data = Data(base64Encoded: padded), data.count == 32 else { return nil }
    secret = data
  }
  /// The secret comes after a #, which is not sent to any server when a link is opened.
  public var link: URL {
    let words = secret.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_")
      .replacing("=", with: "")
    guard let url = URL(string: "perula://meet#\(words)") else { preconditionFailure("not a link") }
    return url
  }
  /// Where the two meet on the server. The secret cannot be told from it.
  public var id: String { hex(derive(secret, "meeting", 16)) }
  var key: SealingKey { SealingKey(bytes: derive(secret, "invitation")) }
}

/// What the two have in common once they have met.
public struct Bond: Codable, Equatable, Sendable {
  public let name: String
  public let key: SealingKey
  /// The same three pictures on both screens, unless someone stands between them.
  public let pictures: [String]
}

/// The one who shows the code. Which key it is to use is promised in the invitation and shown only after the guest has
/// chosen theirs, so that nobody in between can look for a key that gives the same pictures.
public struct Host: Codable, Sendable {
  struct Note: Codable { var name: String, promise: Data }
  struct Opening: Codable { var key: Data }
  public let invitation: Invitation
  let name: String
  let own: Data

  public init(name: String) {
    (invitation, self.name, own) = (
      Invitation(), name, Curve25519.KeyAgreement.PrivateKey().rawRepresentation
    )
  }
  private func keys() throws -> Curve25519.KeyAgreement.PrivateKey {
    try .init(rawRepresentation: own)
  }
  public func note() throws -> String {
    try invitation.key.seal(
      Note(name: name, promise: promise(of: keys().publicKey.rawRepresentation)),
      at: "host \(invitation.id)")
  }
  public func opening() throws -> String {
    try invitation.key.seal(
      Opening(key: keys().publicKey.rawRepresentation), at: "opening \(invitation.id)")
  }
  public func bond(guest sealed: String) throws(Unreadable) -> Bond {
    let guest: Guest.Note = try invitation.key.open(sealed, at: "guest \(invitation.id)")
    do {
      let mine = try keys()
      return try makeBond(
        guest.name, mine, guest.key, host: mine.publicKey.rawRepresentation, guest: guest.key,
        invitation)
    } catch { throw Unreadable() }
  }
}

/// The one who read the code.
public struct Guest: Codable, Sendable {
  struct Note: Codable { var name: String, key: Data }
  public let invitation: Invitation
  /// Who invites, by their own word.
  public let hostName: String
  let promise: Data
  let own: Data

  public init(_ invitation: Invitation, host sealed: String) throws(Unreadable) {
    let host: Host.Note = try invitation.key.open(sealed, at: "host \(invitation.id)")
    (self.invitation, hostName, promise, own) = (
      invitation, host.name, host.promise, Curve25519.KeyAgreement.PrivateKey().rawRepresentation
    )
  }
  private func keys() throws -> Curve25519.KeyAgreement.PrivateKey {
    try .init(rawRepresentation: own)
  }
  public func note(name: String) throws -> String {
    try invitation.key.seal(
      Note(name: name, key: keys().publicKey.rawRepresentation), at: "guest \(invitation.id)")
  }
  public func bond(opening sealed: String) throws(Unreadable) -> Bond {
    let opening: Host.Opening = try invitation.key.open(sealed, at: "opening \(invitation.id)")
    guard Together.promise(of: opening.key) == promise else { throw Unreadable() }
    do {
      let mine = try keys()
      return try makeBond(
        hostName, mine, opening.key, host: opening.key, guest: mine.publicKey.rawRepresentation,
        invitation)
    } catch { throw Unreadable() }
  }
}

func promise(of key: Data) -> Data { Data(SHA256.hash(data: Data("perula 1 promise".utf8) + key)) }

private func makeBond(
  _ name: String, _ mine: Curve25519.KeyAgreement.PrivateKey, _ theirs: Data, host: Data,
  guest: Data, _ invitation: Invitation
) throws -> Bond {
  let shared = try mine.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: theirs)),
    salt = invitation.secret + host + guest
  let signs = derive(shared, "pictures", salt: salt, 3).map { pictures[Int($0) % pictures.count] }
  return Bond(
    name: name, key: SealingKey(bytes: derive(shared, "pair", salt: salt)), pictures: signs)
}

/// Told apart at a glance, and each easy to name over the phone. 64 of them, so every one is as likely.
let pictures =
  "🍐 🚲 🌙 🍎 🐟 ⛵️ 🎈 🔑 🍋 🐘 🌵 🎩 🚀 🍄 🐢 ☂️ 🍓 🎸 🏠 🐝 🌈 🧦 🍩 🦒 ⏰ 🌻 🐧 🍕 🚜 🎁 🦋 🥕 🏀 🐙 🍇 ✂️ 🐓 🌽 🎺 🐳 🪑 🍉 🦔 🚁 🧀 🐌 🔔 🍒 🦆 🪁 🥚 🐎 📷 🍞 🦀 🪴 🎲 🐫 🍌 🧲 🐞 🛶 🥝 🦉"
  .split(separator: " ").map(String.init)

extension Bond {
  /// Where the two keep word for each other. Both know it without being told, even when the host's yes got lost.
  public var space: String { hex(derive(key.bytes, "space", 16)) }
}

/// The code an outside agent's page shows. Whoever reads it can let that agent in, and only that page can open what is answered.
public struct AgentCode: Equatable, Sendable {
  private struct Note: Encodable { var space: String, key: SealingKey }
  private let secret: Data
  /// Where the two leave word for each other.
  public let space = freshID()
  public let key = SealingKey()

  public init?(link: URL) {
    guard link.scheme == "perula", link.host() == "agent", let words = link.fragment() else {
      return nil
    }
    let padded =
      words.replacing("-", with: "+").replacing("_", with: "/")
      + String(repeating: "=", count: (4 - words.count % 4) % 4)
    guard let data = Data(base64Encoded: padded), data.count == 32 else { return nil }
    secret = data
  }
  public var door: String { hex(derive(secret, "agent door", 16)) }
  public func note() throws -> String {
    try SealingKey(bytes: derive(secret, "agent note")).seal(
      Note(space: space, key: key), at: "agent \(door)")
  }
}
