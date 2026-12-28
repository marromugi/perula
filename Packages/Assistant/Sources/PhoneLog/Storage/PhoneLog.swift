import Foundation
import Synchronization

/// What happened in the app, in full, in a file on this iPhone that leaves it only when the person shares it.
public final class PhoneLog: Sendable {
  private struct State {
    /// What could not be written yet, as while the iPhone is locked.
    var unwritten: [Entry] = []
    var talk = Talk()
    /// The person deleted their conversations, and what the log has of them could not be deleted yet.
    var owesForgetting = false
    var expiredAt = Date.distantPast
  }

  /// The conversation as it was before the person deleted it, or after. What belongs to an earlier one is not kept.
  struct Talk: Equatable, Sendable { fileprivate var number = 0 }

  private static let kept: TimeInterval = 30 * 24 * 60 * 60
  private static let betweenExpiries: TimeInterval = 60 * 60

  private let folder: URL
  private let build: String
  private let now: @Sendable () -> Date
  private let report: @Sendable (any Error) -> Void
  private let state = Mutex(State())

  private var file: URL { folder.appending(path: "log.jsonl") }

  /// `report` hears of what could not be kept or read.
  public init(
    folder: URL, build: String, now: @escaping @Sendable () -> Date = { .now },
    report: @escaping @Sendable (any Error) -> Void
  ) {
    self.folder = folder
    self.build = build
    self.now = now
    self.report = report
  }

  /// Deletes what is older than 30 days. For when the app opens; while it is in use, this happens by itself.
  @concurrent public func deleteOld() async { state.withLock { expire(&$0) } }

  /// Newest first.
  @concurrent public func entries() async throws -> [Entry] {
    try state.withLock { state in
      forget(&state)
      state.expiredAt = .distantPast
      expire(&state)
      return try (read().entries + state.unwritten).reversed()
    }
  }

  @concurrent public func deleteAll() async throws {
    try state.withLock { state in
      state.unwritten = []
      try removeFile()
    }
  }

  public func signInEnded(_ end: Event.SignIn) { add(.signIn(end)) }
  public func bookCompared(cards: Int, differences: [String: Int], seconds: Double) {
    add(.bookCompared(cards: cards, differences: differences, seconds: seconds))
  }
  public func bookFailed(_ error: any Error) { add(.bookFailed(LoggedError(error))) }

  var talk: Talk { state.withLock { $0.talk } }

  /// `talk` is the one that was going on when what is told began.
  func add(_ event: Event, message: UUID? = nil, in talk: Talk? = nil) {
    state.withLock { state in
      if event.holdsConversation, talk != state.talk { return }
      state.unwritten.append(
        Entry(id: UUID(), at: now(), build: build, message: message, event: event))
      forget(&state)
      expire(&state)
      do {
        try append(state.unwritten)
        state.unwritten = []
      } catch {
        report(error)
      }
    }
  }

  /// Everything goes when what was said can't be told from the rest, as while the iPhone is locked.
  func forgetConversation() {
    state.withLock { state in
      state.talk.number += 1
      state.unwritten.removeAll { $0.event.holdsConversation }
      state.owesForgetting = true
      forget(&state)
    }
  }

  private func forget(_ state: inout State) {
    guard state.owesForgetting else { return }
    do {
      do { try keep { !$0.event.holdsConversation } } catch {
        report(error)
        try removeFile()
      }
      state.owesForgetting = false
    } catch {
      report(error)
    }
  }

  private func expire(_ state: inout State) {
    let now = now()
    guard now.timeIntervalSince(state.expiredAt) >= Self.betweenExpiries else { return }
    let oldest = now - Self.kept
    state.unwritten.removeAll { $0.at < oldest }
    do {
      try keep { $0.at >= oldest }
      state.expiredAt = now
    } catch {
      report(error)
    }
  }

  // MARK: - The file: one entry as JSON on each line

  private func read() throws -> (entries: [Entry], isWhole: Bool) {
    let data: Data
    do {
      data = try Data(contentsOf: file)
    } catch  where Self.isMissing(error) {
      return ([], true)
    }
    let lines = data.split(separator: UInt8(ascii: "\n"))
    // A line can be cut short when the app ends while writing it.
    let entries = lines.compactMap { line in
      do { return try Self.decoder.decode(Entry.self, from: line) } catch {
        report(error)
        return nil
      }
    }
    return (entries, entries.count == lines.count)
  }

  /// Writes the file anew without the entries that are not to be kept, and without what can't be read as one.
  private func keep(_ isKept: (Entry) -> Bool) throws {
    let (entries, isWhole) = try read()
    let kept = entries.filter(isKept)
    guard !isWhole || kept.count < entries.count else { return }
    #if canImport(Darwin)
      try Self.lines(kept).write(to: file, options: [.atomic, .completeFileProtection])
    #else
      try Self.lines(kept).write(to: file, options: .atomic)
    #endif
  }

  private func append(_ entries: [Entry]) throws {
    let lines = try Self.lines(entries)
    do {
      try write(lines)
    } catch  where Self.isMissing(error) {
      try createFile()
      try write(lines)
    }
  }

  private func write(_ lines: Data) throws {
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: lines)
    try handle.close()
  }

  /// Not in backups, and unreadable while the iPhone is locked.
  private func createFile() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    #if canImport(Darwin)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      var folder = folder
      try folder.setResourceValues(values)
      try Data().write(to: file, options: [.withoutOverwriting, .completeFileProtection])
    #else
      try Data().write(to: file, options: .withoutOverwriting)
    #endif
  }

  private func removeFile() throws {
    do { try FileManager.default.removeItem(at: file) } catch  where Self.isMissing(error) {}
  }

  private static func isMissing(_ error: any Error) -> Bool {
    [.fileNoSuchFile, .fileReadNoSuchFile].contains((error as? CocoaError)?.code)
  }

  /// Each line starts with its line break, so that one cut short spoils no other.
  private static func lines(_ entries: [Entry]) throws -> Data {
    try entries.reduce(into: Data()) { data, entry in
      data.append(UInt8(ascii: "\n"))
      data.append(try JSONEncoder().encode(entry))
    }
  }

  private static let decoder = JSONDecoder()
}
