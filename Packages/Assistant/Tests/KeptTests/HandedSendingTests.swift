import Foundation
import Testing

@testable import Assistant
@testable import Kept

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private let receipt = """
  ビストロ ハル 2026年12月26日 12:31
  カレー 1,240 サラダ 1,240 0312345678
  合計 2,480円 お預かり 3,000円
  """
private let books = ["会計", "読書"].map {
  Notebook(name: $0, isMoney: false, fields: [Field(name: "題", type: .text)])
}

struct HandedSendingTests {
  private var picture = HandedPicture(id: UUID(), at: .now, request: "残して")
  private func permits(_ said: [Permits.Kind: Bool]) -> Permits {
    Permits { key in said.first { $0.key.key == key }?.value }
  }

  @Test mutating func sendsThePictureOnlyWhenItsWordsAreNotEnough() {
    picture.words = receipt
    let sent = picture.thing(picture: Data([1]), books: books, declined: ["本"])
    #expect(!picture.needsPicture && sent.picture == nil)
    #expect(sent.request == "残して" && sent.declined == ["本"])
    #expect(sent.wordsInPicture?.contains("合計 2,480円") == true)
    #expect(sent.wordsInPicture?.contains("0312345678") == false)
    for words in ["合計", nil] {
      picture.words = words
      #expect(picture.needsPicture)
      #expect(picture.thing(picture: Data([1]), books: books, declined: []).picture == Data([1]))
    }
  }

  @Test mutating func offersTheChosenNotebookAlone() {
    func names() -> [String] {
      picture.thing(picture: nil, books: books, declined: []).notebooks.map(\.name)
    }
    #expect(names() == ["会計", "読書"])
    picture.notebook = books[1].id
    #expect(names() == ["読書"])
    // The one chosen may have been deleted since.
    picture.notebook = UUID()
    #expect(names() == ["会計", "読書"])
  }

  @Test(
    arguments: [
      ([:], nil), ([.pictures: true], nil), ([.pictures: true, .words: true], true),
      ([.pictures: false], false), ([.words: false, .pictures: true], false),
    ] as [([Permits.Kind: Bool], Bool?)])
  func isReadOnlyAfterAYesToAllOfIt(_ said: [Permits.Kind: Bool], _ may: Bool?) {
    #expect(permits(said).mayRead(picture) == may)
  }
  @Test(arguments: [nil, ""]) mutating func withoutWordsOnlyThePictureIsAskedAbout(_ said: String?)
  {
    picture.request = said
    #expect(permits([.pictures: true]).mayRead(picture) == true)
  }

  @Test func asksOnceForAllThatWaits() {
    var pictures = HandedPictures()
    #expect(permits([:]).unasked(for: pictures).isEmpty)
    pictures.hand(UUID())
    #expect(permits([:]).unasked(for: pictures) == [.pictures])
    pictures.hand(UUID(), request: "残して")
    #expect(permits([:]).unasked(for: pictures) == [.words, .pictures])
    #expect(permits([.pictures: true]).unasked(for: pictures) == [.words])
    // A no to one kind settles those that need it.
    #expect(permits([.pictures: false]).unasked(for: pictures).isEmpty)
    pictures.stopped(pictures.all[0].id, round: 0, by: .broken)
    pictures.stopped(pictures.all[1].id, round: 0, by: .broken)
    #expect(permits([:]).unasked(for: pictures).isEmpty)
  }

  @Test func whatCouldNotBeNotifiedOfIsNewAgain() {
    var pictures = HandedPictures()
    let id = UUID()
    pictures.hand(id)
    pictures.stopped(id, round: 0, by: .broken)
    let notice = pictures.notice(isOpen: false)
    #expect(notice != nil && pictures.notice(isOpen: false) == nil)
    pictures.untold()
    #expect(pictures.notice(isOpen: false) == notice)
    _ = pictures.notice(isOpen: true)
    pictures.untold()
    #expect(pictures.notice(isOpen: false) == nil)
  }

  @Test func tellsALostConnectionFromAFailure() {
    #expect(HandedPictures.Stop(URLError(.cancelled)) == nil)
    for code in [
      .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
      .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
      .callIsActive, .secureConnectionFailed, .serverCertificateHasBadDate,
      .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
      .serverCertificateNotYetValid, .cannotLoadFromNetwork, .backgroundSessionWasDisconnected,
      .backgroundSessionInUseByAnotherProcess,
    ] as [URLError.Code] {
      #expect(HandedPictures.Stop(URLError(code)) == .offline)
    }
    #expect(HandedPictures.Stop(URLError(.badServerResponse)) == .failed)
    let sent = Date.distantPast
    #expect(HandedPictures.Stop(.signedOut, sent: sent) == .signedOut)
    #expect(HandedPictures.Stop(.dailyLimit, sent: sent) == .usedUp(sent: sent))
    #expect(HandedPictures.Stop(.failed, sent: sent) == .failed)
  }

