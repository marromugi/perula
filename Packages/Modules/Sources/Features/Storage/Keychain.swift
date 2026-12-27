import Assistant
import Foundation
import OSLog
import Security

/// Keeps the server's token in the keychain, for this iPhone only.
public final class Keychain: TokenStore {
  struct Failure: Error { let status: OSStatus }

  private static let logger = Logger(subsystem: "com.marromugi.perula", category: "keychain")
  private let item: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: "com.marromugi.perula.session",
    kSecAttrAccount: "token",
  ]

  public init() {}

  public func read() -> String? {
    var found: CFTypeRef?
    let query = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
    let status = SecItemCopyMatching(query as CFDictionary, &found)
    guard status == errSecSuccess, let data = found as? Data else {
      if status != errSecItemNotFound { Self.logger.error("read failed: \(status)") }
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  public func save(_ token: String) throws {
    clear()
    let new = item.merging([
      kSecValueData: Data(token.utf8),
      kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]) { $1 }
    let status = SecItemAdd(new as CFDictionary, nil)
    guard status == errSecSuccess else { throw Failure(status: status) }
  }

  public func clear() {
    let status = SecItemDelete(item as CFDictionary)
    if status != errSecSuccess, status != errSecItemNotFound {
      Self.logger.error("delete failed: \(status)")
    }
  }
}
