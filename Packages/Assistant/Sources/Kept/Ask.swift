import Foundation

/// What is asked for in one short Japanese sentence, read by fixed rules: the same words always give the same time, and nothing leaves the phone.
public struct Ask: Equatable {
  public var title: String
  public var cue: Cue
  public var date: Date?
  public var isPlan: Bool
  /// The place said other than home, known or not. `Place.car` for the car.
  public var place: String?

  /// What the person's own car is called.
  nonisolated static let ownCar = "(?:(?:自分|私|わたし|僕|ぼく|俺|うち|家)の)?(?:車|クルマ|くるま|マイカー|愛車)\\s*"

  public static func read(
    _ sentence: String, places: [String] = [], now: Date = .now, calendar: Calendar = .current
  ) -> Ask {
    var reader = Reader(rest: plain(sentence), now: now, calendar: calendar)
    let date = reader.date()
    var place: String?, placed: Cue?
    if date == nil, let cue = reader.car() {
      (place, placed) = (Place.car, cue)
    } else if date == nil {
      let names = places.filter { !["家", "自宅", "うち"].contains($0) }.sorted { $0.count > $1.count }
        .map { NSRegularExpression.escapedPattern(for: plain($0)) }.joined(separator: "|")
      let arrive = "に(?:着いたら|ついたら|着いた(?:時|とき)|着く(?:時|とき)|到着したら)",
        leave = "を(?:出たら|出る(?:時|とき)|出た(?:時|とき))"
      // A name not known yet counts only with words that need a place.
      for (pattern, cue)
        in (names.isEmpty
        ? []
        : [
          ("(\(names))(?:\(arrive)|に(?:行ったら|行く(?:時|とき)|行った(?:時|とき)))", Cue.home),
          ("(\(names))(?:\(leave)|の?帰りに?)", .leaving),
        ]) + [
          ("^(?!家に|家を|自宅|うちに|うちを)([^、。\\s]{1,12}?)\(arrive)", .home),
          ("^(?!家に|家を|自宅|うちに|うちを)([^、。\\s]{1,12}?)\(leave)", .leaving),
        ]
      {
        if let m = reader.take(pattern) {
          place = places.first { plain($0) == m[1] } ?? m[1]; placed = cue; break
        }
      }
    }
    let cue: Cue =
      placed
      ?? (date != nil
        ? .time
        : reader.take(
          "(?:(?:家|自宅|うち)を出たら|(?:家|自宅|うち)を出る(?:時|とき|前)|出かけ(?:る(?:時|とき|前)|たら|に)|出る(?:時|とき|前)|出がけ|外出(?:時|する(?:時|とき)|したら))"
        ) != nil
          ? .leaving
          : reader.take("(?:(?:家|自宅|うち)に(?:着いたら|帰ったら|ついたら)|(?:家に)?帰った(?:ら|時|とき)|帰宅(?:したら|時|後))")
            != nil ? .home : .undecided)
    let asked =
      reader.take(
        "(?:(?:って|と|を|こと)*(?:言って|いって|教えて|思い出させて|リマインドして|リマインド|知らせて|通知して|伝えて)(?:ください|下さい|ほしい|欲しい|ね|よ)*)[。、!！]*$"
      ) != nil
    let title = reader.rest.trimmingCharacters(
      in: .whitespacesAndNewlines.union(.init(charactersIn: "、。,.")))
    let plan =
      "歯医者|病院|美容院|美容室|医者|検診|健診|打ち合わせ|打合せ|会議|ミーティング|面談|面接|予約|ランチ|ディナー|夕飯|飲み会|食事|デート|結婚式|セミナー|レッスン|ライブ|コンサート|映画|旅行|会う|集合"
    return Ask(
      title: title.isEmpty ? sentence.trimmingCharacters(in: .whitespacesAndNewlines) : title,
      cue: cue, date: date,
      isPlan: date != nil && !asked && title.range(of: plan, options: .regularExpression) != nil,
      place: place)
  }

