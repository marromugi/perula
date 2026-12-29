import Assistant
import Foundation
import Testing

@testable import Kept

struct DayGatheringTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    return calendar
  }
  private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
    try #require(
      calendar.date(
        from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
  }
  private let trip = Project(name: "春の旅行")
  private func gathered(
    _ items: [KeptItem] = [], deeds: [Deed] = [], notebooks: NotebooksFile = .init(),
    arrivals: [Arrival] = [], permits: [String: Bool] = ["maySend-days-with-pockets": true]
  ) throws -> DayGathering {
    var projects = ProjectsFile()
    (projects.projects, projects.deeds) = ([trip], deeds)
    return DayGathering(
      before: try at(29, 9), items: items, projects: projects, notebooks: notebooks,
      arrivals: arrivals, permits: Permits { permits[$0] }, nameless: "名前なし", calendar: calendar)
  }

  @Test func takesTheDayBeforeAndNoOther() throws {
    let times = [try at(27, 23, 59), try at(28, 0), try at(28, 23, 59), try at(29, 0)]
    let day = try gathered(times.map { KeptItem(at: $0, text: "本") })
    #expect(day.day == "2026-12-28")
    #expect(day.all.map(\.happened.at) == ["00:00", "23:59"])
  }

  @Test func tellsEachKindInTheOrderItCame() throws {
    let field = Field(name: "金額", type: .money),
      secret = Field(name: "x", type: .text, isHidden: true)
    let book = Notebook(name: "家計", isMoney: true, fields: [field, secret])
    let entry = Entry(
      at: try at(28, 13), notebook: book.id,
      values: [
        field.id: .init(text: "1280 JPY", source: .written),
        secret.id: .init(text: "見せない", source: .written),
      ], wordsInPicture: "写真の文字")
    let item = KeptItem(
      at: try at(28, 18), text: "こもれび喫茶", note: "窓の席",
      filed: Filed(
        project: trip.id, facts: [.init(name: Filed.cost, text: "800円", source: .written)]))
    let done = Arrival(title: "電話する", answer: .yes, answered: try at(28, 9))
    let day = try gathered(
      [item], notebooks: .init(books: [book], entries: [entry]), arrivals: [done])
    #expect(day.all.map(\.subject.kind) == [.arrival, .entry, .item])
    #expect(
      day.all.map(\.happened) == [
        Happened(at: "09:00", who: .person, did: .finished, name: "電話する"),
        Happened(
          at: "13:00", who: .person, did: .recorded, name: "家計", place: "家計",
          facts: ["金額": "1280 JPY"]),
        Happened(
          at: "18:00", who: .person, did: .kept, name: "こもれび喫茶", place: "春の旅行",
          facts: [Filed.cost: "800円", "メモ": "窓の席"]),
      ])
  }

  @Test func tellsWhatIsNewOnceWithWhatWasDoneToIt() throws {
    let new = KeptItem(at: try at(28, 10), text: "宿")
    let old = KeptItem(at: try at(20, 10), text: "橋")
    let deeds = [
      Deed(at: try at(28, 11), project: trip.id, item: new.id, words: "ハルが入れた", by: "ハル"),
      Deed(at: try at(28, 12), project: trip.id, item: old.id, words: "日を決めた", note: "朝"),
      Deed(at: try at(28, 14), project: trip.id, words: "ハルとつながった", by: "ハル"),
      Deed(at: try at(27, 12), project: trip.id, item: old.id, words: "前の日"),
    ]
    let all = try gathered([new, old], deeds: deeds).all
    #expect(all.map(\.happened.name) == ["宿", "橋", "春の旅行"])
    #expect(all.map(\.happened.who) == [.other, .perula, .other])
    #expect(all.map(\.happened.did) == [.kept, .changed, .changed])
    #expect(all.map(\.happened.words) == ["ハルが入れた", "日を決めた\n朝", "ハルとつながった"])
  }

  @Test func leavesOutWhatWasNotDone() throws {
    let answered = try at(28, 9)
    let arrivals = [
      Arrival(title: "a", answer: .no, answered: answered), Arrival(title: "b", at: answered),
      Arrival(title: "c", answer: .yes, answered: try at(27, 9)),
    ]
    #expect(try gathered(arrivals: arrivals).all.isEmpty)
  }

  @Test(arguments: [
    ([:], 0), (["maySend-days-with-pockets": false], 0),
    (["maySend-days-with-pockets": true, "maySend-collected-looked-up": false], 2),
    (["maySend-days-with-pockets": true, "maySend-records": false], 3),
    (["maySend-days-with-pockets": true, "maySend-todos": false], 3),
  ])
  func nothingGoesAgainstANo(_ permits: [String: Bool], _ count: Int) throws {
    let book = Notebook(name: "本", isMoney: false)
    let then = try at(28, 9)
    let day = try gathered(
      [KeptItem(at: then, text: "本")], deeds: [Deed(at: then, project: trip.id, words: "x")],
      notebooks: .init(books: [book], entries: [Entry(at: then, notebook: book.id)]),
      arrivals: [Arrival(title: "a", answer: .yes, answered: then)], permits: permits)
    #expect(day.all.count == count)
  }

  @Test func thePageKnowsWhatItTellsOf() throws {
    let items = [KeptItem(at: try at(28, 1), text: "あ"), KeptItem(at: try at(28, 2), text: "い")]
    let day = try gathered(items)
    let page = day.page(
      WrittenDay(
        title: "題", parts: [.init(heading: nil, words: "文", of: [1])],
        rest: [0]))
    #expect(
      page
        == DayPage(
          day: "2026-12-28", title: "題",
          parts: [.init(heading: nil, words: "文", of: [.init(.item, items[1].id)])],
          rest: [.init(name: "あ", subject: .init(.item, items[0].id))]))
  }

  @Test func aQuietDayGoesByWhatIsKeptMostAndNamesNothing() throws {
    let kept = { (kind: String?) in
      KeptItem(text: "名前", filed: Filed(project: self.trip.id, kind: kind))
    }
    let items = ["喫茶店", "本", "庭園", "喫茶店", "本", "喫茶店", Filed.memo, Filed.memo, nil].map(kept)
    let may = { (key: String) in key == "maySend-days-with-pockets" ? true : nil }
    #expect(DayGathering.likes(items, permits: Permits(may)) == ["喫茶店", "本"])
    #expect(DayGathering.likes(items, permits: Permits { _ in nil }).isEmpty)
    let pockets = DayGathering.pockets(
      [("旅行", [KeptItem(at: .distantPast, text: "古い")]), ("行きたい所", items), ("空", [])], .init(),
      permits: Permits(may))
    #expect(
      pockets == [
        .init(name: "行きたい所", holds: 9, kinds: ["喫茶店", "本", "庭園"]),
        .init(name: "旅行", holds: 1, kinds: []),
      ])
    #expect(DayGathering.pockets([("本", items)], .init(), permits: Permits { _ in nil }).isEmpty)
    let page = DayPage(
      day: "2026-12-28",
      .init(title: "題", parts: [.init(heading: nil, words: "文", sources: [])]))
    #expect(page.isQuiet && DaysFile(pages: [page]).foundTitles == ["題"])
    #expect(!DayPage(day: "2026-12-28", title: "題", parts: []).isQuiet)
  }

  @Test(arguments: [(498, 1), (499, 1), (500, 2), (1500, 4)])
  func readsFiveHundredLettersAMinute(_ words: Int, _ minutes: Int) {
    let part = DayPage.Part(heading: nil, words: String(repeating: "あ", count: words))
    #expect(DayPage(day: "2026-12-28", title: "題", parts: [part]).minutes == minutes)
  }

  @Test func daysAreKeptOnceTheNewestFirst() throws {
    var days = DaysFile()
    for day in ["2026-12-27", "2026-12-28", "2026-12-27"] {
      days.put(DayPage(day: day, title: day, parts: []))
    }
    days.read("2026-12-27")
    #expect(days.pages.map(\.day) == ["2026-12-28", "2026-12-27"])
    #expect(days.pages.map(\.isRead) == [false, true])
    #expect(days.page("2026-12-28")?.title == "2026-12-28" && days.page("2026-12-01") == nil)
  }

  /// Written down as the first build with days writes it. It must stay readable.
  @Test func readsDaysAsTheyWereWritten() throws {
    let id = "AAAAAAAA-0000-4000-8000-000000000001"
    let file =
      #"{"pages":[{"day":"2026-12-28","title":"題","parts":[{"words":"文","of":[{"kind":"entry","id":"\#(id)"}]},{"heading":"見出し","words":"文","of":[],"sources":[{"title":"頁","link":"https://example.com/a"}]}],"rest":[{"name":"本","subject":{"kind":"deed","id":"\#(id)"}}],"isRead":true}]}"#
    let read = try JSONDecoder().decode(DaysFile.self, from: Data(file.utf8))
    let uuid = try #require(UUID(uuidString: id))
    let page = DayPage(
      day: "2026-12-28", title: "題",
      parts: [
        .init(heading: nil, words: "文", of: [.init(.entry, uuid)]),
        .init(
          heading: "見出し", words: "文",
          sources: [.init(title: "頁", link: try #require(URL(string: "https://example.com/a")))]),
      ],
      rest: [.init(name: "本", subject: .init(.deed, uuid))], isRead: true)
    #expect(read.pages == [page])
    #expect(try JSONDecoder().decode(DaysFile.self, from: JSONEncoder().encode(read)) == read)
  }
}
