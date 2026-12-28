import Foundation

/// Keeps `book.json` up with the files the app reads, and compares what the book says with them. It never writes to
/// those files.
public nonisolated struct BookKeeper: Sendable {
  public struct Comparison: Equatable, Sendable {
    public var cards: Int
    /// As `KeptFiles.differences` counts them.
    public var differences: [String: Int]
  }
  /// The files the book is made of.
  public static let names: Set<String> = ["kept", "projects", "notebooks", "arrivals", "places"]

  private let folder: URL

  public init(folder: URL) { self.folder = folder }

  private func file(_ name: String) -> URL { folder.appending(path: "\(name).json") }

  /// Throws where a file is there and can't be read, as before the first unlock after a restart, and writes nothing.
  @concurrent public func keepUp() async throws -> Comparison {
    let files = KeptFiles(
      items: try read("kept") ?? [], projects: try read("projects") ?? ProjectsFile(),
      notebooks: try read("notebooks") ?? NotebooksFile(),
      arrivals: try (read("arrivals") as ArrivalsFile?)?.arrivals ?? [],
      places: try read("places") ?? [])
    var carried = try book() ?? Carried()
    let before = carried
    carried.update(files)
    let written = try JSONEncoder().encode(carried)
    if carried != before { try write(written) }
    // What counts is what will be read from the disk.
    let now = try JSONDecoder().decode(Carried.self, from: written)
    return Comparison(
      cards: now.book.reading().cards.count, differences: files.differences(from: now.files()))
  }

  private func read<T: Decodable>(_ name: String) throws -> T? {
    try data(name).map { try JSONDecoder().decode(T.self, from: $0) }
  }
  /// Nothing where the book is broken: it is made anew from the files.
  private func book() throws -> Carried? {
    try data("book").flatMap { try? JSONDecoder().decode(Carried.self, from: $0) }
  }
  private func data(_ name: String) throws -> Data? {
    do { return try Data(contentsOf: file(name)) } catch let error as CocoaError
      where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code)
    { return nil }
  }

  /// Protected as the files are, and in no backup.
  private func write(_ data: Data) throws {
    #if canImport(Darwin)
      try data.write(
        to: file("book"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      var (url, values) = (file("book"), URLResourceValues())
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
    #else
      try data.write(to: file("book"), options: .atomic)
    #endif
  }
}