  /// Digits in one form, whether typed wide or said and written in kanji.
  private static func plain(_ text: String) -> String {
    var out = String(
      text.map { c in
        c.isWholeNumber && !"一二三四五六七八九十〇".contains(c)
          ? c.wholeNumberValue.map { $0 < 10 ? Character("\($0)") : c } ?? c
          : c == "：" ? ":" : c == "／" ? "/" : c
      })
    // Spaces around a number are only for looks: 夜 8 時に.
    out = out.replacing(/([0-9])[ 　]+([時分日月年週半])/) { "\($0.1)\($0.2)" }.replacing(
      /([ぁ-んァ-ヶ一-龠])[ 　]+([0-9])/
    ) { "\($0.1)\($0.2)" }.replacing(/([時月])[ 　]+([0-9])/) { "\($0.1)\($0.2)" }
    let digits: [Character: Int] = [
      "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
    ]
    while let found = out.range(
      of: "[一二三四五六七八九十]+(?=時|月[一二三四五六七八九十0-9]|日(?!曜)|分後|分(?:に|$)|週間後)", options: .regularExpression)
    {
      var total = 0, one = 0
      for c in out[found] {
        if c == "十" { total += max(one, 1) * 10; one = 0 } else { one = digits[c] ?? 0 }
      }
      out.replaceSubrange(found, with: "\(total + one)")
    }
    return out
  }

  private struct Reader {
    var rest: String
    let now: Date, calendar: Calendar

    /// Takes the words out along with the particle that tied them to the rest.
    mutating func take(_ pattern: String) -> [String]? {
      let tie = "(?:までに|まで|から|ごろに?|頃に?|くらいに?|(?:に|の)(?![んくわりみどれ])|は(?![ぁ-ん])|[、,\\s　])*"
      guard let regex = try? NSRegularExpression(pattern: "(?:\(pattern))\(tie)"),
        let match = regex.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
        let all = Range(match.range, in: rest)
      else { return nil }
      let groups = (0..<match.numberOfRanges).map {
        Range(match.range(at: $0), in: rest).map { String(rest[$0]) } ?? ""
      }
      rest.removeSubrange(all)
      return groups
    }

    /// The car, unless what stands right before it makes it another, as in 電車, 友達の車 and 借りた車.
    mutating func car() -> Cue? {
      let car = "(?:^|(?<=[、。,\\s　・「をにはでてと]|もし|(?:私|僕|俺)が|今度|次|次回|毎回))\(ownCar)"
      let getIn =
        "に?\\s*(?:(?:乗|の)(?:ったら|(?:る|った)(?:時(?![間刻期計代々])|とき))|乗り(?:込|こ)んだら)|に(?:着いたら|戻ったら)"
      let getOut =
        "(?:を|から)?\\s*(?:降|お)り(?:たら|(?:る|た)(?:時(?![間刻期計代々])|とき))|(?:を|から)出(?:たら|(?:る|た)(?:時(?![間刻期計代々])|とき))"
      if take("\(car)(?:\(getIn))") != nil { return .home }
      return take("\(car)(?:\(getOut))") != nil ? .leaving : nil
    }

    mutating func date() -> Date? {
      if let m = take("([0-9]+)時間半後") {
        return Int(m[1]).map { now.addingTimeInterval(Double($0) * 3600 + 1800) }
      }
      if let m = take("([0-9]+)(分|時間)後"), let n = Int(m[1]) {
        return now.addingTimeInterval(Double(n) * (m[2] == "分" ? 60 : 3600))
      }
      if take("30分後|半時間後") != nil { return now.addingTimeInterval(1800) }

      let today = calendar.startOfDay(for: now)
      func after(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: days, to: today) }
      var day: Date?, part = "", isWeekday = false
      if let m = take("([0-9]+)(日|週間)後"), let n = Int(m[1]) {
        day = after(m[2] == "日" ? n : n * 7)
      } else if let m = take(
        "(?:([0-9]{4})年)?([0-9]{1,2})(?:月|/)([0-9]{1,2})日?(?:[(（][月火水木金土日][)）])?")
      {
        guard let month = Int(m[2]), let number = Int(m[3]) else { return nil }
        let year = Int(m[1]) ?? calendar.component(.year, from: now)
        day = exact(year, month, number)
        if m[1].isEmpty, let found = day, found < today { day = exact(year + 1, month, number) }
      } else if let m = take("(今週|来週|再来週)?の?([月火水木金土日])曜日?"),
        let index = Array("月火水木金土日").firstIndex(of: Character(m[2]))
      {
        // Weeks start on Monday, as they are spoken of.
        let current = (calendar.component(.weekday, from: today) + 5) % 7
        let weeks = ["今週": 0, "来週": 1, "再来週": 2][m[1]]
        isWeekday = weeks == nil
        day = after(weeks.map { index - current + $0 * 7 } ?? (index - current + 7) % 7)
      } else if take("明後日|あさって") != nil {
        day = after(2)
      } else if let m = take("明日の?|あした|あす(?!か)|明朝|明晩|翌日") {
        day = after(1); part = m[0].hasPrefix("明朝") ? "朝" : m[0].hasPrefix("明晩") ? "夜" : ""
      } else if let m = take("今日|きょう|今夜|今晩|今朝") {
        day = today;
        part = m[0].hasPrefix("今夜") || m[0].hasPrefix("今晩") ? "夜" : m[0].hasPrefix("今朝") ? "朝" : ""
      } else if take("来週") != nil {
        day = after(7)
      } else if let m = take("([0-9]{1,2})日(?!間|後|分)"), let number = Int(m[1]) {
        let c = calendar.dateComponents([.year, .month], from: now)
        guard let year = c.year, let month = c.month else { return nil }
        day = (0..<3).compactMap {
          exact(year + (month - 1 + $0) / 12, (month - 1 + $0) % 12 + 1, number)
        }.first { $0 >= today }
      }
      // A part of the day counts as a time only next to a number, or where it says when: 夜に, not 夜ごはん or 朝食.
      let names = "朝一|朝|午前|お昼|昼|正午|午後|夕方|夜中|深夜|夜|晩"
      if let m = take("(\(names))の?(?=[0-9]{1,2}(?:時(?!間)|:))") ?? take(
        "(\(names))(?=に|まで|、|\\s|　|$)") ?? (day != nil ? take("(\(names))(?![ご食飯寝])") : nil)
      {
        part = m[1]
      }

