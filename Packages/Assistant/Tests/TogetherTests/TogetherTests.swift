import Foundation
import Testing

@testable import Together

struct Meeting {
  @Test func bothGetTheSameKeyAndPictures() throws {
    let host = Host(name: "アオイ")
    let read = try #require(Invitation(link: host.invitation.link))
    #expect(read == host.invitation && read.id == host.invitation.id)
    let guest = try Guest(read, host: host.note())
    #expect(guest.hostName == "アオイ")
    let hers = try host.bond(guest: guest.note(name: "ハル")),
      his = try guest.bond(opening: host.opening())
    #expect(hers.key == his.key && hers.pictures == his.pictures)
    #expect(hers.name == "ハル" && his.name == "アオイ" && hers.pictures.count == 3)
    #expect(try his.key.open(hers.key.seal("結婚式", at: "x"), at: "x", as: String.self) == "結婚式")
  }
  @Test func goesOnAfterTheAppWasClosed() throws {
    let host = try JSONDecoder().decode(Host.self, from: JSONEncoder().encode(Host(name: "a")))
    let guest = try JSONDecoder().decode(
      Guest.self, from: JSONEncoder().encode(Guest(host.invitation, host: host.note())))
    #expect(
      try host.bond(guest: guest.note(name: "b")).key == guest.bond(opening: host.opening()).key)
  }
  @Test func nobodyInBetweenCanPutInAnotherKey() throws {
    let host = Host(name: "a"), guest = try Guest(host.invitation, host: host.note())
    // Someone who got hold of the link, and answers in the host's place.
    let other = try host.invitation.key.seal(
      Host.Opening(key: Data(repeating: 9, count: 32)), at: "opening \(host.invitation.id)")
    #expect(throws: Unreadable.self) { try guest.bond(opening: other) }
    #expect(throws: Unreadable.self) { try guest.bond(opening: host.note()) }
  }
  @Test func whatTheServerSeesTellsNothing() throws {
    let host = Host(name: "アオイ"), note = try host.note()
    #expect(!host.invitation.link.absoluteString.contains(host.invitation.id))
    #expect(
      !String(decoding: try #require(Data(base64Encoded: note)), as: UTF8.self).contains("アオイ"))
    #expect(throws: Unreadable.self) { try Guest(Invitation(), host: note) }
  }
  @Test(arguments: [
    "https://meet#abc", "perula://meet", "perula://meet#abc",
    "perula://else#\(String(repeating: "A", count: 43))",
    "https://meet#\(String(repeating: "A", count: 43))",
  ]) func takesNoOtherLink(_ link: String) throws {
    #expect(Invitation(link: try #require(URL(string: link))) == nil)
  }
  @Test func everyPictureIsAsLikely() { #expect(pictures.count == 64 && Set(pictures).count == 64) }
}

/// Worked out apart from this code, from X25519 and HKDF alone. An iPhone with another build comes to the same values,
/// so a change to any of them would part the two for good.
struct Agreed {
  private let secret = Data(0..<32)
  private let link = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"

  @Test func whatComesFromTheCode() throws {
    let url = try #require(URL(string: "perula://meet#\(link)"))
    let code = try #require(Invitation(link: url))
    #expect(code.secret == secret && code.link.absoluteString == "perula://meet#\(link)")
    #expect(code.id == "f57ca31c22914ba98f1fdf2d607ad339")
    #expect(code.key.bytes.base64EncodedString() == "hWC0hXDO1v2yAEa1fuSyx1otbwnSiigWJkoPcFoBKUc=")
  }

  @Test func whatTheTwoComeTo() throws {
    func own(_ byte: UInt8) -> String { Data(repeating: byte, count: 32).base64EncodedString() }
    let host = try JSONDecoder().decode(
      Host.self,
      from: Data(
        #"{"invitation":{"secret":"\#(secret.base64EncodedString())"},"name":"a","own":"\#(own(1))"}"#
          .utf8))
    let guest = try JSONDecoder().decode(
      Guest.self,
      from: Data(
        #"{"invitation":{"secret":"\#(secret.base64EncodedString())"},"hostName":"a","promise":"1Gxeg8rJum5TyfVRG/qKZCeEB1aNm0InEYZ/twMr/oQ=","own":"\#(own(2))"}"#
          .utf8))
    for bond in [
      try host.bond(guest: guest.note(name: "b")), try guest.bond(opening: host.opening()),
    ] {
      #expect(
        bond.key.bytes.base64EncodedString() == "CCTLDG1RP37eCv2vd+k1SjlBjAxQdkmvQH1BFXCeb6s=")
      #expect(bond.pictures == ["📷", "🍄", "🏠"])
      #expect(bond.space == "c9edf11bb37c53c5316eb2a98633b370")
    }
  }

  /// In another order the two would see different pictures.
  @Test func whichPictureStandsWhere() {
    let agreed = """
      🍐 🚲 🌙 🍎 🐟 ⛵️ 🎈 🔑 🍋 🐘 🌵 🎩 🚀 🍄 🐢 ☂️
      🍓 🎸 🏠 🐝 🌈 🧦 🍩 🦒 ⏰ 🌻 🐧 🍕 🚜 🎁 🦋 🥕
      🏀 🐙 🍇 ✂️ 🐓 🌽 🎺 🐳 🪑 🍉 🦔 🚁 🧀 🐌 🔔 🍒
      🦆 🪁 🥚 🐎 📷 🍞 🦀 🪴 🎲 🐫 🍌 🧲 🐞 🛶 🥝 🦉
      """
    #expect(pictures == agreed.split(whereSeparator: \.isWhitespace).map(String.init))
  }

  @Test func theWordForWhatWasRemoved() { #expect(Replica.gone == "gone") }

  @Test func whatAnAgentsPageComesTo() throws {
    let url = try #require(URL(string: "perula://agent#\(link)"))
    let code = try #require(AgentCode(link: url))
    #expect(code.door == "96d62a2bd915a6afb2465070476e7434")
    struct Note: Decodable { var space: String, key: SealingKey }
    let bytes = try #require(Data(base64Encoded: "c3Beji7NHp0fWudp8oQhstr98XNaT1bxPbGRdcVPjjQ="))
    let note = try SealingKey(bytes: bytes).open(
      code.note(), at: "agent \(code.door)", as: Note.self)
    #expect(note.space == code.space && note.key == code.key)
    for other in [
      "perula://meet#\(link)", "perula://agent", "https://agent#\(link)", "perula://agent#AAAA",
    ] {
      let url = try #require(URL(string: other))
      #expect(AgentCode(link: url) == nil)
    }
  }
}

struct Sealing {
  @Test func anIDIsTooLongToGuess() {
    #expect(freshID().count == 32 && freshID() != freshID())
  }
  @Test func opensOnlyWhereItBelongs() throws {
    let key = SealingKey(), sealed = try key.seal("a", at: "space 1")
    #expect(throws: Unreadable.self) { try key.open(sealed, at: "space 2", as: String.self) }
    #expect(throws: Unreadable.self) {
      try SealingKey().open(sealed, at: "space 1", as: String.self)
    }
    #expect(throws: Unreadable.self) { try key.open("AAAA", at: "space 1", as: String.self) }
  }
}

