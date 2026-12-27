import Foundation
import Testing

@testable import Kept

/// How things are when they are first written down.
struct BeginningTests {
  @Test func somethingSharedIsNotLookedUpYet() {
    #expect(!Drop().isClosed)
    #expect(KeptItem().tries == 0 && KeptItem().state == .waiting)
  }

  @Test func aCompanionHasHeardAndSaidNothing() {
    let companion = Companion(id: "a", name: "b")
    #expect(companion.seen == 0 && companion.outbox.isEmpty && !companion.isGone)
  }

  @Test(arguments: [(true, false), (false, true)])
  func aSharedProjectHasHeardAndSaidNothing(isMade: Bool, isHosted: Bool) {
    let shared = SharedProject(
      id: "a", companion: "b", project: UUID(), isMade: isMade, isHosted: isHosted)
    #expect(shared.isMade == isMade && shared.isHosted == isHosted && !shared.isEnded)
    #expect(shared.seen == 0 && shared.outbox.isEmpty && shared.replica.items.isEmpty)
  }

  @Test func whatIOSToldKeepsTheAnswerItIsGiven() {
    let entry = LogEntry(
      kind: .left, place: "a", at: .now, heard: .now, battery: 1, inBackground: false, answer: .few)
    #expect(entry.answer == .few)
  }
}
