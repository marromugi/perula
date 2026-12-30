import Assistant
import Kept
import SwiftUI

/// Every notebook and its entries.
@Observable final class Notebooks {
  static let shared = Notebooks()
  private var kept = NotebooksFile()
  private(set) var declined: [String] {
    didSet { UserDefaults.standard.set(declined, forKey: "declinedNotebooks") }
  }
  var trouble: String?
  @ObservationIgnored private var isLoaded = false

  init() {
    declined = UserDefaults.standard.stringArray(forKey: "declinedNotebooks") ?? []
    load()
  }

  /// Takes up what could not be read while the iPhone was locked.
  func load() {
    guard !isLoaded else { return }
    switch Safekeeping.shared.read(\.notebooks) {
    case .notYet: return
    case .kept(let file):
      (kept, isLoaded) = (file, true)
      Safekeeping.clear(.records, in: Self.folder, but: pictures)
      return
    case .inFile: break
    }
    let url = file("notebooks")
    guard FileManager.default.fileExists(atPath: url.path) else { isLoaded = true; return }
    guard let data = try? Data(contentsOf: url) else { return }
    do { kept = try JSONDecoder().decode(NotebooksFile.self, from: data) } catch {
      setAside("notebooks")
      trouble = String(localized: .notebookNotLoaded)
    }
    isLoaded = true
  }
  /// Takes in what was done to the cards themselves.
  func reread() {
    guard isLoaded, case .kept(let file) = Safekeeping.shared.read(\.notebooks) else { return }
    kept = file
  }
  var all: NotebooksFile { kept }
  private func store() { if isLoaded { Safekeeping.shared.save(kept, \.notebooks, "notebooks") } }

  var isReady: Bool { isLoaded }
  var books: [Notebook] { kept.books }
  func book(_ id: Notebook.ID) -> Notebook? { kept.books.first { $0.id == id } }
  func book(named name: String) -> Notebook? { kept.books.first { $0.name == name } }
  /// The newest first.
  func entries(_ book: Notebook) -> [Entry] { kept.entries(book) }
  func doubts(_ entry: Entry, in book: Notebook) -> [Field.ID: String] {
    kept.doubts(entry, in: book).mapValues(\.words)
  }
  func entry(_ id: Entry.ID) -> Entry? { kept.entries.first { $0.id == id } }
  func entries(of project: Project.ID) -> [(entry: Entry, book: Notebook)] {
    books.flatMap { book in entries(book).filter { $0.project == project }.map { ($0, book) } }
      .sorted { $0.0.day($0.1) > $1.0.day($1.1) }
  }
  func leave(_ project: Project.ID) {
    for index in kept.entries.indices where kept.entries[index].project == project {
      kept.entries[index].project = nil
    }; store()
  }
  func entries(_ book: Notebook, in month: Date) -> [Entry] {
    entries(book).filter {
      Calendar.current.isDate($0.day(book), equalTo: month, toGranularity: .month)
    }
  }

  func make(_ book: Notebook) {
    kept.books.append(book); declined.removeAll { $0 == book.name }; store()
  }
  func change(_ book: Notebook) {
    if let index = kept.books.firstIndex(where: { $0.id == book.id }) {
      kept.books[index] = book; store()
    }
  }
  /// Changes them only if that can be written. An entry whose picture is still in `folder` takes a copy along.
  func change<T>(picturesFrom folder: URL, _ make: (inout NotebooksFile) -> T) throws -> T {
    var new = kept
    let made = make(&new)
    guard new.books != kept.books || new.entries != kept.entries else { return made }
    for name in new.entries.compactMap(\.picture) {
      let from = folder.appending(path: name)
      if FileManager.default.fileExists(atPath: from.path),
        !FileManager.default.fileExists(atPath: Self.folder.appending(path: name).path)
      {
        try Self.keep(Data(contentsOf: from), as: name)
      }
    }
    try Safekeeping.shared.put(new, \.notebooks, "notebooks")
    let ids = Set(new.entries.map(\.id)), gone = kept.entries.filter { !ids.contains($0.id) }
    drop(gone)
    kept = new
    return made
  }
  /// There now, so it is proposed again if it is ever gone.
  func want(_ name: String) { declined.removeAll { $0 == name } }
  func decline(_ name: String) { if !declined.contains(name) { declined.append(name) } }
  func put(_ entry: Entry) {
    var entry = entry
    if let book = book(entry.notebook) { entry.dropOldSplit(book) }
    if let index = kept.entries.firstIndex(where: { $0.id == entry.id }) {
      kept.entries[index] = entry
    } else {
      kept.entries.append(entry)
    }
    store()
  }
  func remove(_ entry: Entry) { drop([entry]); store() }
  func remove(_ book: Notebook) {
    Pockets.shared.forget(book.id.uuidString)
    drop(kept.entries.filter { $0.notebook == book.id }); kept.books.removeAll { $0.id == book.id };
    store()
  }
  private func drop(_ gone: [Entry]) {
    let ids = Set(gone.map(\.id))
    // As they are now: a picture may have come from the other since.
    for name in kept.entries.filter({ ids.contains($0.id) }).compactMap(\.picture) {
      try? FileManager.default.removeItem(at: Self.folder.appending(path: name))
    }
    kept.entries.removeAll { ids.contains($0.id) }
  }

  // MARK: Pictures

  private static let folder = URL.applicationSupportDirectory.appending(path: "notebooks")
  /// Takes in the picture the other sent for an entry, in place of the one before.
  func receive(_ picture: Data, as name: String, for id: Entry.ID) throws {
    guard let index = kept.entries.firstIndex(where: { $0.id == id }),
      kept.entries[index].picture != name
    else { return }
    let old = kept.entries[index].picture
    try Self.keep(picture, as: name)
    kept.entries[index].picture = name
    store()
    if let old { try? FileManager.default.removeItem(at: Self.folder.appending(path: old)) }
  }
  func place(of name: String) -> URL? {
    let url = Self.folder.appending(path: name)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }
  var pictures: Set<String> { Set(kept.entries.compactMap(\.picture)) }
  private static func keep(_ picture: Data, as name: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var url = folder.appending(path: name), values = URLResourceValues()
    try picture.write(
      to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
  }
  func picture(_ entry: Entry) -> UIImage? {
    entry.picture.flatMap { UIImage(contentsOfFile: Self.folder.appending(path: $0).path) }
  }
}
