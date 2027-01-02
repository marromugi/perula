import Cards
import Foundation
import Vault

/// Holds everything the person keeps, in the one database. The files it was in before are taken over once, and only
/// when all of them come out of the new form as they went in.
public final class Keeper {
  public enum Opened {
    case ready(Keeper)
    /// As before the iPhone was unlocked. To be tried again.
    case notNow
    /// The files stay what is kept, and nothing was changed. What it says tells nothing of what is in them.
    case stays(String)
    /// The database can't be read. It was set aside and nothing is kept in the new one.
    case lost(Keeper)
    /// Written by a newer version of the app. Nothing may be written.
    case newer
  }

  private let vault: Vault
  private var cupboard: Cupboard
  /// The files were taken over just now.
  public private(set) var isTakenOver = false
  /// Why what is kept could not be put into the form this version has. All of it is as it was, and can be used. What it
  /// says tells nothing of what is kept.
  public private(set) var trouble: String?
  public var files: KeptFiles { cupboard.files }
  public var contents: Vault.Contents { cupboard.contents }

  private init(_ vault: Vault, _ cupboard: Cupboard) {
    (self.vault, self.cupboard) = (vault, cupboard)
  }

  /// Everything it changes is written when it returns, or nothing is changed.
  public func change(_ make: (inout KeptFiles) -> Void) throws {
    var (next, new) = (cupboard, cupboard.files)
    make(&new)
    let changes = try next.change(to: new)
    if !changes.isEmpty { try vault.write(changes, in: next.contents) }
    cupboard = next
  }

  /// The same for edits to the cards themselves. What it gives takes them back.
  public func apply(_ edits: [CardEdit]) throws -> Cabinet.Done {
    var next = cupboard
    let (done, changes) = try next.apply(edits)
    if !changes.isEmpty { try vault.write(changes, in: next.contents) }
    cupboard = next
    return done
  }
  public func undo(_ done: Cabinet.Done) throws {
    var next = cupboard
    let changes = try next.undo(done)
    if !changes.isEmpty { try vault.write(changes, in: next.contents) }
    cupboard = next
  }

  // MARK: Opening

  /// How long the files are there after they were taken over.
  private static let days = 30.0

  /// `folder` is where the files are. The database goes into one of its own in there.
  public static func open(
    in folder: URL, now: Date = .now, group: @escaping Cupboard.Group
  ) -> Opened {
    let place = Shelter(folder)
    let isNew = !place.isThere(place.vault)
    if isNew {
      let old: OldFiles
      do { old = try OldFiles(folder) } catch let error as OldFiles.Unread {
        return .stays("\(error.name) can't be read")
      } catch { return .notNow }
      do {
        try place.make()
        if let trouble = try take(old, into: place, group) { return .stays(trouble) }
      } catch let error as VaultError {
        return .stays(error.description)
      } catch {
        // Its words may name the folder.
        return .stays("\((error as NSError).domain) \((error as NSError).code)")
      }
    }
    do {
      let keeper = try opened(place, group)
      keeper.isTakenOver = isNew
      // What can't be cleared away now is the next time.
      try? place.tidy(folder, now: now, days: days)
      return .ready(keeper)
    } catch let error as VaultError {
      switch error.kind {
      case .failed: return .notNow
      case .newer: return .newer
      case .broken: break
      }
    } catch is DecodingError {
      // What was written can't be made out, which is as if it could not be read.
    } catch { return .notNow }
    do {
      try place.setAside(now)
      let vault = try Vault(at: place.vault)
      try vault.replace(with: KeptFiles().moved { group($0, [:]) })
      return .lost(try opened(place, group))
    } catch { return .notNow }
  }

  private static func opened(_ place: Shelter, _ group: @escaping Cupboard.Group) throws -> Keeper {
    let vault = try Vault(at: place.vault)
    guard let contents = try vault.contents() else {
      throw VaultError(kind: .broken, description: "Nothing was ever put in")
    }
    var cupboard = try Cupboard(contents, group: group)
    let left = cupboard.left
    if !left.isEmpty {
      cupboard.clear(left)
      try vault.write(left, in: cupboard.contents)
    }
    let keeper = Keeper(vault, cupboard)
    do {
      try keeper.reform(place, before: place.unshaped) { try $0.reshape() }
      try keeper.reform(place, before: place.unparted) { try $0.partMemos() }
    } catch let error as Cupboard.Unlike {
      keeper.trouble = "not the same again: \(error.names.joined(separator: ", "))"
    } catch let error as VaultError { keeper.trouble = error.description } catch {
      keeper.trouble = "\((error as NSError).domain) \((error as NSError).code)"
    }
    return keeper
  }
  /// Tried on a copy first, and only when that comes out the same is it done.
  private func reform(
    _ place: Shelter, before copy: URL, _ make: (inout Cupboard) throws -> Vault.Changes?
  ) throws {
    var next = cupboard
    guard let changes = try make(&next) else { return }
    try place.clear(copy)
    try Vault(at: copy).replace(with: cupboard.contents)
    try place.clear(place.making)
    try Vault(at: place.making).replace(with: cupboard.contents)
    try Vault(at: place.making).write(changes, in: next.contents)
    for (url, was) in [(copy, cupboard), (place.making, next)] {
      let back = try Vault(at: url).contents()
      var other =
        try back.map { try KeptFiles($0).evened.different(from: was.files.evened) } ?? ["all"]
      if let back, back.articles != was.contents.articles { other.append("articles") }
      guard other.isEmpty else { throw Cupboard.Unlike(names: other) }
    }
    try place.clear(place.making)
    try vault.write(changes, in: next.contents)
    cupboard = next
  }

