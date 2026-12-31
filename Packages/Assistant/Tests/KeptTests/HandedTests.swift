import Assistant
import Foundation
import Testing

@testable import Kept

struct HandedTests {
  /// Every number here is made up.
  @Test(arguments: [
    ("カード 4111 1111 1111 1111", "カード ■"), ("TEL 03-1234-5678", "TEL ■"),
    ("会員番号 1234567890", "会員番号 ■"), ("カード ************1234", "カード ■"),
    ("合計 ¥1,234,567", "合計 ¥1,234,567"), ("2026-12-24 18:05", "2026-12-24 18:05"),
    ("12345678円", "12345678円"), ("ビール 2 点", "ビール 2 点"), ("20261224", "20261224"),
    ("０３ー１２３４ー５６７８", "■"), ("TEL.0312345678", "TEL.■"), ("TEL.03 1234 5678", "TEL.■"),
    ("No.1234567890", "No.■"), ("03.1234.5678", "■"), ("+81 90 1234 5678", "■"),
    ("(03)1234-5678", "■"),
    ("会員 12-345-6789", "会員 ■"), ("〒100-0001", "〒100-0001"),
    ("４１１１　１１１１　１１１１　１１１１", "■"), ("4111  1111  1111  1111", "■"),
    ("4111.1111.1111.1111", "■"), ("3782 822463 10005", "■"), ("20261224 1111 1111 1111", "■"),
    ("税込 1234567 円", "税込 1234567 円"), ("¥ 1234567", "¥ 1234567"), ("1234567.50", "1234567.50"),
    ("TEL 0312345678 円山店", "TEL ■ 円山店"),
    ("¥ 09012345678", "¥ ■"), ("０９０　１２３４　５６７８", "■"),
    ("＋８１　９０　１２３４　５６７８", "■"), ("24/12/20 18:05", "24/12/20 18:05"), ("2026.12.20", "2026.12.20"),
    ("a—b", "a—b"), ("24-12-20-123", "24-12-20-123"), ("24/12/05 1234 567", "24/12/05 1234 567"),
    ("20261224 1200", "20261224 1200"), ("xxxxxxxxxxxx1", "■"), ("XXXX-XXXX-XXXX-1234", "■"),
    ("1234567", "■"), ("123456", "123456"), ("1,1234567", "1,1234567"), ("1.1234567", "1.1234567"),
    ("¥1234567", "¥1234567"), ("¥012 345 678", "¥012 345 678"), ("+123", "+123"),
  ])
  func hidesNumbersThatTellWhoSomeoneIs(_ words: String, _ shown: String) {
    #expect(Handed.hidden(words) == shown)
  }

  @Test(arguments: ["-", "‐", "‑", "–", "—", "−", "－"])
  func hidesANumberWhateverDashIsInIt(_ dash: String) {
    #expect(Handed.hidden("012\(dash)345\(dash)678") == "■")
  }

  @Test func readsNumbersInAnyWidth() {
    #expect(Handed.numbers(in: "合計 ２，４８０円、税 180") == [2480, 180])
    #expect(Handed.numbers(in: "1.5 と 1,234,567") == [1.5, 1_234_567])
    #expect(Handed.numbers(in: "1, 234") == [1234] && Handed.numbers(in: "1、234") == [1234])
    #expect(Handed.anyNumbers(in: "100、200") == [100_200, 100, 200])
    #expect(Handed.anyNumbers(in: "100, 200") == [100_200, 100, 200])
    #expect(Handed.anyNumbers(in: "1,234 ２，４８０") == [1234, 2480])
  }

  @Test func tellsWhetherAReceiptsWordsAreEnough() {
    let receipt = "架空食堂 2026-12-20 18:05\nビール 600\nカレー 1,200\n合計 1,800 円\nありがとうございました"
    #expect(Handed.areEnough(receipt) && !Handed.areEnough("合計 1,800"))
    #expect(!Handed.areEnough(receipt.replacing("合計", with: "")))
  }

  @Test(arguments: [
    ("合計 1 2 3", 40, true), ("総計 1 2 3", 40, true), ("合計 1 2", 40, false),
    ("合計 1 2 3", 0, false),
  ])
  func aReceiptNeedsATotalAndNumbersAndLength(_ words: String, more: Int, areEnough: Bool) {
    #expect(Handed.areEnough(words + String(repeating: "あ", count: more)) == areEnough)
  }

  @Test func tellsWhatBelongsInANotebook() {
    #expect(Handed.isForNotebook("ノート"))
    #expect(Handed.isForNotebook("昼ごはん 900円") && Handed.isForNotebook("本を読み終わった"))
    #expect(!Handed.isForNotebook("明日の15時に歯医者"))
  }