      var hour: Int?, minute = 0
      if let m = take("([0-9]{1,2}):([0-9]{2})") {
        hour = Int(m[1]); minute = Int(m[2]) ?? 0
      } else if let m = take("([0-9]{1,2})時(?!間)(?:(半)|([0-9]{1,2})分)?") {
        hour = Int(m[1]); minute = m[2].isEmpty ? Int(m[3]) ?? 0 : 30
      }
      guard day != nil || hour != nil || !part.isEmpty, minute < 60, (hour ?? 0) <= 29 else {
        return nil
      }

      var ahead = 0
      if let h = hour {
        switch part {
        case "午後", "夕方": if h < 12 { hour = h + 12 }
        case "昼", "お昼": if h < 6 { hour = h + 12 }
        case "夜", "晩":
          if h == 12 {
            hour = 0; ahead = 1
          } else if h >= 5, h < 12 {
            hour = h + 12
          } else if h < 5 {
            ahead = 1
          }
        case "深夜", "夜中": if h == 12 { hour = 0 }; if (hour ?? 0) < 6 { ahead = 1 }
        case "":
          if day == nil {
            // The next time the clock shows it, taking small hours as afternoon.
            let hours = h == 0 || h > 12 ? [h] : h < 6 ? [h + 12] : h == 12 ? [12] : [h, h + 12]
            return (0..<2).flatMap { d in hours.map { (d, $0) } }.compactMap {
              at(after($0), $1, minute)
            }.first { $0 > now }
          }
          if h > 0, h < 6 { hour = h + 12 }
        default: break
        }
      } else {
        hour =
          [
            "朝一": 7, "朝": 8, "午前": 10, "お昼": 12, "昼": 12, "正午": 12, "午後": 14, "夕方": 17, "夜": 20,
            "晩": 20, "深夜": 23, "夜中": 23,
          ][part] ?? 9
      }
      guard let base = day ?? after(0),
        let chosen = calendar.date(byAdding: .day, value: ahead, to: base),
        let found = at(chosen, hour ?? 9, minute)
      else { return nil }
      if found > now { return found }
      if isWeekday { return calendar.date(byAdding: .day, value: 7, to: found) }
      return day == nil ? calendar.date(byAdding: .day, value: 1, to: found) : found
    }

    private func at(_ day: Date?, _ hour: Int, _ minute: Int) -> Date? {
      guard let day, let whole = calendar.date(byAdding: .day, value: hour / 24, to: day) else {
        return nil
      }
      return calendar.date(bySettingHour: hour % 24, minute: minute, second: 0, of: whole)
    }

    private func exact(_ year: Int, _ month: Int, _ day: Int) -> Date? {
      let c = DateComponents(year: year, month: month, day: day)
      guard c.isValidDate(in: calendar) else { return nil }
      return calendar.date(from: c)
    }
  }
}
