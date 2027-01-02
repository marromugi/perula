import Foundation
import Testing

@testable import Kept

struct MeasureTests {
  private let wedding = UUID()
  private func thing(_ name: String, _ kind: String, _ facts: [String: String] = [:]) -> KeptItem {
    var item = KeptItem(text: name, state: .found, filed: .init(project: wedding, kind: kind))
    for (fact, text) in facts { item.filed?.set(fact, text, .written) }
    return item
  }
  private var all: [KeptItem] {
    [
      thing("川辺", "式場", ["費用": "60 名で 380 万円から", "人数": "着席 120 名", "場所": "架空駅から徒歩 12 分"]),
      thing("丘の上", "式場", ["費用": "80 名で ２９０万円", "人数": "70名", "場所": "架空駅から約 300m"]),
      thing("古い館", "式場", ["場所": "山の中"]),
      thing("白い服", "衣装", ["費用": "128,000円"]),
      thing("席順の案", Filed.memo),
    ]
  }
  private func answer(_ asked: String) -> Measure.Answer? { Measure.answer(asked, among: all) }
  private func names(_ asked: String) -> [String?]? { answer(asked)?.items.map(\.name) }

  @Test func readsNumbersAsTheyAreWritten() {
    #expect(Measure.yen("1,280,000円") == 1_280_000 && Measure.yen("約 1.5 万") == 15_000)
    #expect(Measure.yen("￥2,480") == 2480 && Measure.yen("要相談") == nil)
    #expect(Measure.people("20〜120 名") == 120 && Measure.people("１２人") == 12)
    #expect(Measure.walk("駅から歩いて 5 分") == 5 && Measure.walk("駅から約 50m") == 1)
    #expect(Measure.walk("駅前") == nil)
    #expect(Measure.walk("駅から約 1,200m") == 15 && Measure.walk("About 400m from 架空駅") == 5)
  }

  @Test func keepsToWhatFitsAndCountsWhatDoesNotSay() {
    #expect(names("式場で300万円まで") == ["丘の上"])
    #expect(answer("式場で300万円まで")?.question == .upTo(yen: 3_000_000))
    #expect(answer("式場で300万円まで")?.unknown == 1)
    #expect(names("100人入る所だけ") == ["川辺"] && answer("100人入る所だけ")?.unknown == 1)
    #expect(names("10万円まで") == [])
  }

  @Test func putsInOrderWithTheUnknownLast() {
    #expect(names("式場を安い順") == ["丘の上", "川辺", "古い館"])
    #expect(answer("式場を安い順")?.question == .cheapest(sizes: [60, 80]))
    #expect(names("駅から近い順") == ["丘の上", "川辺", "古い館", "白い服"])
    #expect(answer("駅から近い順")?.unknown == 1)
    #expect(Measure.answer("安い順", among: [thing("a", "宿")])?.items.isEmpty == true)
  }

  @Test func findsByKindAndByWords() {
    #expect(names("衣装") == ["白い服"] && answer("衣装は？")?.question == .kind("衣装"))
    #expect(names("席順はどこ") == ["席順の案"] && answer("席順はどこ")?.question == .holding("席順"))
    #expect(answer("招待状を書く") == nil && answer("？") == nil)
  }
}

struct NamesTests {
  @Test func findsThingsByWhereTheyCameFrom() throws {
    func from(_ link: String) -> KeptItem { KeptItem(link: URL(string: link)) }
    for (link, words) in [
      ("https://www.instagram.com/p/1", "Instagram の投稿"), ("https://x.com/a/status/1", "X の投稿"),
      ("https://www.tiktok.com/@a/1", "TikTok の動画"), ("https://youtu.be/1", "YouTube の動画"),
      ("https://tabelog.com/tokyo/1", "食べログのページ"),
      ("https://maps.app.goo.gl/1", "Google マップのリンク"),
    ] {
      #expect(from(link).words.contains(words))
    }
    #expect(KeptItem().words.contains("写真"))
  }
  @Test func tellsTheSameNameHoweverItIsWritten() {
    #expect(Names.isSame("ＣＡＦＥ 架空", "cafe架空") && Names.isSame("まる食堂", "まる食堂 青山本店"))
    #expect(!Names.isSame("まる食堂", "さんかく食堂") && !Names.isSame("", nil))
    #expect(Names.isAlike("まる食堂", "まる食堂車") && !Names.isAlike("まる食堂", "海の家"))
  }

