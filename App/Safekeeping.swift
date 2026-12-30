import Foundation
import Kept

#if TESTFLIGHT
  import Assistant
  import PhoneLog
#endif

/// Where the stores read and write what the person keeps: the one database, or the files as long as they could not be
/// taken over.
final class Safekeeping {
  static let shared = Safekeeping()
  enum Found<Thing> {
    /// Not before the iPhone is unlocked. Nothing may be written either.
    case notYet
    case kept(Thing)
    /// To be read from its file, as before.
    case inFile
  }
  private enum State { case closed, open(Keeper), files }
  struct Closed: Error {}

  private var state = State.closed
  /// What was kept can't be read. It was set aside.
  private(set) var isLost = false
  #if TESTFLIGHT
    private var last: String?
  #endif
  private init() {}

  func read<Thing>(_ part: KeyPath<KeptFiles, Thing>) -> Found<Thing> {
    open()
    return switch state {
    case .closed: .notYet
    case .open(let keeper): .kept(keeper.files[keyPath: part])
    case .files: .inFile
    }
  }

  /// Written when it returns, or not at all.
  func put<Thing: Encodable>(
    _ thing: Thing, _ part: WritableKeyPath<KeptFiles, Thing>, _ name: String
  ) throws {
    switch state {
    case .closed: throw Closed()
    case .open(let keeper): try keeper.change { $0[keyPath: part] = thing }
    case .files: try write(thing, name)
    }
  }
  func save<Thing: Encodable>(
    _ thing: Thing, _ part: WritableKeyPath<KeptFiles, Thing>, _ name: String
  ) {
    do { try put(thing, part, name) } catch {
      assertionFailure("could not save \(name): \(error)")
    }
  }

  /// Does edits to the cards themselves, after which the stores have to read them again. Nothing as long as all is
  /// still in the files.
  var keeper: Keeper? { if case .open(let keeper) = state { keeper } else { nil } }
  static func reread() {
    Projects.shared.reread()
    Notebooks.shared.reread()
    Bag.shared.reread()
  }

  // MARK: Pictures of what was taken away

  /// They stay until the app is started anew, so that what they are of can come back.
  enum Pictures: String { case things = "leftPictures.things", records = "leftPictures.records" }
  static func leave(_ names: [String], of what: Pictures) {
    guard !names.isEmpty else { return }
    let all = Set(UserDefaults.standard.stringArray(forKey: what.rawValue) ?? []).union(names)
    UserDefaults.standard.set(all.sorted(), forKey: what.rawValue)
  }
  static func clear(_ what: Pictures, in folder: URL, but used: Set<String>) {
    for name in UserDefaults.standard.stringArray(forKey: what.rawValue) ?? []
    where !used.contains(name) {
      try? FileManager.default.removeItem(at: folder.appending(path: name))
    }
    UserDefaults.standard.removeObject(forKey: what.rawValue)
  }

  private func open() {
    guard case .closed = state else { return }
    switch Keeper.open(in: .applicationSupportDirectory, group: { $0.group(called: $1) }) {
    case .ready(let keeper):
      state = .open(keeper)
      if keeper.isTakenOver { log("taken over") }
      if let trouble = keeper.trouble { log("stays unshaped, \(trouble)") }
    case .stays(let why):
      state = .files
      log("stays in files, \(why)")
    case .lost(let keeper):
      (state, isLost) = (.open(keeper), true)
      // What was shared of it is brought back. Told as deleted, it would go from the others too.
      UserDefaults.standard.set(true, forKey: Sharing.lost)
      log("lost")
    case .notNow: log("not now")
    case .newer: log("newer")
    }
  }
  private func log(_ words: String) {
    #if TESTFLIGHT
      // It is tried again and again until it can be read.
      if last != words { Account.log.kept(words) }
      last = words
    #endif
  }
}