  @Test(arguments: [
    "6000円に収めたい", "60,000円で箱根に行きたいな", "１人 5000円以内で", "予算 5000円", "靴の予算は5000円", "3000円で足りる？",
    "プレゼント、4000円ならどうしよう", "映画が見たい、2000円", "5000円に抑える", "5000円以下がいい", "6000円くらいで", "5000円ってどう",
    "5000円までで", "5000円ぐらいの店ある", "3000円でプレゼント探して", "5000円でおすすめ", "5000円どっちがいい", "5000円だと何ができる",
    "靴に6000円は高いかな", "5000円で泊まれますか", "5000円の靴が欲しい", "5000円の宿に泊まりたいです", "3000円ずつ貯めたいから",
    "6000円の靴買いたくて", "5000円の靴を探して", "5000円のプレゼント考えて", "5000円までのプレゼント", "5000円前後で", "旅行の予算、50000円",
    "6000円に収めたいんだけど", "5000円の靴が欲しいんだけど", "5000円で泊まれるところ探してるんだけど", "あした5000円以内でランチしたい",
    "たった5000円で行ける？",
    "5000円にした方がいい？", "6000円あったら何が買える", "6000円までなら出せる", "「6000円に収めたい」",
  ]) func anAmountThatIsHopedForIsTalkedOver(_ words: String) {
    #expect(!Handed.isToKeep(words))
  }
  @Test(arguments: [
    "ランチ 1,200円", "カフェ ソラで2000円", "冷たいお茶 150円", "600円 ぶどう", "漫画みたいな本 900円", "タクシー 3000円くらい",
    "タクシー 3000円払った", "昼ごはん、1200円でした", "ランチ 1,200円、予算内だった", "予算オーバー、8000円使っちゃった", "お土産 3000円以下で買えた",
    "1000円以内で済んだランチ", "昼1200円（予算1000円）", "会費 3000円収めた", "ランチ1200円で美味しかった", "1200円でランチした",
    "ホテルを12000円で予約した", "メルカリで2000円で売れた", "ランチは1200円で、コーヒーは400円", "ラーメン900円、おいしかったからまた行きたい",
    "カフェ 800円、次はケーキ食べたい", "ランチ 1000円くらいかな", "レンタカー 6000円、また行きたい", "レンタカー 6000円 また行きたい",
    "本「どうする家康」 1800円",
    "本「なぜ？」1500円", "けむたい、換気扇 3000円", "ありがたい、半額で500円", "5000円以内って記録して", "6000円に収めたいってノートに残して", "ノート",
    "本を読み終わった", "ホテル 8000円の素泊まり", "12000円で1泊", "パン屋 1000円のできたてパン", "1000円の選べるランチ",
    "カフェ500円のおすすめコーヒー", "お茶 つめたい 150円", "2000円の本 欲しい物リスト", "本 1500円、2冊頼んだ、また欲しい",
  ]) func whatWasSpentIsKept(_ words: String) {
    #expect(Handed.isToKeep(words))
  }
  @Test func whatHasNoAmountIsNotKept() { #expect(!Handed.isToKeep("明日の15時に歯医者")) }

  @Test func sendsNoFieldThePersonPutAway() {
    var book = Notebook(name: "会計", isMoney: true, fields: [Field(name: "店", type: .place)])
    var payer = Field(name: "払った人", type: .person)
    payer.isHidden = true
    book.fields.append(payer)
    #expect(book.shape.fields.map(\.name) == ["店"] && book.first(.person) == nil)
  }

  @Test(arguments: [true, false]) func aNotebookIsMadeInTheShapeItWasGiven(isMoney: Bool) {
    let shape = NotebookShape(
      name: "本", isMoney: isMoney, fields: [.init(name: "題", type: .text)])
    #expect(Notebook(shape).shape == shape)
  }

  @Test func addsUpEachCurrencyByItself() {
    let all = ["100 JPY", "20.5 USD", "250 JPY"].compactMap(Money.init)
    #expect(
      Money.total(all) == [
        .init(amount: 350, currency: "JPY"), .init(amount: 20.5, currency: "USD"),
      ])
    #expect(Money("2,480 JPY") == nil && Money("JPY") == nil)
  }
}

struct ReadingTests {
  private let project = Project(name: "春の結婚式")
  private func value(_ field: String, _ text: String) -> HandedReading.Value {
    .init(field: field, value: text, source: .written)
  }

