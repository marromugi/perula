import Testing

@testable import Kept

/// What a field holds as phrases are made out.
struct SpokenTests {
  private func words(after before: String = "", _ phrases: (String, isSettled: Bool)...) -> String {
    var spoken = Spoken(after: before)
    for phrase in phrases { spoken.hear(.init(phrase.0, isSettled: phrase.isSettled)) }
    return spoken.words
  }

  @Test func aPassingPhraseGivesWayToTheNext() {
    #expect(words(("土曜", false), ("土曜に梅", false), ("土曜に梅を見る。", true)) == "土曜に梅を見る。")
  }
  @Test func aSettledPhraseStays() {
    #expect(words(("土曜に梅を見る。", true), ("朝が", false), ("朝がいい。", true)) == "土曜に梅を見る。朝がいい。")
  }
  @Test func whatWasWrittenBeforeStaysInFront() {
    #expect(words(after: "メモ:", ("傘", false)) == "メモ:傘")
    #expect(words(after: "Buy", ("milk", true)) == "Buy milk")
  }
  @Test func aSpaceIsPutOnlyWhereWordsNeedOne() {
    #expect(
      words(("See the plums.", true), ("In the morning.", true)) == "See the plums. In the morning."
    )
    #expect(
      words(("See the plums.", true), (" In the morning.", true))
        == "See the plums. In the morning.")
    #expect(words(("plums", true), (", then tea", true)) == "plums, then tea")
    #expect(words(("朝は", true), ("coffee", true), ("を飲む", true)) == "朝はcoffeeを飲む")
  }
  @Test func nothingHeardChangesNothing() {
    #expect(words(after: "傘 ") == "傘 ")
    #expect(words(after: "Buy", ("", false), ("", true)) == "Buy")
    #expect(words(("梅", false), ("", true)) == "")
  }
}
