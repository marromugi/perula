import Foundation
import Testing

@testable import Kept

struct PermitsTests {
  private func permits(_ kept: [String: Bool] = [:]) -> Permits { Permits { kept[$0] } }

  @Test func nothingGoesBeforeAYes() {
    let none = permits()
    #expect(Permits.Kind.allCases.allSatisfy { none.may($0) == nil && !none.allows([$0]) })
    #expect(none.unasked([.words, .plans]) == [.words, .plans])
    #expect(none.mayOfSharedPictures == nil)
  }

  @Test func everyKindInItNeedsAYes() {
    var some = permits(["maySend-words": true, "maySend-receipts": false])
    #expect(some.allows([.words]) && !some.allows([.words, .collected]))
    #expect(!some.allows([.words, .receipts]) && some.unasked([.words, .receipts]) == [])
    #expect(some.unasked([.words, .collected]) == [.collected])
    some.set(.collected, true)
    #expect(some.allows([.words, .collected]))
    some.set(.words, false)
    #expect(!some.allows([.words, .collected]))
  }

  @Test(arguments: [
    (Permits.Kind.words, "maySend-words"), (.collected, "maySend-collected-moved"),
    (.records, "maySend-records"), (.todos, "maySend-todos"), (.pictures, "maySend-pictures"),
    (.plans, "maySend-plans-in-talk"), (.receipts, "maySend-receipts"),
  ])
  func readsWhatBuildsBeforeWrote(_ kind: Permits.Kind, _ key: String) {
    #expect(kind.key == key)
    #expect(permits([key: true]).may(kind) == true && permits([key: false]).may(kind) == false)
  }