  @Test func takesNoNumberThatThePageDoesNotHave() throws {
    let now = try #require(KeptItem.day("2026-12-26")?.date)
    let filed = Filed(
      project.id,
      [
        value("名前", "川辺"), value("種類", "式場"), value("費用", "380 万円"),
        value("人数", "120 名"), value("日時", "2027-04-10"),
      ], page: "ご予算 380 万円から", now: now)
    #expect(filed.kind == "式場" && filed.facts.map(\.name) == ["費用", "日時"])
    let past = Filed(project.id, [value("日時", "2026-12-25")], page: "", now: now)
    #expect(past.facts.isEmpty)
  }
  @Test func takesTodayButNothingThatIsNoDay() throws {
    let noon = try #require(KeptItem.day("2026-12-26T12:00")?.date)
    func when(_ day: String) -> String? {
      Filed(project.id, [value("日時", day)], page: "", now: noon).text(Filed.when)
    }
    #expect(when("2026-12-26") == "2026-12-26" && when("春") == nil)
  }
  @Test(arguments: [
    (HandedReading.Source.written, Fact.Source.written), (.said, .said), (.guessed, .guessed),
  ])
  func aFactKeepsHowItIsKnown(_ read: HandedReading.Source, _ kept: Fact.Source) {
    let filed = Filed(project.id, [.init(field: "場所", value: "駅", source: read)], page: "")
    #expect(filed.facts == [.init(name: Filed.place, text: "駅", source: kept)])
  }
  @Test func cutsALongKind() {
    let listed = Filed(project.id, [value("人数", "200 名")], page: "100、200 名")
    #expect(listed.text(Filed.people) == "200 名")
    let filed = Filed(project.id, [value("種類", String(repeating: "a", count: 21))], page: "")
    #expect(filed.kind == String(repeating: "a", count: 20))
  }

  @Test func sendsNoMoreOfANameOrANoteThanItNeeds() {
    let project = Project(name: String(repeating: "あ", count: 100))
    #expect(project.shape.name.count == 60)
    let asked = project.request(kinds: [], note: String(repeating: "ん", count: 300))
    #expect(asked.count(where: { $0 == "ん" }) == 200)
  }
  @Test func asksForTheKindsThatAreThere() {
    let asked = project.request(kinds: ["式場", Filed.other, Filed.memo], note: "庭")
    #expect(asked.contains("「式場」のどれか") && asked.contains("本人のメモ: 庭"))
    #expect(!asked.contains("「そのほか」"))
    #expect(project.shape.fields.map(\.name) == ["名前", "種類"] + Filed.names)
    #expect(project.shape.fields.filter { $0.type != .text }.map(\.name) == [Filed.when])
    #expect(project.shape.fields.first { $0.name == Filed.when }?.type == .moment)
    #expect(!project.shape.isMoney)
  }
  @Test func asksForTenKindsAtMost() {
    let asked = project.request(kinds: (0...10).map { "k\($0)" }, note: nil)
    #expect(asked.contains("「k9」") && !asked.contains("「k10」"))
  }
}

struct PageTests {
  private let html = """
    <html><head><title>x</title><META content='庭と&amp;川' property="og:description">
    <meta name="description" content="べつの説明"></head>
    <body><nav>入口</nav><script>var a = 1;</script><!-- 隠し -->
    <p>380&nbsp;万円<br>から</p><div>同じ</div><div>同じ</div></body></html>
    """

  @Test func readsWhatAReaderSees() {
    #expect(Page.plain(html) == "380 万円\nから\n同じ")
  }

  @Test(arguments: [
    #"<meta name="keywords" content="13" laptop"><meta name="description" content="庭"><p>13" x</p>"#,
    #"<meta name=a content=it's><meta name="description" content="庭"><p>it's</p>"#,
    #"<meta name="a" content="><meta name='description' content='庭'>"#,
    #"<meta/ name="description" content="庭">"#,
    #"<meta name="a" content="b="><meta name="description" content="庭">"#,
    #"<meta data-a=' name="description" content="庭">"#,
  ])
  func anOddQuoteHidesNoDescription(_ html: String) {
    #expect(Page.description(html) == "庭")
  }

  /// Its own time is what is measured. A time limit would count the wait for the other tests too.
  @Test func aBrokenPageIsReadInTime() {
    let open = String(repeating: "<meta content=\"a\" ", count: 100_000)
    let time = ContinuousClock().measure {
      #expect(Page.description(open) == nil)
      #expect(Page.description(String(repeating: "<meta content='>", count: 100_000)) == nil)
    }
    #expect(time < .seconds(20))
  }

  @Test func readsWhatThePageSaysOfItself() {
    #expect(Page.description(html) == "庭と&川")
    #expect(Page.description("<meta name=description content=x>") == "x")
    #expect(Page.description(#"<META NAME="Description" CONTENT="庭 > 川">"#) == "庭 > 川")
    #expect(
      Page.description(#"<meta name="description" content="Tom&#x27;s &#8211; 庭&#0;">"#)
        == "Tom's – 庭&#0;")
    #expect(Page.description(#"<meta name="description" data-content="a">"#) == nil)
    #expect(Page.description("<metadata name=description content=x>") == nil)
    #expect(Page.description("<meta\nname = 'description'\ncontent = '庭 > 川'>") == "庭 > 川")
    #expect(Page.description(html.replacing("og:description", with: "og:image")) == "べつの説明")
    #expect(
      Page.description(#"<meta name="a" content="><meta name='description' content='庭 > 川'>"#)
        == "庭 > 川")
    #expect(Page.description(#"<meta name="description" content="庭""#) == nil)
    #expect(
      Page.description(#"<meta name="a" content="<meta name='description' content='庭'>">"#) == nil)
  }
}
