// Waits until App Store Connect has processed a build, and says how it ended.
// Run by scripts/testflight, which sets ASC_KEY_ID and ASC_ISSUER_ID.
//
//   swift scripts/testflight-status.swift BUILD MINUTES
import CryptoKit
import Foundation

struct Failure: Error, CustomStringConvertible {
  let description: String
}

struct Page<Attributes: Decodable>: Decodable {
  struct Item: Decodable {
    let id: String
    let attributes: Attributes
  }
  let data: [Item]
}

struct AppAttributes: Decodable { let bundleId: String }
struct BuildAttributes: Decodable { let processingState: String }

struct Connect {
  let keyID: String
  let issuerID: String
  let key: P256.Signing.PrivateKey

  init(environment: [String: String]) throws {
    guard let keyID = environment["ASC_KEY_ID"], let issuerID = environment["ASC_ISSUER_ID"] else {
      throw Failure(description: "ASC_KEY_ID and ASC_ISSUER_ID are not set")
    }
    let file = FileManager.default.homeDirectoryForCurrentUser
      .appending(path: ".appstoreconnect/private_keys/AuthKey_\(keyID).p8")
    self.keyID = keyID
    self.issuerID = issuerID
    key = try P256.Signing.PrivateKey(pemRepresentation: String(contentsOf: file, encoding: .utf8))
  }

  func token() throws -> String {
    let now = Int(Date().timeIntervalSince1970)
    let header = try JSONSerialization.data(
      withJSONObject: ["alg": "ES256", "kid": keyID, "typ": "JWT"])
    let claims = try JSONSerialization.data(
      withJSONObject: ["iss": issuerID, "iat": now, "exp": now + 300, "aud": "appstoreconnect-v1"])
    let body = "\(encode(header)).\(encode(claims))"
    return "\(body).\(encode(try key.signature(for: Data(body.utf8)).rawRepresentation))"
  }

  func encode(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  func get<Attributes: Decodable>(
    _ path: String, _ query: [String: String]
  ) async throws -> [Page<Attributes>.Item] {
    var parts = URLComponents()
    parts.scheme = "https"
    parts.host = "api.appstoreconnect.apple.com"
    parts.path = path
    parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
    guard let url = parts.url else { throw Failure(description: "no URL for \(path)") }
    var request = URLRequest(url: url)
    request.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let status = (response as? HTTPURLResponse)?.statusCode else {
      throw Failure(description: "App Store Connect sent no HTTP answer for \(path)")
    }
    guard status == 200 else {
      throw Failure(description: "App Store Connect answered \(path) with HTTP \(status)")
    }
    return try JSONDecoder().decode(Page<Attributes>.self, from: data).data
  }
}

func run() async throws {
  let arguments = CommandLine.arguments
  guard arguments.count == 3, let minutes = Double(arguments[2]) else {
    throw Failure(description: "usage: testflight-status.swift BUILD MINUTES")
  }
  let build = arguments[1]
  let connect = try Connect(environment: ProcessInfo.processInfo.environment)
  let bundleID = "com.marromugi.perula"
  let apps: [Page<AppAttributes>.Item] = try await connect.get(
    "/v1/apps", ["filter[bundleId]": bundleID])
  // The filter also matches longer identifiers that start the same way.
  guard let app = apps.first(where: { $0.attributes.bundleId == bundleID }) else {
    throw Failure(description: "App Store Connect has no app \(bundleID)")
  }

  let deadline = Date().addingTimeInterval(minutes * 60)
  var state = "NOT_FOUND"
  repeat {
    let builds: [Page<BuildAttributes>.Item] = try await connect.get(
      "/v1/builds", ["filter[app]": app.id, "filter[version]": build])
    state = builds.first?.attributes.processingState ?? "NOT_FOUND"
    switch state {
    case "VALID":
      print("build \(build) is ready in TestFlight")
      return
    case "FAILED", "INVALID":
      throw Failure(
        description: "Apple turned build \(build) down (\(state)); the reason is in its email")
    default:
      try await Task.sleep(for: .seconds(10))
    }
  } while Date() < deadline
  throw Failure(description: "build \(build) is still \(state) after \(arguments[2]) minutes")
}

do {
  try await run()
} catch {
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(1)
}