  @Test func tellsWhereAShopStands() {
    let shop = KeptItem.Shop(name: "x", address: "東京都架空区青山 1-2", station: "南青山駅から約 300m")
    #expect(Names.isAt("青山駅周辺", shop) && Names.isAt("大阪・青山", shop) && !Names.isAt("渋谷", shop))
  }

  @Test func picksTheOneOnTheMapOnlyWhenItIsSure() {
    func only(_ name: String, _ found: [(String, String)], in area: String = "架空県青葉市") -> Int? {
      let fitting = Names.fitting(
        name, in: area, among: found.map { (name: $0.0, address: $0.1) })
      return Names.only(name, of: fitting.map { found[$0].0 }).map { fitting[$0] }
    }
    let here = "〒000-0000 架空県青葉市港町 1-2", away = "架空県若葉市 3-4"
    #expect(only("まる食堂 港店", [("まる食堂 港店", away), ("まる食堂・港店", here)]) == 1)
    #expect(only("まる 港店", [("まる食堂 港店", here)]) == 0)
    #expect(only("まる公園", [("まる公園 駐車場", here), ("まる公園", here)]) == 1)
    #expect(only("Maru Park", [("Maru Park", "Aoba, Kakuu, Japan")], in: "Aoba, Kakuu") == 0)
    #expect(only("まる市場", [("まる市場寿し 支店", here), ("まる市場", here)]) == 1)
    // Only a branch, or only something near it, came back.
    #expect(only("まる食堂", [("まる食堂 港店", here)]) == nil)
    #expect(only("まる食堂", [("まる食堂港店", here), ("まる食堂", here)]) == nil)
    #expect(only("Maru Park", [("Hotel Maru Park Mae", "Aoba, Kakuu")], in: "Aoba") == nil)
    // One of its branches, another branch, a name without its branch, two that fit, and another town.
    #expect(only("まる食堂", [("まる食堂 港店", here), ("まる食堂", here)]) == nil)
    #expect(only("まる食堂 東店", [("まる食堂 西店", here), ("まる食堂", here)]) == nil)
    #expect(only("まる食堂", [("まる食堂 東店", here), ("まる食堂 西店", here)]) == nil)
    #expect(only("まる食堂", [("まる食堂", away)]) == nil)
    #expect(only("まる食堂", [("まる食堂", here)], in: "架空県 若葉市") == nil)
    #expect(only("まる食堂", [("まる食堂", here)], in: "") == nil)
  }

  private func shop(_ name: String, isSure: Bool = true) -> KeptItem {
    KeptItem(state: .found, shops: [.init(name: name, isSure: isSure)])
  }

  @Test func findsTheShopOfAPlan() {
    let all = [shop("まる食堂 青山店"), shop("カフェ 架空"), shop("うみの家", isSure: false)]
    #expect(all.about("まる食堂でランチ", at: nil)?.id == all[0].id)
    #expect(all.about("まる食堂でランチ", at: "渋谷") == nil)
    #expect(all.about("カフェで打ち合わせ", at: nil) == nil && all.about("うみの家", at: nil) == nil)
    #expect((all + [shop("まる食堂 渋谷店")]).about("まる食堂でランチ", at: nil) == nil)
  }

  @Test func looksForWhatIsAskedFor() {
    #expect(KeptItem.sought(in: "あのカレー屋どこだっけ？") == "あのカレー屋")
    #expect(KeptItem.sought(in: "カレーを食べる") == nil)
    let curry = KeptItem(link: URL(string: "https://www.instagram.com/p/x"), text: "架空カレー")
    #expect([curry].matching("カレー屋").count == 1 && [curry].matching("Instagram のカレー").count == 1)
    #expect([curry].matching("ラーメン").isEmpty && [curry].matching("、").count == 1)
    #expect(curry.source == .instagram)
    #expect(KeptItem(link: URL(string: "https://notx.com/")).source == nil)
  }
}