struct Changing {
  @Test func bothEndWithTheSameWhateverTheOrder() {
    for seed in 0..<200 {
      var luck = Luck(seed: UInt64(seed))
      var two = [Replica(me: "a"), Replica(me: "b")], all: [Change] = [], heard = [0, 0]
      for _ in 0..<30 {
        let who = Int.random(in: 0...1, using: &luck)
        if Bool.random(using: &luck) {
          if let change = two[who].set(
            "\(Int.random(in: 0...2, using: &luck))",
            [
              ["name", "price", "gone"].randomElement(using: &luck) ?? "": Bool.random(using: &luck)
                ? "\(Int.random(in: 0...9, using: &luck))" : nil
            ])
          {
            all.append(change)
          }
        } else {
          while heard[who] < all.count { two[who].take(all[heard[who]]); heard[who] += 1 }
        }
      }
      for who in 0...1 { all.shuffled(using: &luck).forEach { two[who].take($0) } }
      #expect(two[0].items == two[1].items, "seed \(seed)")
    }
  }
  @Test func changesToDifferentFieldsAreBothKept() throws {
    var a = Replica(me: "a"), b = Replica(me: "b")
    b.take(try said(a.set("hall", ["name": "川辺のホール", "price": "380"])))
    let hers = try said(a.set("hall", ["price": "400"])),
      his = try said(b.set("hall", ["name": "川辺"]))
    let (new, dear) = (a.take(his), b.take(hers))
    #expect(new == ["name"] && dear == ["price"])
    #expect(a.fields("hall") == ["name": "川辺", "price": "400"] && a.items == b.items)
  }
  @Test func saysNothingWhenNothingChanged() throws {
    var a = Replica(me: "a")
    _ = a.set("x", ["name": "1"])
    let nothing = a.set("x", ["name": "1", "price": nil])
    #expect(nothing == nil)
    let more = try said(a.set("x", ["name": "1", "price": "2"]))
    #expect(more.fields == ["price": "2"])
  }
  @Test func aChangeTellsWhenItWasMade() throws {
    var a = Replica(me: "a")
    let then = Date(timeIntervalSince1970: 0)
    #expect(try said(a.set("x", ["name": "1"], at: then)).at == then)
  }
  @Test func theSameWordFromTheOtherChangesNothing() {
    var a = Replica(me: "a")
    _ = a.set("x", ["name": "1"])
    let same = Change(
      item: "x", fields: ["name": "1"], stamp: Stamp(count: 2, by: "b"), at: .now)
    #expect(a.take(same).isEmpty)
  }
  @Test func whatWasRemovedCanComeBack() {
    var a = Replica(me: "a")
    _ = a.set("x", [Replica.gone: "1"])
    #expect(a.isGone("x"))
    _ = a.set("x", [Replica.gone: nil])
    #expect(!a.isGone("x"))
  }
  @Test func aLaterWordCountsOnFromWhatWasHeard() throws {
    var a = Replica(me: "a"), b = Replica(me: "b")
    for price in 1...5 { b.take(try said(a.set("hall", ["price": "\(price)"]))) }
    let his = try said(b.set("hall", ["price": "6"]))
    #expect(his.stamp == Stamp(count: 6, by: "b"))
    let same = Change(item: "hall", fields: ["price": "7"], stamp: his.stamp, at: his.at)
    #expect(b.take(same).isEmpty && !b.isGone("hall"))
    _ = b.set("hall", [Replica.gone: "1"])
    #expect(b.isGone("hall"))
  }
  /// The other iPhone could send any number, and the next word has to come after it.
  @Test func takesNoStampThatLeavesNoRoom() {
    var a = Replica(me: "a")
    let last = Change(
      item: "x", fields: ["name": "1"], stamp: Stamp(count: .max, by: "b"), at: .now)
    #expect(a.take(last).isEmpty && a.set("x", ["name": "2"])?.stamp.count == 1)
    let past = Change(
      item: "x", fields: ["name": "3"], stamp: Stamp(count: 1 << 53 + 1, by: "b"), at: .now)
    #expect(a.take(past).isEmpty && a.text("x", "name") == "2")
  }
  /// What the person writes is kept, however far the other counted, and is said once.
  @Test func keepsOnesOwnWordAfterTheHighestStamp() {
    var a = Replica(me: "a")
    let highest = Change(
      item: "x", fields: ["name": "1"], stamp: Stamp(count: 1 << 53, by: "b"), at: .now)
    #expect(a.take(highest) == ["name"])
    #expect(a.set("x", ["name": "2"]) != nil && a.text("x", "name") == "2")
    #expect(a.set("x", ["name": "2"]) == nil)
  }
  @Test func anEarlierWordNeverComesBack() throws {
    var a = Replica(me: "a"), b = Replica(me: "b")
    let first = try said(a.set("x", ["name": "1"])); b.take(first)
    let second = try said(b.set("x", ["name": nil])); a.take(second)
    let late = a.take(first)
    #expect(late.isEmpty && a.text("x", "name") == nil)
  }
  @Test func whatIsForgottenIsAsIfItHadNeverBeen() throws {
    var a = Replica(me: "a")
    let first = a.set("i", ["n": "1"])
    a.unsay(try #require(first))
    a.forget("i")
    #expect(a.items["i"] == nil && a.unsaid("i").isEmpty)
    let none = a.set("i", ["n": nil])
    #expect(none == nil)
    let again = a.set("i", ["n": "2"])
    #expect(again?.stamp == Stamp(count: 2, by: "a"))
  }
}

private func said(_ change: Change?) throws -> Change { try #require(change) }

private struct Luck: RandomNumberGenerator {
  var state: UInt64
  init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
  mutating func next() -> UInt64 {
    state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state
  }
}
