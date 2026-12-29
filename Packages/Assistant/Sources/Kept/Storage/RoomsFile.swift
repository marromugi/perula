import Foundation
import Together

/// Word from one person to another that they are asked into a conversation, sealed and sent as it is written here.
public struct RoomInvite: Codable, Equatable, Sendable {
  public var id: String
  public var room: String
  public var key: SealingKey
  public var title: String
  /// Those who are there, by the numbers the server knows them by.
  public var names: [Int: String]

  public init(
    id: String = freshID(), room: String, key: SealingKey, title: String, names: [Int: String]
  ) {
    (self.id, self.room, self.key, self.title, self.names) = (id, room, key, title, names)
  }
}

/// What one person puts into a conversation, sealed and sent as it is written here.
public struct RoomWord: Codable, Equatable, Sendable {
  /// Whose iPhone it is from.
  public var name: String
  /// Nothing when they only came in.
  public var words: String?
  /// What their agent goes by, when the words are its own.
  public var agent: String?

  public init(name: String, words: String? = nil, agent: String? = nil) {
    (self.name, self.words, self.agent) = (name, words, agent)
  }
}

/// A conversation among people, as this iPhone keeps it.
public struct KeptRoom: Codable, Identifiable, Equatable {
  public enum State: String, Codable, Sendable { case invited, coming, here, leaving, over }
  public struct Said: Codable, Identifiable, Equatable {
    public var id: String
    /// Its place among all, once the server has it.
    public var seq: Int?
    public var isMine: Bool
    public var word: RoomWord
    public var at: Date
  }
  public struct Post: Codable, Equatable {
    public var id: String
    public var word: RoomWord
  }
  /// One entry as the server gives it, opened. Nothing in `word` when it could not be.
  public struct Came {
    public var seq: Int, id: String, by: Int, at: Date, word: RoomWord?
    public init(seq: Int, id: String, by: Int, at: Date, word: RoomWord?) {
      (self.seq, self.id, self.by, self.at, self.word) = (seq, id, by, at, word)
    }
  }
  public struct Member: Codable, Equatable {
    public enum State: String, Codable, Sendable { case invited, here, left }
    public var state: State
    public var isMe: Bool
    public init(state: State, isMe: Bool) { (self.state, self.isMe) = (state, isMe) }
  }

  public var id: String
  public var title: String
  public var state: State
  /// Who asked this person in.
  public var host: String?
  /// The server has it.
  public var isMade: Bool
  /// What was said before can be read by those who are asked in now.
  public var showsEarlier: Bool
  /// To be asked in, and not yet known to the server.
  public var asking: [Companion.ID]
  /// Those among the members this person is connected with.
  public var known: [Companion.ID]
  public var members: [Member]
  public var names: [Int: String]
  public var messages: [Said]
  public var outbox: [Post]
  public var seen: Int
  /// The person has looked at all up to here.
  public var read: Int
  public var at: Date

  public init(hosting people: [Companion.ID], title: String, showsEarlier: Bool, name: String) {
    (id, self.title, state, isMade) = (freshID(), title, .here, false)
    (self.showsEarlier, asking, known) = (showsEarlier, people, [])
    (members, names) = ([.init(state: .here, isMe: true)], [0: name])
    (messages, outbox, seen, read, at) = ([], [], 0, 0, .now)
  }
  public init(_ invite: RoomInvite, from companion: Companion) {
    (id, title, state, isMade) = (invite.room, invite.title, .invited, true)
    (host, showsEarlier, asking, known) = (companion.name, false, [], [companion.id])
    (members, names) = ([], invite.names)
    (messages, outbox, seen, read, at) = ([], [], 0, 0, .now)
  }

  public static let mostKept = 1000
  /// Shown at once, and sent when it can be.
  public mutating func say(_ word: RoomWord) {
    let id = freshID()
    messages.append(
      .init(id: id, seq: nil, isMine: true, word: word, at: .now))
    outbox.append(.init(id: id, word: word))
    at = .now
  }
  /// Takes in what the server had, this person's own as well, which gives everything one order for all.
  public mutating func take(_ came: [Came], members: [Member]) {
    self.members = members
    for entry in came where entry.seq > seen {
      seen = entry.seq
      guard let word = entry.word else { continue }
      names[entry.by] = word.name
      let isMine = members.indices.contains(entry.by) && members[entry.by].isMe
      let said = Said(
        id: entry.id, seq: entry.seq, isMine: isMine, word: word,
        at: entry.at)
      messages.removeAll { $0.id == entry.id }
      messages.insert(said, at: messages.firstIndex { $0.seq == nil } ?? messages.endIndex)
      at = max(at, entry.at)
    }
    messages = messages.suffix(Self.mostKept)
  }

  /// Those who are there besides the person, by name as far as they have one.
  public var others: [String] { names(of: .here) }
  public var expected: [String] { names(of: .invited) }
  private func names(of state: Member.State) -> [String] {
    members.indices.filter { !members[$0].isMe && members[$0].state == state }.compactMap {
      names[$0]
    }
  }
  /// Everyone who is or was in it, when this person is connected with each of them. Otherwise nobody can say what all of
  /// them have seen already.
  public var company: Set<Companion.ID>? {
    let others = members.filter { !$0.isMe }.count
    return others > 0 && asking.isEmpty && Set(known).count == others ? Set(known) : nil
  }
  /// Words of others the person has not looked at.
  public var fresh: Said? {
    guard state == .here else { return nil }
    return messages.last { !$0.isMine && $0.word.words != nil && ($0.seq ?? 0) > read }
  }
}

/// `rooms.json`. The keys are not in it.
public struct RoomsFile: Codable {
  public var rooms: [KeptRoom]
  public init(rooms: [KeptRoom] = []) { self.rooms = rooms }
}
