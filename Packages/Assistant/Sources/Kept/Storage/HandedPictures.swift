import Foundation

/// A picture that was handed over, until the person has heard what came of it.
public struct HandedPicture: Codable, Identifiable, Equatable {
  public enum State: Codable, Equatable {
    case waiting
    case asking(Question)
    case unread
    case done(Outcome)
  }
  /// What is asked before anything of it is kept.
  public enum Question: Codable, Equatable {
    /// Whether the amount is right, which is not among the words of the picture.
    case isAmount(Field.ID)
    case amount(Field.ID)
    /// Whether the day is right, which is still to come.
    case isDay(Field.ID)
    /// Whether it is the same as an entry with its moment and its amount.
    case isSame(Entry.ID)
    case makeNotebook
    /// Whether it is to go into a notebook that others see.
    case isSeen
    /// What to do with it, with what Claude said when it said something.
    case what(String?)
  }
  public enum Outcome: String, Codable {
    /// In a notebook, as the entry with the id of the picture.
    case entry
    /// Its words among the kept things, as the one with the id of the picture.
    case words
    case dropped
  }
  /// How far word of its state has come.
  public enum News: String, Codable { case fresh, notified, seen }

  public let id: UUID
  public let at: Date
  public internal(set) var request: String?
  /// The words the iPhone found in it.
  public internal(set) var words: String?
  /// The notebook the person chose for it. It alone is offered when the picture is read.
  public internal(set) var notebook: Notebook.ID?
  public internal(set) var state = State.waiting
  public internal(set) var news = News.fresh
  /// Counts the times it was given back to be read. What is told of an earlier one comes too late.
  public internal(set) var round = 0
  var tries = 0
  var next: Date?
  /// What was read, not in a notebook yet.
  public internal(set) var entry: Entry?
  /// The currency of the lines in `entry`, which hold only numbers.
  var currency: String?
  /// The notebook to make for it, if the person wants it.
  public internal(set) var proposed: Notebook?
  var answered: [Question] = []

  init(id: UUID, at: Date, request: String? = nil) {
    (self.id, self.at, self.request) = (id, at, request)
  }

  /// The name of its file. A file found without its picture in the list can be put back by it.
  public var file: String { Self.file(id) }
  public static func file(_ id: UUID) -> String { "\(id.uuidString).jpg" }
  static func id(ofFile name: String) -> UUID? {
    name.hasSuffix(".jpg") ? UUID(uuidString: String(name.dropLast(4))) : nil
  }
}

/// `handed.json`: the pictures in the order they were handed over.
///
/// What a change here also changes elsewhere is written first, and this file last. `resume` puts right what a stop in
/// between leaves. A picture's own file is written before its place in this list, and deleted after it is done.
///
/// These files have a folder of their own. The notebooks' folder needs a copy, under the same name, before the entry is
/// written: `resume` has the first one deleted as soon as there is an entry.
public struct HandedPictures: Codable, Equatable {
  public internal(set) var all: [HandedPicture] = []
  /// When the last reading was sent that the server refused because the day's are used up.
  var usedUp: Date?

  public init() {}

  /// Adds the picture whose file was just written.
  public mutating func hand(_ id: UUID, request: String? = nil, now: Date = .now) {
    guard let index = index(id) else {
      all.append(.init(id: id, at: now, request: request)); return
    }
    all[index].request = request
  }

  /// Keeps the words found in it, which are needed again when its reading comes back, maybe to an app started anew.
  public mutating func found(_ words: String, in id: HandedPicture.ID) {
    guard let index = index(id), all[index].state == .waiting else { return }
    all[index].words = words
  }

  /// Puts right what a stop between two writes left. Gives the names of the files to delete.
  ///
  /// `files` holds every file in the folder of the pictures, with when it was made. Not to be called when the folder
  /// or one of the lists could not be read, as while the iPhone is locked: what seems to be missing is taken for lost.
  public mutating func resume(files: [String: Date], books: NotebooksFile, items: [KeptItem])
    -> [String]
  {
    let entries = Set(books.entries.map(\.id)), kept = Set(items.map(\.id))
    var spare: [String] = []
    for (name, made) in files {
      guard let id = HandedPicture.id(ofFile: name), index(id) == nil else { continue }
      if entries.contains(id) || kept.contains(id) {
        spare.append(name)
      } else {
        all.append(.init(id: id, at: made))
      }
    }
    all.sort { $0.at < $1.at }
    for index in all.indices {
      if case .done = all[index].state { continue }
      if entries.contains(all[index].id) {
        all[index].finish(.entry, news: .fresh)
      } else if kept.contains(all[index].id) {
        all[index].finish(.words, news: .seen)
      } else if all[index].state == .waiting, files[all[index].file] == nil {
        all[index].become(.unread)
      }
    }
    spare += all.filter { $0.isDone && files[$0.file] != nil }.map(\.file)
    all.removeAll { $0.isDone && $0.news == .seen && files[$0.file] == nil }
    return spare.sorted()
  }

  func index(_ id: HandedPicture.ID) -> Int? { all.firstIndex { $0.id == id } }
}

extension HandedPicture {
  var isDone: Bool { if case .done = state { true } else { false } }

  /// Goes into a state the person has not heard of.
  mutating func become(_ state: State) { (self.state, news) = (state, .fresh) }

  /// Holds nothing more of what was read: it is kept elsewhere, or not at all.
  mutating func finish(_ outcome: Outcome, news: News) {
    (state, self.news) = (.done(outcome), news)
    (request, words, entry, currency, proposed, answered) = (nil, nil, nil, nil, nil, [])
  }
}