  @Test func onlyAFailureOfTheServerMakesTheNextARetry() {
    var pictures = HandedPictures()
    let id = UUID()
    pictures.hand(id)
    pictures.stopped(id, round: 0, by: .offline)
    #expect(!pictures.all[0].hasFailed)
    pictures.stopped(id, round: 0, by: .failed)
    #expect(pictures.all[0].hasFailed)
  }
}

extension CGRect {
  /// `contains` itself rounds, and differently on Linux.
  fileprivate func covers(_ other: CGRect) -> Bool {
    minX <= other.minX && minY <= other.minY && maxX >= other.maxX && maxY >= other.maxY
  }
}

struct SpotTests {
  private func line(_ words: String, _ x: Double, _ y: Double) -> FoundLine {
    .init(words: words, place: CGRect(x: x, y: y, width: 0.2, height: 0.05))
  }
  private var lines: [FoundLine] {
    [
      line("2026/12/30 12:31", 0.1, 0.1), line("小計", 0.1, 0.3), line("¥2,480", 0.7, 0.31),
      line("合計", 0.1, 0.5), line("¥2,480", 0.7, 0.51), line("お預かり", 0.1, 0.6),
    ]
  }

  @Test func showsTheTotalWithItsAmount() throws {
    for question in [HandedPicture.Question.isAmount(UUID()), .amount(UUID())] {
      let spot = try #require(lines.spot(for: question))
      #expect(spot.covers(lines[3].place) && spot.covers(lines[4].place))
      #expect(!spot.intersects(lines[2].place) && !spot.intersects(lines[5].place))
    }
  }
  @Test(arguments: ["2026/12/30 12:31", "2026年12月30日", "12月30日(水)", "26-12-30"])
  func showsTheDay(_ words: String) {
    let day = line(words, 0.4, 0.2)
    #expect([line("合計", 0, 0.5), day].spot(for: .isDay(UUID()))?.covers(day.place) == true)
  }
  @Test(arguments: [
    "２０２６年１２月３０日", "2026.12.30(水)", "日時:26/1/5 9:00", "R8 12月30日",
    "R8.12.30", "令和8/12/30", "R08.12.30", "12/30/2026", "12/30/26", "1/5/26 9:00", "30.12.2026",
    "5-6-2026", "2026/12/3018:05", "2026.12.15", "2026/01/05", "2026/12/05", "1月5日", "令和8.1.5",
    "2026/1/59:05", "5.6.26",
    "2026年12/30", "2026年12月30", "2026 /12/30", "2026/ 12/30", "2026/12 /30", "2026/12/ 30",
    "12 月 30日",
    "12月30 日", "R 8/1/5", "R8 / 12/30", "05.06.2026", "12/30/2026.", "12/30/202618:05",
    "12/30/2026-18:05", "日付R8/1/5", "31/12/26", "2026/12/30-18:05",
    "12/30/20269:05",
  ])
  func knowsADayHoweverItIsWritten(_ words: String) {
    #expect([line(words, 0.4, 0.2)].spot(for: .isDay(UUID())) != nil)
  }
  @Test(arguments: [
    "TEL 0120-12-3456", "TEL 045-12-3456", "No. 1-2-3 中央", "2,480.12.30", "26-13-01",
    "中央 1-2-34", "32/40/2026", "2,480/12/2026", "12/30/20261", "2026/12/30-1",
    "5,26.12.30", "10.26.12.30", "1-26-12-30", "1/26/12/30", "26-12-45", "26-12-301", "26-12-30-4",
    "1/12/30/26", "1-12-30-2026", "12/30/26-1", "12/30/26/1", "12.30.26.1",
    "12/32/2026",
    "X8年12/30", "No. 12-3-4567", "創業 1985.4.1", "45/12/2026", "MINATO TOWER 1-2-3", "Center3-1-2",
    "TwinR3-1-2",
  ])
  func takesNoNumberForADay(_ words: String) {
    #expect([line(words, 0.4, 0.2)].spot(for: .isDay(UUID())) == nil)
  }
  @Test(arguments: [
    "毎度お買い上げありがとうございます", "お買上点数 3点", "合計点数 3", "お買い上げ日 2026/12/30", "ご請求書 No.12",
    "Total items 3", "小計 2,000",
  ])
  func passesOverWhatOnlySoundsLikeTheTotal(_ words: String) throws {
    let total = line("お買上げ合計 ¥2,480", 0.4, 0.8)
    #expect(
      try #require([line(words, 0.4, 0.1), total].spot(for: .isAmount(UUID()))).covers(total.place))
  }
  @Test(arguments: [
    "Totally 900", "お買上小計 2,000", "お買上小 計 2,000", "お買い上げありがとうございます 12/30", "Total qty 3",
    "合計点 数 3", "お買い上日 2026/12/30", "お買い上日 2026.12.30", "Total item 1", "Total items 1.234",
    "Total items 3,4",
    "Sub total 900", "ご請求書 12", "TOTAL ITEMS 3", "お買い上げありがとうございます 高円寺店",
  ])
  func takesNoCountDayOrThanksForTheTotal(_ words: String) {
    #expect([line(words, 0.4, 0.2)].spot(for: .amount(UUID())) == nil)
  }
  @Test func choosesTheFirstTotalWithAnAmount() throws {
    let bare = line("合計", 0.1, 0.1), amount = line("¥2,480", 0.7, 0.1)
    let wide = line("合計 ２４８０", 0.1, 0.1), billed = line("ご請求額 900", 0.1, 0.8)
    func spot(_ lines: [FoundLine]) throws -> CGRect {
      try #require(lines.spot(for: .amount(UUID())))
    }
    #expect(try spot([bare, billed]).covers(billed.place))
    #expect(try spot([bare, amount, billed]).covers(bare.place))
    #expect(try spot([wide, billed]).covers(wide.place))
    for words in ["Total (3 items)", "合計(点数 3点)", "請求書合計"] {
      let counted = line(words, 0.1, 0.1)
      #expect(try spot([counted, amount, billed]).covers(counted.place))
    }
  }
  @Test(arguments: ["¥2,480", "24.80"]) func findsTheAmountOnEitherSideOfTheTotal(_ words: String) {
    let counted = line("Total (3 items)", 0.4, 0.1)
    for x in [0.1, 0.7] {
      let amount = line(words, x, 0.1)
      #expect([amount, counted].spot(for: .amount(UUID())) != nil)
      #expect([counted, amount].spot(for: .amount(UUID())) != nil)
    }
  }
  @Test func choosesTheFirstDay() throws {
    let days = [line("2026.12.30", 0.1, 0.1), line("2027.1.5", 0.1, 0.8)]
    #expect(try #require(days.spot(for: .isDay(UUID()))).covers(days[0].place))
  }
  @Test func showsATotalWhoseAmountCannotBeRead() {
    #expect([line("合計", 0.1, 0.5)].spot(for: .amount(UUID())) != nil)
  }
  @Test(arguments: [
    "Total 24.80", "TOTAL 24.80", "総計 900", "お買上げ 900円", "ご請求額 900",
    "Total (3 items) $24.80", "TOTAL 3 ITEMS 24.80", "合計(点数 3点) 2,480", "合計 点数3 ¥900",
    "ご請求書金額 900円", "合計 2,480 ありがとうございます",
    "合計 点数3 ¥ 9", "Total 3 items $9", "Total 3 items €9", "Total 3 items £9", "合計 点数3 9 円",
    "Total 3 items 24.80 USD", "Ｔｏｔａｌ 900", "お買い上げ 900", "お買上 900", "請求額 900", "合 計 900", "総 計 900",
    "Total itemized 900",
  ])
  func knowsATotalByItsNames(_ words: String) {
    #expect([line(words, 0.4, 0.2)].spot(for: .amount(UUID())) != nil)
  }
  @Test(arguments: ["Subtotal", "Sub-Total", "小計", "03-1234"])
  func takesNothingElseForATotalOrADay(_ words: String) {
    #expect([line(words, 0.4, 0.2)].spot(for: .amount(UUID())) == nil)
    #expect([line(words, 0.4, 0.2)].spot(for: .isDay(UUID())) == nil)
  }
  @Test func staysInsideThePicture() throws {
    let edge = FoundLine(words: "合計", place: CGRect(x: 0, y: 0, width: 1, height: 0.1))
    let spot = try #require([edge].spot(for: .amount(UUID())))
    #expect(spot.minX == 0 && spot.minY == 0 && spot.maxX == 1)
  }
  @Test func theOtherQuestionsAreAboutNoOnePart() {
    for question in [HandedPicture.Question.isSame(UUID()), .makeNotebook, .what(nil), .isSeen] {
      #expect(lines.spot(for: question) == nil)
    }
  }
}
