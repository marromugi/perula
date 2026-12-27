import Foundation

/// Has iOS carry what is sent, which goes on while the app is closed. What comes back may wake an app started anew.
final class Courier: NSObject {
  /// What has to be known again when the reply comes.
  struct Label: Codable, Equatable {
    let picture: UUID, round: Int, sent: Date
    /// The file whose bytes are sent.
    var file: String { "\(picture.uuidString)-\(round).json" }
  }
  struct Reply {
    let status: Int, type: String?, body: Data
  }
  static let name = "com.marromugi.perula.handed"

  private let came: (Label, Result<Reply, URLError>, URLRequest?) -> Void
  private let isThrough: () -> Void
  private var parts: [Int: Data] = [:]
  private static let folder = URL.applicationSupportDirectory.appending(path: "sending")
  private lazy var session: URLSession = {
    let ways = URLSessionConfiguration.background(withIdentifier: Self.name)
    ways.sessionSendsLaunchEvents = true
    ways.isDiscretionary = false
    // iOS sends again what got no reply in time, and each sending counts as one of the day's.
    ways.timeoutIntervalForRequest = 300
    ways.timeoutIntervalForResource = 86400
    return URLSession(configuration: ways, delegate: self, delegateQueue: .main)
  }()

  /// `isThrough` is called once all that came while the app was closed has been handed to `came`.
  init(
    came: @escaping (Label, Result<Reply, URLError>, URLRequest?) -> Void,
    isThrough: @escaping () -> Void
  ) {
    (self.came, self.isThrough) = (came, isThrough)
  }

  /// Those still on their way, or whose end iOS has yet to tell of. What was written for any other is deleted.
  func carried() async -> [Label] {
    // One that ended while the app was closed may be in no list until iOS has told of it, and must not be sent twice.
    for _ in 0..<20 {
      if await lost().isEmpty { break }
      try? await Task.sleep(for: .milliseconds(100))
    }
    for name in await lost() {
      try? FileManager.default.removeItem(at: Self.folder.appending(path: name))
    }
    // One whose end was told stays in the list while others are on their way. Its file is gone.
    return await labels().filter {
      FileManager.default.fileExists(atPath: Self.folder.appending(path: $0.file).path)
    }
  }
  func labels() async -> [Label] { await session.allTasks.compactMap { Self.label($0) } }
  private func lost() async -> [String] {
    let wanted = Set(await labels().map(\.file))
    let files = (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? []
    return files.filter { !wanted.contains($0) }
  }

  func carry(_ request: URLRequest, _ body: Data, as label: Label) throws {
    try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
    var file = Self.folder.appending(path: label.file), values = URLResourceValues()
    try body.write(
      to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    values.isExcludedFromBackup = true
    try file.setResourceValues(values)
    let task = session.uploadTask(with: request, fromFile: file)
    task.taskDescription = String(decoding: try JSONEncoder().encode(label), as: UTF8.self)
    task.resume()
  }

  func callOff(_ picture: UUID) async {
    for task in await session.allTasks where Self.label(task)?.picture == picture { task.cancel() }
  }

  private static func label(_ task: URLSessionTask) -> Label? {
    task.taskDescription.flatMap { try? JSONDecoder().decode(Label.self, from: Data($0.utf8)) }
  }

  private func ended(_ task: URLSessionTask, _ error: (any Error)?) {
    let body = parts.removeValue(forKey: task.taskIdentifier) ?? Data()
    guard let label = Self.label(task) else { return }
    try? FileManager.default.removeItem(at: Self.folder.appending(path: label.file))
    if let response = task.response as? HTTPURLResponse, error == nil {
      let type = response.value(forHTTPHeaderField: "Content-Type")
      came(
        label, .success(.init(status: response.statusCode, type: type, body: body)),
        task.originalRequest)
    } else {
      came(label, .failure(error as? URLError ?? URLError(.unknown)), task.originalRequest)
    }
  }
}

// Called on the main queue, as the session was told.
extension Courier: URLSessionDataDelegate {
  nonisolated func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data
  ) {
    MainActor.assumeIsolated { parts[dataTask.taskIdentifier, default: Data()].append(data) }
  }
  nonisolated func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    MainActor.assumeIsolated { ended(task, error) }
  }
  nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    MainActor.assumeIsolated { isThrough() }
  }
}
