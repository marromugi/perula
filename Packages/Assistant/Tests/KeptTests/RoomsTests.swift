import Foundation
import Testing
import Together

@testable import Kept

/// A conversation among people, as one iPhone keeps it.
struct RoomsTests {
  private let host = Companion(id: "sora", name: "ソラ")
  private func came(_ seq: Int, _ by: Int, _ words: String?, id: String? = nil, _ name: String)
    -> KeptRoom.Came
  {
    .init(
      seq: seq, id: id ?? "e\(seq)", by: by, at: Date(timeIntervalSince1970: Double(seq)),
      word: .init(name: name, words: words))
  }
  private func members(_ states: KeptRoom.Member.State..., me: Int) -> [KeptRoom.Member] {
    states.enumerated().map { .init(state: $1, isMe: $0 == me) }
  }

  @Test func whatIsSaidStandsWhereTheServerPutsIt() throws {
    var room = KeptRoom(hosting: ["yuki"], title: "", showsEarlier: false, name: "ソラ")
    room.say(.init(name: "ソラ", words: "土曜は？"))
    let mine = try #require(room.outbox.first).id
    room.take([came(1, 1, "いいね", "ゆき")], members: members(.here, .here, me: 0))
    #expect(room.messages.map(\.word.words) == ["いいね", "土曜は？"])
    room.take(
      [came(1, 1, "いいね", "ゆき"), came(2, 0, "土曜は？", id: mine, "ソラ"), came(3, 1, "行く", "ゆき")],
      members: members(.here, .here, me: 0))
    #expect(room.messages.map(\.word.words) == ["いいね", "土曜は？", "行く"])
    #expect(room.messages.map(\.isMine) == [false, true, false])
    #expect(room.others == ["ゆき"] && room.seen == 3)
    #expect(room.fresh?.word.words == "行く")
    room.read = room.seen
    #expect(room.fresh == nil)
  }

  @Test func whatCannotBeOpenedIsPassedOver() {
    var room = KeptRoom(hosting: [], title: "", showsEarlier: false, name: "ソラ")
    room.take(
      [.init(seq: 1, id: "a", by: 1, at: .now, word: nil), came(2, 1, "よめる", "ゆき")],
      members: members(.here, .here, me: 0))
    #expect(room.messages.count == 1 && room.seen == 2)
  }

  @Test func aGuestKnowsWhoIsThereBeforeAnyoneSpeaks() {
    let invite = RoomInvite(
      room: "r", key: SealingKey(), title: "週末", names: [0: "ソラ", 1: "あお"])
    var room = KeptRoom(invite, from: host)
    #expect(room.state == .invited && room.host == "ソラ" && room.fresh == nil)
    room.take([], members: members(.here, .here, .here, me: 2))
    #expect(room.others == ["ソラ", "あお"])
  }

  /// The agent is told only of what all of them see, which takes knowing all of them, those who left as well.
  @Test func theCompanyIsKnownOnlyWhenEveryoneIs() {
    var room = KeptRoom(hosting: ["yuki"], title: "", showsEarlier: false, name: "ソラ")
    #expect(room.company == nil)
    (room.asking, room.known) = ([], ["yuki"])
    room.members = members(.here, .here, me: 0)
    #expect(room.company == ["yuki"])
    room.members = members(.here, .left, .here, me: 0)
    #expect(room.company == nil)
  }
}
