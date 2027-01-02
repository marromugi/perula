import Assistant
import Foundation
import Testing

@testable import Kept

/// A card that goes from one pocket to another.
struct FittingTests {
  private let wishes = UUID(), hotels = UUID()
  private let address = "架空県青葉市港町1-2-3"
  private let onMap = KeptItem.Shop(
    name: "海辺の宿", address: "架空県青葉市港町1-2-3", station: "架空駅 徒歩5分", latitude: 35,
    longitude: 139, isSure: true)
  private func inn(_ facts: [Fact] = [], shops: [KeptItem.Shop] = []) -> KeptItem {
    KeptItem(
      link: URL(string: "https://example.com/inn"), state: .found,
      finding: .init(
        kind: .place, name: "海辺の宿", summary: "海の見える宿", places: [], starts: nil, ends: nil,
        hours: "15:00-"), shops: shops, filed: Filed(project: wishes, kind: "行く所", facts: facts))
  }
  private func fact(_ name: String, _ text: String, _ source: Fact.Source) -> Fact {
    Fact(name: name, text: text, source: source)
  }
  private func moved(
    _ item: KeptItem, _ change: CardEdits.Change? = nil, kinds: [String] = ["宿"],
    isRead: Bool = true
  ) -> KeptItem {
    var item = item
    item.move(to: hotels, with: change, kinds: kinds) { _ in isRead }
    return item
  }
  private func fitted(_ item: KeptItem, _ facts: [Fact] = [], kind: String? = "宿") -> KeptItem {
    var item = item
    item.fit(Filed(project: hotels, kind: kind, facts: facts), name: "別の名", [])
    return item
  }

