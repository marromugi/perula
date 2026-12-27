import Foundation
import Kept

/// Fetched by this iPhone as a browser would.
extension Page {
  @concurrent static func words(_ link: URL) async -> String? { await html(link).map(plain) }
  @concurrent static func description(of link: URL) async -> String? {
    await html(link).flatMap { description($0) }
  }

  @concurrent static func html(_ link: URL) async -> String? {
    guard ["http", "https"].contains(link.scheme?.lowercased()) else { return nil }
    let limits = URLSessionConfiguration.ephemeral
    // For the whole of it, however slowly it comes.
    limits.timeoutIntervalForResource = 20
    let session = URLSession(configuration: limits)
    defer { session.finishTasksAndInvalidate() }
    guard
      let (bytes, response) = try? await session.bytes(
        for: URLRequest(url: link, timeoutInterval: 12)), let found = response as? HTTPURLResponse,
      found.statusCode == 200,
      ["text/html", "application/xhtml+xml"].contains(found.mimeType)
    else { return nil }
    // A film behind the link, or a page without an end, would fill the memory of the share sheet.
    var data = Data()
    do {
      for try await byte in bytes {
        data.append(byte)
        guard data.count < 4_000_000 else { return nil }
      }
    } catch { return nil }
    return text(data, found.textEncodingName)
  }

  private nonisolated static func text(_ data: Data, _ named: String?) -> String {
    let head = String(decoding: data.prefix(2000), as: UTF8.self)
    let name =
      named ?? head.firstMatch(of: /charset=["']?([A-Za-z0-9_\-]+)/).map { String($0.1) } ?? "utf-8"
    let code = CFStringConvertIANACharSetNameToEncoding(name as CFString)
    if code != kCFStringEncodingInvalidId,
      let text = String(
        data: data, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(code)))
    {
      return text
    }
    return String(decoding: data, as: UTF8.self)
  }
}
