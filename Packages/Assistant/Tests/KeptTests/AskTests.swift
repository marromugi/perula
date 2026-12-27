import Foundation
import Testing

@testable import Kept

/// What one short Japanese sentence asks for. Now is Wednesday, 2026-12-23 at 10:30 in Tokyo.
struct AskTests {
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    return calendar
  }()
  private func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date? {
    calendar.date(
      from: DateComponents(
        year: month < 12 ? 2027 : 2026, month: month, day: day, hour: hour, minute: minute))
  }
  private func read(_ sentence: String, places: [String] = []) throws -> Ask {
    Ask.read(sentence, places: places, now: try #require(at(12, 23, 10, 30)), calendar: calendar)
  }

  @Test(arguments: [
    ("明日の15時に歯医者", 12, 24, 15, 0, "歯医者"),
    ("夜 8 時に薬を飲む", 12, 23, 20, 0, "薬を飲む"),
    ("９時に電話", 12, 23, 21, 0, "電話"),
    ("金曜の朝にゴミを出す", 12, 25, 8, 0, "ゴミを出す"),
    ("来週の月曜 10:30 に面談", 12, 28, 10, 30, "面談"),
    ("1月3日に初詣", 1, 3, 9, 0, "初詣"),
    ("十五分後に洗濯物", 12, 23, 10, 45, "洗濯物"),
    ("2時間半後に出発", 12, 23, 13, 0, "出発"),
    ("20日に家賃を払う", 1, 20, 9, 0, "家賃を払う"),
    ("今夜12時に予約", 12, 24, 0, 0, "予約"),
    ("8時に起きる", 12, 23, 20, 0, "起きる"),
    ("水曜の9時に会議", 12, 30, 9, 0, "会議"),
  ])
  func tellsWhen(
    _ sentence: String, month: Int, day: Int, hour: Int, minute: Int, title: String
  ) throws {
    let ask = try read(sentence)
    #expect(ask.cue == .time && ask.date == at(month, day, hour, minute))
    #expect(ask.title == title)
  }

  @Test(arguments: [
    ("家を出る時に傘", Cue.leaving, nil, "傘"), ("出かける時に鍵を持つ", .leaving, nil, "鍵を持つ"),
    ("帰ったら洗濯", .home, nil, "洗濯"), ("会社に着いたら電話する", .home, "会社", "電話する"),
    ("ジムを出たら水を買う", .leaving, "ジム", "水を買う"), ("会社の帰りに牛乳", .leaving, "会社", "牛乳"),
    ("夜ごはんの献立", .undecided, nil, "夜ごはんの献立"), ("電池を買う", .undecided, nil, "電池を買う"),
  ])
  func tellsWhere(_ sentence: String, cue: Cue, place: String?, title: String) throws {
    let ask = try read(sentence, places: ["家", "会社"])
    #expect(ask.cue == cue && ask.place == place && ask.date == nil)
    #expect(ask.title == title)
  }

  @Test(arguments: [
    ("車に乗ったら給油", Cue.home, "給油"), ("車に乗る時にサングラス", .home, "サングラス"),
    ("洗車、うちの車に乗ったら", .home, "洗車"), ("車に乗ったら給油って教えて", .home, "給油"),
    ("今度車に乗ったら給油", .home, "今度給油"), ("マイカーに乗ったら給油", .home, "給油"),
    ("次に車に乗ったら給油", .home, "次に給油"), ("次回車に乗ったら給油", .home, "次回給油"),
    ("毎回車に乗り込んだら給油", .home, "毎回給油"), ("駐車場で車に着いたら精算", .home, "駐車場で精算"),
    ("給油は車に乗ったら", .home, "給油は"), ("「車に乗ったら給油」", .home, "「給油」"), ("わたしの車にのる時に傘", .home, "傘"),
    ("車 に乗ったら給油", .home, "給油"), ("もし車に乗ったら給油", .home, "もし給油"),
    ("会社を出て車に乗ったら給油", .home, "会社を出て給油"), ("私が車に乗ったら給油", .home, "私が給油"), ("車乗ったら給油", .home, "給油"),
    ("車に戻ったら充電", .home, "充電"),
    ("車をおりる時に鍵", .leaving, "鍵"), ("車を出たら鍵", .leaving, "鍵"),
    ("車を降りたら駐車券", .leaving, "駐車券"), ("車から降りるときに傘", .leaving, "傘"),
  ])
  func tellsTheCar(_ sentence: String, cue: Cue, title: String) throws {
    let ask = try read(sentence, places: ["家", "会社"])
    #expect(ask.cue == cue && ask.place == "car" && ask.date == nil)
    #expect(ask.title == title)
  }

  @Test(arguments: [
    "電車に乗ったら連絡", "自転車を降りたら鍵", "友達の車に乗ったらお礼", "レンタカーに乗ったら写真", "借りた車に乗ったら写真", "母が車に乗ったら連絡",
    "電車や車に乗ったら連絡", "車に乗る時間を決める", "車に乗る時期を決める", "車を降りる時刻を連絡", "車出る時間を調べる", "車を洗う", "会社に着いたら車の鍵",
    "明日の15時に車に乗ったら給油",
  ])
  func tellsWhatIsNotTheCar(_ sentence: String) throws {
    #expect(try read(sentence, places: ["家", "会社"]).place != Place.car)
  }

  /// Asked to be told of it, it is a notice; said by itself, it goes on the calendar.
  @Test func tellsAPlanFromANotice() throws {
    #expect(try read("明日の15時に歯医者").isPlan)
    #expect(try !read("明日の15時に歯医者って教えて").isPlan)
    #expect(try !read("明日の15時に牛乳を買う").isPlan)
    #expect(try read("明日の15時に歯医者って教えて").title == "歯医者")
  }

  @Test func takesNoDayThatIsNone() throws {
    #expect(try read("2月30日に旅行").date == nil)
    #expect(try read("明日の").title == "明日の")
  }
}