  @Test func keepsAllOfItUntilItIsRead() {
    let facts = [fact(Filed.cost, "9000 JPY", .written), fact(Filed.place, address, .written)]
    let item = moved(inn(facts, shops: [onMap]))
    #expect(item.filed == Filed(project: hotels, kind: nil, facts: facts))
    #expect(item.shops == [onMap] && item.finding == inn().finding && item.state == .waiting)
    #expect(item.address?.text == address)
  }
  @Test func keepsTheKindWhenItIsOneThereOrWillNotBeRead() {
    #expect(moved(inn(), kinds: ["行く所"]).filed?.kind == "行く所")
    #expect(moved(inn(), isRead: false).filed?.kind == "行く所")
  }
  @Test func losesNothingWhenTheReadingFindsNothing() {
    let facts = [
      fact(Filed.cost, "9000 JPY", .written), fact(Filed.place, address, .written),
      fact("部屋", "和室", .said),
    ]
    let item = fitted(moved(inn(facts)))
    #expect(item.filed?.kind == "宿" && item.state == .found && item.name == "海辺の宿")
    #expect(Set(item.filed?.facts.map(\.text) ?? []) == ["9000 JPY", address, "和室"])
    #expect(item.finding?.hours == "15:00-")
  }
  @Test func keepsThePlaceOnTheMap() {
    let item = fitted(moved(inn(shops: [onMap])))
    #expect(item.shops == [onMap] && item.address?.text == address)
    var loose = inn(shops: [onMap])
    loose.filed = nil
    #expect(fitted(moved(loose)).address?.text == address)
  }
  @Test func takesWhatFitsBetterButNoPersonsWordsAndNoAddress() {
    let known = [
      fact(Filed.cost, "9000 JPY", .written), fact(Filed.people, "2 名", .theirs),
      fact(Filed.place, address, .written), fact(Filed.remark, "静か", .said),
    ]
    let read = [
      fact(Filed.cost, "1 泊 9000 円", .written), fact(Filed.people, "4 名", .written),
      fact(Filed.place, "架空駅", .written), fact(Filed.remark, "海が見える", .written),
    ]
    let filed = fitted(moved(inn(known)), read).filed
    #expect(filed?.text(Filed.cost) == "1 泊 9000 円" && filed?.text(Filed.people) == "2 名")
    #expect(filed?.text(Filed.place) == address && filed?.text(Filed.remark) == "静か")
  }
  @Test func putsAPlaceThatWasInDoubtRight() {
    var doubtful = onMap
    (doubtful.isSure, doubtful.address) = (false, "架空県別市1-1-1")
    var item = moved(inn(shops: [doubtful]))
    item.fit(Filed(project: hotels), name: nil, [onMap])
    #expect(item.shops == [onMap] && item.filed?.kind == Filed.other)
  }
  @Test func isReadWithWhatThePersonSaidOnTheWay() {
    let change = CardEdits.Change(
      id: "", name: "海の宿", home: .note(hotels.uuidString),
      fields: [Filed.cost: .words("1 万円"), CardEdits.kind: .words("候補")])
    var loose = inn()
    loose.filed = nil
    for old in [inn(), loose] {
      let item = moved(old, change)
      #expect(item.state == .waiting && item.filed?.kind == "候補")
      let after = fitted(item, [fact(Filed.cost, "2 万円", .written)])
      #expect(after.name == "海の宿" && after.filed?.kind == "候補")
      #expect(after.filed?.text(Filed.cost) == "1 万円")
    }
  }
  @Test func aMemoGoesAsItIs() {
    let memo = KeptItem(text: "a", state: .settled, filed: .init(project: wishes, kind: Filed.memo))
    #expect(moved(memo).filed == .init(project: hotels, kind: Filed.memo))
    #expect(moved(memo).state == .settled)
  }
  @Test func waitsForNothingWhenThereIsNothingToRead() {
    var bare = inn()
    (bare.link, bare.filed) = (nil, nil)
    let item = moved(bare, isRead: false)
    #expect(item.state == .settled && item.filed?.kind == Filed.other)
    #expect(moved(inn(), isRead: false).state == .waiting)
  }
  @Test func goesBackAsItWas() {
    let old = inn([fact(Filed.cost, "9000 JPY", .written)])
    let change = CardEdits.Change(id: "", home: .note(hotels.uuidString))
    let wrote = moved(old, change)
    var unread = wrote
    unread.giveBack(change, from: old, wrote: wrote)
    #expect(unread == old)
    var read = fitted(wrote, [fact(Filed.cost, "1 泊 9000 円", .written)])
    read.giveBack(change, from: old, wrote: wrote)
    #expect(read.filed == old.filed)
  }

  @Test func tellsClaudeWhatIsOnTheCard() throws {
    var other = onMap
    (other.name, other.isSure) = ("似た宿", false)
    let known = try #require(
      inn([fact(Filed.cost, "9000 JPY", .said)], shops: [onMap, other]).known)
    #expect(
      known == """
        今のカードの中身:
        名前: 海辺の宿
        種類: 行く所
        要約: 海の見える宿
        営業時間: 15:00-
        費用: 9000 JPY
        場所: 海辺の宿、\(address)、架空駅 徒歩5分
        """)
    #expect(KeptItem(link: URL(string: "https://example.com")).known == nil)
    #expect(KeptItem(filed: .init(project: wishes, kind: Filed.memo)).known == nil)
  }
  @Test func asksToFitItOnlyWhenItGoesAlong() {
    let project = Project(name: "宿")
    let asked = project.request(
      kinds: (0..<10).map { _ in String(repeating: "あ", count: 20) },
      note: String(repeating: "ん", count: 200), isKnown: true)
    #expect(asked.contains(KeptItem.knownTitle) && asked.utf16.count <= 1000)
    #expect(!project.request(kinds: [], note: nil).contains(KeptItem.knownTitle))
  }
  @Test func takesNothingThatWasHiddenOnItsWay() {
    let filed = Filed(
      hotels, [.init(field: Filed.place, value: "架空県■", source: .written)], page: "架空県■")
    #expect(filed.facts.isEmpty)
  }
}