  @Test func anOldAnswerReachesNoFurtherThanWhatWasAsked() {
    let shared = permits(["mayAskAboutShared": true])
    #expect(shared.may(.words) == true && shared.mayOfSharedPictures == true)
    #expect(shared.may(.pictures) == nil && shared.may(.collected) == nil)
    let refused = permits(["mayAskAboutShared": false])
    #expect(refused.may(.words) == false && refused.mayOfSharedPictures == nil)
    #expect(permits(["mayAskAboutShared": true, "maySend-words": false]).may(.words) == false)
    #expect(
      permits(["mayAskAboutShared": true, "maySend-pictures": false]).mayOfSharedPictures == false)
    #expect(permits(["maySend-collected": true]).may(.collected) == nil)
    #expect(permits(["maySend-collected": false]).may(.collected) == false)
    // What was said last before is what holds, and only a no.
    let moved = ["maySend-collected": false, "maySend-collected-everywhere": true]
    #expect(permits(moved).may(.collected) == nil)
    #expect(permits(["maySend-collected-everywhere": false]).may(.collected) == false)
    #expect(permits(["maySend-collected-looked-up": true]).may(.collected) == nil)
    #expect(permits(["maySend-collected-looked-up": false]).may(.collected) == false)
    #expect(
      permits(["maySend-collected-everywhere": false, "maySend-collected-moved": true])
        .may(.collected) == true)
  }

  @Test func knowsWhatEachThingSends() {
    #expect(Permits.ofTalk(isReceipt: false) == [.words, .collected])
    #expect(Permits.ofTalk(isReceipt: true) == [.words, .receipts])
    #expect(Permits.ofHanded(hasWords: true, hasPicture: false) == [.words])
    #expect(Permits.ofHanded(hasWords: false, hasPicture: true) == [.pictures])
  }

  @Test func aTalkAsksFirstForWhatItNeeds() {
    #expect(Permits.ofTalkIfAllowed == [.records, .todos, .plans])
    var asked = permits()
    #expect(asked.unasked(ofTalk: false) == [.words, .collected])
    #expect(asked.unasked(ofTalk: true) == [.words, .receipts])
    asked.set(.words, true)
    #expect(asked.unasked(ofTalk: false) == [.collected])
    asked.set(.collected, true)
    #expect(asked.unasked(ofTalk: false) == [.records, .todos, .plans])
    asked.set(.records, false)
    #expect(asked.unasked(ofTalk: false) == [.todos, .plans])
    asked.set(.todos, false)
    #expect(asked.unasked(ofTalk: false) == [.plans])
    asked.set(.plans, false)
    #expect(asked.unasked(ofTalk: false).isEmpty)
    #expect(asked.allows(Permits.ofTalk(isReceipt: false)))
  }
  @Test func plansThatWentOnlyFromTheMenuAreAskedAboutAgain() {
    #expect(permits(["maySend-plans": true]).may(.plans) == nil)
    #expect(permits(["maySend-plans": false]).may(.plans) == false)
    #expect(permits(["maySend-plans": false, "maySend-plans-in-talk": true]).may(.plans) == true)
  }
  @Test func aTalkThatWasRefusedAsksForNothingMore() {
    let refused = permits(["maySend-words": false, "maySend-collected-moved": false])
    #expect(refused.unasked(ofTalk: false).isEmpty)
    let receipts = permits(["maySend-words": true, "maySend-receipts": true])
    #expect(receipts.unasked(ofTalk: true).isEmpty)
  }

  @Test func aSharedThingAsksForWhatItHolds() {
    let yes = permits(["maySend-words": true])
    #expect(yes.answers(for: KeptItem(text: "a")) == [.words: true])
    #expect(yes.answers(for: KeptItem(text: "")).isEmpty)
    #expect(yes.answers(for: KeptItem(note: "a")) == [.words: true])
    #expect(yes.answers(for: KeptItem(link: URL(string: "https://e.com"))) == [.words: true])
    #expect(yes.answers(for: KeptItem(pictures: ["a"])) == [.pictures: nil])
    let memo = KeptItem(
      text: "a", pictures: ["a"], filed: .init(project: UUID(), kind: Filed.memo))
    #expect(yes.answers(for: memo).isEmpty)
  }

  @Test func aPictureWithWordsNeedsAYesToBoth() {
    let both = KeptItem(text: "a", pictures: ["a"])
    let words = permits(["maySend-words": true])
    #expect(words.answers(for: both) == [.words: true, .pictures: nil] && !words.mayRead(both))
    #expect(!permits(["maySend-words": true, "maySend-pictures": false]).mayRead(both))
    #expect(!permits(["maySend-words": false, "maySend-pictures": true]).mayRead(both))
    #expect(permits(["maySend-words": true, "maySend-pictures": true]).mayRead(both))
    #expect(Permits.ofHanded(hasWords: true, hasPicture: true) == [.words, .pictures])
    #expect(Permits.ofHanded(hasWords: false, hasPicture: false) == [])
    #expect(permits().allows([]))
  }

  @Test func onlyAPictureOfOnesOwnIsAskedAbout() {
    let ofPage = KeptItem(link: URL(string: "https://e.com"), pictures: ["a"])
    #expect(permits(["maySend-words": true]).answers(for: ofPage) == [.words: true])
    let old = permits(["mayAskAboutShared": true])
    #expect(old.answers(for: KeptItem(pictures: ["a"])) == [.pictures: true])
    #expect(permits(["maySend-pictures": true]).mayOfSharedPictures == true)
    #expect(permits().answers(for: KeptItem(note: "")).isEmpty)
  }

  @Test(arguments: [nil, "店"]) func whatIsFiledIsReadUnlessItIsAMemo(_ kind: String?) {
    let item = KeptItem(text: "a", filed: .init(project: UUID(), kind: kind))
    #expect(permits(["maySend-words": true]).mayRead(item))
    #expect(permits(["maySend-words": false]).answers(for: item) == [.words: false])
  }

  @Test(arguments: [KeptItem.State.found, .unread, .settled])
  func onlyWhatWaitsIsRead(_ state: KeptItem.State) {
    #expect(!permits(["maySend-words": true]).mayRead(KeptItem(text: "a", state: state)))
  }

  @Test func theKindsAreListedInTheOrderTheyAreShown() {
    #expect(
      Permits.Kind.allCases == [
        .words, .collected, .records, .todos, .pictures, .plans, .receipts,
      ])
    #expect(Permits.Kind.allCases.map(\.id) == Permits.Kind.allCases)
  }

  @Test func aMemoIsNeverRead() {
    let yes = permits(["maySend-words": true]), no = permits(["maySend-words": false])
    var item = KeptItem(text: "a")
    #expect(yes.mayRead(item) && !no.mayRead(item) && !permits().mayRead(item))
    item.state = .found
    #expect(!yes.mayRead(item))
    (item.state, item.filed) = (.waiting, .init(project: UUID(), kind: Filed.memo))
    #expect(!yes.mayRead(item) && !no.mayRead(item))
  }

  @Test func whatIsOnACardGoesOnlyWithAYesToIt() {
    let item = KeptItem(
      link: URL(string: "https://example.com"),
      filed: .init(
        project: UUID(), facts: [.init(name: Filed.cost, text: "900 JPY", source: .written)]))
    let words = permits(["maySend-words": true])
    #expect(words.answers(for: item) == [.words: true, .collected: nil])
    #expect(!words.mayRead(item) && words.mayBeRead(item) && words.known(of: item) == nil)
    let refused = permits(["maySend-words": true, "maySend-collected-moved": false])
    #expect(refused.mayRead(item) && refused.known(of: item) == nil)
    let yes = permits(["maySend-words": true, "maySend-collected-moved": true])
    #expect(yes.mayRead(item) && yes.known(of: item)?.contains("費用: 900 JPY") == true)
    #expect(!permits(["maySend-words": false]).mayBeRead(item))
  }
}