  /// What went wrong, or nothing. Until the last step the files are what is kept.
  private static func take(
    _ old: OldFiles, into place: Shelter, _ group: @escaping Cupboard.Group
  ) throws -> String? {
    try place.copy(old.data)
    try place.clear(place.making)
    // Closed before it is read again, so that it is read from the disk.
    try Vault(at: place.making).replace(
      with: old.files.moved { group($0, old.files.called) })
    let back = try Vault(at: place.making).contents().map { try KeptFiles($0).evened }
    let other = back.map { $0.different(from: old.files.evened) } ?? ["all"]
    guard other.isEmpty else {
      try place.clear(place.making)
      return "not the same again: \(other.joined(separator: ", "))"
    }
    // What is still beside it would be left behind.
    guard !place.isThere(place.beside(place.making, "-wal")) else {
      return "not closed"
    }
    try FileManager.default.moveItem(at: place.making, to: place.vault)
    return nil
  }
}

extension KeptFiles {
  /// The names of what is not the same.
  func different(from other: KeptFiles) -> [String] {
    [
      ("items", items == other.items), ("projects", projects == other.projects),
      ("notebooks", notebooks == other.notebooks), ("arrivals", arrivals == other.arrivals),
      ("places", places == other.places), ("pockets", pockets == other.pockets),
      ("called", called == other.called), ("days", days == other.days),
      ("remembered", remembered == other.remembered),
    ].filter { !$0.1 }.map(\.0)
  }
}

/// The files as the versions before wrote them.
private struct OldFiles {
  struct Unread: Error { var name: String }
  private(set) var files = KeptFiles()
  private(set) var data: [String: Data] = [:]

  init(_ folder: URL) throws {
    func read<T: Decodable>(_ name: String, _ usual: T) throws -> T {
      let url = folder.appending(path: "\(name).json")
      guard FileManager.default.fileExists(atPath: url.path) else { return usual }
      let found = try Data(contentsOf: url)
      data[name] = found
      do { return try JSONDecoder().decode(T.self, from: found) } catch { throw Unread(name: name) }
    }
    files.items = try read("kept", [])
    files.projects = try read("projects", ProjectsFile())
    files.notebooks = try read("notebooks", NotebooksFile())
    files.arrivals = try read("arrivals", ArrivalsFile(arrivals: [])).arrivals
    files.places = try read("places", [])
    files.pockets = try read("pockets", PocketsFile())
    files.called = try read("shelves", [:])
    files.days = try read("days", DaysFile())
    files.remembered = try read("remembered", Remembered())
  }
}

/// The folder of the database.
private struct Shelter {
  private let folder: URL
  var vault: URL { folder.appending(path: "kept.sqlite") }
  var making: URL { folder.appending(path: "making.sqlite") }
  /// A copy of all there was before the shops were put on their things.
  var unshaped: URL { folder.appending(path: "unshaped.sqlite") }
  /// The same from before each memo was a card of its own.
  var unparted: URL { folder.appending(path: "unparted.sqlite") }
  private var before: URL { folder.appending(path: "before") }
  init(_ folder: URL) { self.folder = folder.appending(path: "cards") }

  func isThere(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
  func beside(_ url: URL, _ end: String) -> URL {
    url.deletingLastPathComponent().appending(path: url.lastPathComponent + end)
  }

  /// Whatever SQLite puts beside the database is protected as its folder is.
  func make() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    #if os(iOS)
      try FileManager.default.setAttributes(
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
        ofItemAtPath: folder.path)
    #endif
    #if canImport(Darwin)
      var url = folder, values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
    #endif
  }
  func clear(_ url: URL) throws {
    for file in [url, beside(url, "-wal"), beside(url, "-shm")] where isThere(file) {
      try FileManager.default.removeItem(at: file)
    }
  }
  func setAside(_ now: Date) throws {
    for file in [vault, beside(vault, "-wal"), beside(vault, "-shm")] where isThere(file) {
      let name = "unread-\(Int(now.timeIntervalSince1970))-\(file.lastPathComponent)"
      try FileManager.default.moveItem(at: file, to: folder.appending(path: name))
    }
  }

  func copy(_ data: [String: Data]) throws {
    if isThere(before) { try FileManager.default.removeItem(at: before) }
    try FileManager.default.createDirectory(at: before, withIntermediateDirectories: true)
    for (name, data) in data {
      try data.write(to: before.appending(path: "\(name).json"), options: .atomic)
    }
  }
  /// Takes away the files that were taken over, and their copies once enough days went by. A file that is no longer
  /// as it was copied is an older version's, and stays.
  func tidy(_ files: URL, now: Date, days: Double) throws {
    for copy in [unshaped, unparted] {
      if let made = try made(copy), now.timeIntervalSince(made) > days * 86400 { try clear(copy) }
    }
    guard isThere(before) else { return }
    for copy in try FileManager.default.contentsOfDirectory(
      at: before, includingPropertiesForKeys: nil)
    {
      let old = files.appending(path: copy.lastPathComponent)
      if isThere(old), try Data(contentsOf: old) == Data(contentsOf: copy) {
        try FileManager.default.removeItem(at: old)
      }
    }
    if let made = try made(before), now.timeIntervalSince(made) > days * 86400 {
      try FileManager.default.removeItem(at: before)
    }
  }
  private func made(_ url: URL) throws -> Date? {
    guard isThere(url) else { return nil }
    return try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
  }
}
