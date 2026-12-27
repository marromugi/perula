import Foundation
import Testing
import Together

@testable import Kept

/// The files in `Files`, except `car.json`, `drives.json`, `handed.json` and `together-pictures.json`, were written with the types of build 20261225.122450, the last one sent before these took over.
/// The people who have that build keep everything only as long as these pass.
struct StoredFilesTests {
  private func file(_ name: String, _ kind: String = "json") throws -> Data {
    let url = try #require(
      Bundle.module.url(forResource: name, withExtension: kind, subdirectory: "Files"))
    return try Data(contentsOf: url)
  }
  private func id(_ number: Int) throws -> UUID {
    try #require(UUID(uuidString: String(format: "AAAAAAAA-0000-4000-8000-%012d", number)))
  }
  private let then = Date(timeIntervalSinceReferenceDate: 788_000_000)

  /// Anything in the file that is not in what is written back was lost on the way.
  private func keepsAll<T: Codable>(of name: String, as type: T.Type) throws -> T {
    let old = try file(name)
    let read = try JSONDecoder().decode(type, from: old)
    let again = try JSONEncoder().encode(read)
    #expect(try tree(again) == tree(old), "\(name)")
    return read
  }
  private func tree(_ data: Data) throws -> String {
    try JSONDecoder().decode(Tree.self, from: data).text
  }

  @Test func projects() throws {
    let read = try keepsAll(of: "projects", as: ProjectsFile.self)
    #expect(read.projects.map(\.name) == ["春の結婚式", "夏の旅行"])
    #expect(read.projects.map(\.isPutAway) == [false, true])
    #expect(read.projects[0].day == then.addingTimeInterval(86400 * 90))
    let deed = read.deeds[0]
    #expect(deed.facts.map(\.source) == [.written, .theirs] && deed.sign == .added)
    #expect(deed.undo == .init(before: ["name": "a"], changed: ["name"], after: ["name": "b"]))
  }

  @Test func keptThings() throws {
    let read = try keepsAll(of: "kept", as: [KeptItem].self)
    #expect(read.map(\.state) == [.found, .settled, .waiting])
    #expect(read.map(\.name) == ["川辺のホール", "席順を考える", nil])
    #expect(read[0].filed?.text(Filed.cost) == "60 名で 380 万円から")
    #expect(read[0].shops.first?.latitude == 35.1 && read[0].shelf == "行きたい所")
    #expect(!read[0].hasOwnPicture && read[2].hasOwnPicture)
  }

  @Test func notebooks() throws {
    let read = try keepsAll(of: "notebooks", as: NotebooksFile.self)
    let book = try #require(read.books.first)
    #expect(book.isMoney && book.shown.count == 3 && book.fields.count == 4)
    let entry = read.entries[0]
    #expect(try entry.values[id(33)] == Value(text: "2480 JPY", source: .guessed))
    #expect(entry.items?.map(\.price) == [238, 2242] && entry.split?.map(\.name) == ["自分", "ハル"])
    #expect(try entry.project == id(1))
  }

  @Test func arrivalsWithoutTheMadeUpOnes() throws {
    let read = try JSONDecoder().decode(ArrivalsFile.self, from: file("arrivals"))
    #expect(read.arrivals.map(\.title) == ["式場の下見", "鍵", "いつか"])
    #expect(read.arrivals.map(\.cue) == [.time, .home, .undecided])
    #expect(read.arrivals[0].starts == then.addingTimeInterval(3600))
    #expect(read.arrivals[1].answer == .yes && read.arrivals[2].wish == "行く")
    #expect(try tree(JSONEncoder().encode(read)) == tree(file("arrivals-kept")))
  }

  /// Only the made-up ones had something there.
  @Test func anEmptyOfferIsNoOffer() throws {
    let old = String(decoding: try JSONEncoder().encode([Arrival(title: "鍵")]), as: UTF8.self)
    let written = old.replacing("[{", with: #"[{"offer":null,"#, maxReplacements: 1)
    let read = try JSONDecoder().decode(ArrivalsFile.self, from: Data(written.utf8))
    #expect(read.arrivals.map(\.title) == ["鍵"])
  }

  @Test func placesAndStays() throws {
    #expect(try keepsAll(of: "places", as: [Place].self).map(\.inside) == [true, nil])
    let stays = try keepsAll(of: "stays", as: Stays.self)
    #expect(stays.all.map(\.name) == ["公園", nil] && stays.gone == [then])
  }

  /// Written by the first version that kept drives.
  @Test func drives() throws {
    let read = try keepsAll(of: "drives", as: Drives.self)
    let day = DateInterval(start: then, duration: 86400)
    let drives = read.on(day, stays: Stays(), now: then.addingTimeInterval(8000))
    #expect(drives.map(\.from) == [0, 3600, 7200].map(then.addingTimeInterval))
    #expect(
      drives.map(\.end) == [
        .at(then.addingTimeInterval(1680)), .at(then.addingTimeInterval(4200)), .unknown,
      ])
  }

  /// In the form of the first version that kept it.
  @Test func whatTheCarToldLast() throws {
    #expect(try keepsAll(of: "car", as: CarSignal.self) == .init(kind: .stopped, at: then))
    let started = try JSONEncoder().encode(CarSignal(kind: .started, at: then))
    #expect(String(decoding: started, as: UTF8.self).contains(#""started""#))
  }

  /// In the form of the first version that kept pictures handed over.
  @Test func picturesHandedOver() throws {
    let read = try keepsAll(of: "handed", as: HandedPictures.self)
    #expect(
      try read.all.map(\.state) == [
        .waiting, .asking(.isAmount(id(33))), .asking(.amount(id(33))), .asking(.isSame(id(35))),
        .asking(.makeNotebook), .asking(.what("何の写真？")), .asking(.what(nil)), .unread,
        .done(.entry), .done(.words), .done(.dropped), .asking(.isSeen),
      ])
    #expect(read.all.prefix(2).map(\.news) == [.fresh, .notified] && read.all[9].news == .seen)
    #expect(try read.all[0].file == "\(id(60)).jpg" && read.all[0].notebook == id(30))
    #expect(try read.all[1].entry?.values[id(33)]?.text == "2840 JPY")
    #expect(read.all[4].proposed?.name == "読書" && read.all[0].at == then)
  }

  @Test func conversations() throws {
    let read = try keepsAll(of: "talks", as: [String: KeptTalk].self)
    #expect(try read.keys.sorted() == ["all", "project \(id(1))"])
    let talk = try #require(read["project \(id(1))"])
    #expect(try talk.messages.map(\.id) == [0, 1, 2, 3, 4] && talk.numbers == [id(10): 3])
    #expect(talk.earlier.map(\.answer) == ["ここ"] && talk.at == then)
    guard case .said("どこがいい？", "結婚式") = talk.messages[0].kind,
      case .found(let found) = talk.messages[1].kind,
      case .answer(let bits) = talk.messages[2].kind,
      case .note("予定に入れたよ", "下見") = talk.messages[3].kind
    else {
      Issue.record("not what was said")
      return
    }
    #expect(
      try found == [.kept(id(10)), .arrival(id(20)), .entry(id(35)), .event("歯医者", then)])
    guard bits.count == 5, case .piece(let piece) = bits[2], case .tool(let tool) = bits[3] else {
      Issue.record("not the answer")
      return
    }
    #expect(piece.buttons.map(\.text) == ["下見を入れる"] && tool.state == "s" && tool.pressed == "p")
  }

  @Test func whatIOSTold() throws {
    let read = try keepsAll(of: "entries", as: [LogEntry].self)
    #expect(
      read.map(\.kind) == [.left, .entered, .stayed, .moved, .refreshed, .launched, .failed])
    #expect(read.compactMap(\.answer) == LogEntry.Answer.allCases && read[0].place == "家")
  }

  @Test func whatTheShareSheetLeft() throws {
    let drop = try keepsAll(of: "drop", as: Drop.self)
    #expect(try drop.id == id(50) && drop.project == id(1) && drop.isClosed)
    #expect(drop.preview?.words == "川のそば" && drop.pictures == ["0.jpg"] && drop.note == "春に")
    #expect(try keepsAll(of: "choices", as: [Drop.Choice].self).map(\.name) == ["春の結婚式"])
  }

  @Test func namesOfTheShelves() throws {
    #expect(try keepsAll(of: "shelves", as: [String: String].self) == ["place": "行きたい所"])
  }

  @Test func whatIsShared() throws {
    let read = try keepsAll(of: "together", as: TogetherFile.self)
    #expect(read.companions.map(\.name) == ["ハル", "Claude Code"])
    #expect(read.companions.map(\.agent?.canWrite) == [nil, true] && read.leaving == ["gone1"])
    let space = read.spaces[0]
    #expect(try space.hidden == [id(12)] && space.seen == 3 && space.replica.me == "me")
    #expect(space.replica.text("project", "name") == "春の結婚式")
    #expect(read.spaces.map(\.isEnded) == [false, true])
  }
  @Test func whichPicturesAreShared() throws {
    let read = try keepsAll(of: "together-pictures", as: TogetherFile.self)
    let picture = try #require(read.pictures?.sent("hall.jpg"))
    #expect(read.spaces[0].lent == [picture.id: true] && read.spaces[0].leftAt == then)
    // What lies on the server was sealed the same way.
    let sealed = try #require(Data(base64Encoded: file("sealed-picture", "txt")))
    #expect(try picture.open(sealed) == Data("a picture".utf8))
  }

  /// A key that can't be read any more takes everything shared with it.
  @Test func keysOpenWhatWasSealedBefore() throws {
    let keys = try keepsAll(of: "keys", as: TogetherKeys.self)
    #expect(keys.host != nil && keys.guest != nil && keys.bond?.name == "ハル")
    let key = try #require(keys.keys["s1"])
    let sealed = String(decoding: try file("sealed-change", "txt"), as: UTF8.self)
    let change = try key.open(sealed, at: "space s1", as: Change.self)
    let hall = try "item:\(id(10))"
    #expect(change.item == hall && change.fields["name"] == "川辺のホール")
    let offered = String(decoding: try file("sealed-offer", "txt"), as: UTF8.self)
    let offer = try key.open(offered, at: "space c1", as: Companion.Offer.self)
    #expect(try offer.space == "s1" && offer.key == key && offer.project == id(1))
  }
}

/// The order of a set, and of the pairs a dictionary with other keys than words is written in, says nothing.
private struct Tree: Decodable {
  let text: String
  init(from decoder: any Decoder) throws {
    let one = try decoder.singleValueContainer()
    if one.decodeNil() {
      text = "null"
    } else if let it = try? one.decode(Bool.self) {
      text = "\(it)"
    } else if let it = try? one.decode(Double.self) {
      text = "\(it)"
    } else if let it = try? one.decode(String.self) {
      text = it.debugDescription
    } else if let all = try? one.decode([Tree].self) {
      text = "[\(all.map(\.text).sorted().joined(separator: ",\n"))]"
    } else {
      let all = try one.decode([String: Tree].self).map { "\($0.debugDescription): \($1.text)" }
      text = "{\(all.sorted().joined(separator: ",\n"))}"
    }
  }
}
