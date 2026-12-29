import Foundation
import Kept

/// Carries sealed words to the server and back.
struct Link {
  enum Failure: Error { case offline, refused(Int) }
  struct Meeting: Decodable {
    var host: String, guest: String?, opening: String?, space: String?, ends: String
  }
  struct Entries: Decodable {
    struct Entry: Decodable { var seq: Int, id: String, isMine: Bool, sealed: String }
    var entries: [Entry], hasMore: Bool, isEnded: Bool
  }
  struct Room: Decodable {
    struct Entry: Decodable { var seq: Int, id: String, by: Int, at: String, sealed: String }
    var people: [KeptRoom.Member], entries: [Entry], hasMore: Bool
  }
  let server: URL
  let token: String
  private static let session: URLSession = {
    let settings = URLSessionConfiguration.ephemeral
    settings.timeoutIntervalForRequest = 15
    return URLSession(configuration: settings)
  }()

  @discardableResult func call(_ method: String, _ path: String, _ body: (any Encodable)? = nil)
    async throws(Failure) -> Data
  {
    guard let url = URL(string: "/v1/\(path)", relativeTo: server) else {
      preconditionFailure("not a path: \(path)")
    }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    if let body {
      do { request.httpBody = try JSONEncoder().encode(body) } catch {
        preconditionFailure("cannot be written down: \(error)")
      }
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (status, data) = try await answer(to: request)
    guard 200..<300 ~= status else { throw .refused(status) }
    return data
  }
  private func answer(to request: URLRequest) async throws(Failure) -> (Int, Data) {
    do {
      let (data, response) = try await Self.session.data(for: request)
      return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    } catch { throw .offline }
  }
  /// Leaves a sealed picture for this person. False when there is no more room for theirs.
  func leave(_ picture: Data, as id: String) async throws(Failure) -> Bool {
    struct Problem: Decodable { var code: String }
    guard let url = URL(string: "/v1/pictures/\(id)", relativeTo: server) else {
      preconditionFailure("not an id: \(id)")
    }
    var request = URLRequest(url: url)
    (request.httpMethod, request.httpBody) = ("PUT", picture)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    let (status, data) = try await answer(to: request)
    if status == 409, (try? JSONDecoder().decode(Problem.self, from: data))?.code == "full" {
      return false
    }
    guard 200..<300 ~= status else { throw .refused(status) }
    return true
  }
  func read<T: Decodable>(_ path: String, as type: T.Type) async throws(Failure) -> T {
    let data = try await call("GET", path)
    do { return try JSONDecoder().decode(type, from: data) } catch { throw .refused(0) }
  }
}
