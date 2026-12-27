import Foundation

/// What is decided on the iPhone about something handed over, by fixed rules, before and after Claude reads it.
public enum Handed {
  /// Whether a sentence is about something to keep or to look up, not something to be told later.
  public static func isForNotebook(_ sentence: String) -> Bool {
    sentence.contains(
      /ノート|記録|残し|残す|つけて(?:おいて|ください|ほしい|$)|いくら|[0-9０-９,，]+ ?円|読み終|読了|(?:読んだ|飲んだ|食べた|使った|払った|買った|観た|見た)(?:よ|！|!|。|$)/
    )
  }

  /// Whether a sentence said on the first screen goes to a notebook. An amount that is hoped for or asked about is talked
  /// over instead: 「6000円に収めたい」, but not 「ランチ 1,200円、予算内だった」.
  public static func isToKeep(_ sentence: String) -> Bool {
    guard isForNotebook(sentence) else { return false }
    // What is quoted or put in brackets is a title or a remark.
    let bare = sentence.replacing(/「[^」]*」|『[^』]*』|（[^）]*）|\([^)]*\)/, with: "")
    let plain = bare.contains(/[^\s。.！!？?]/) ? bare : sentence
    let isAsked = plain.contains(/ノート|記録|残し|残す|つけて(?:おいて|ください|ほしい|$)|いくら/)
    let isSpent = plain.contains(
      /(?:(?:^|[^た])った|(?:^|[^あ])した|(?:^|[^いるなう])んだ|れた|えた|けた|めた|べた|[観見]た)(?!い|ら|かい|方|ほう)|円[くぐ]らいかな/)
    return isAsked || isSpent || !isHope(plain)
  }
  private static func isHope(_ sentence: String) -> Bool {
    let words = sentence.replacing(/つめたい|[ほ欲]しい[物もの]+リスト/, with: "")
    let isLimit = words.contains(
      /円(?:以内|以下|未満|まで[でにのな]|前後で|[くぐ]らい[でのに]|って|なら|だと|あれば|あったら|に(?:収|抑|おさ))|予算[はが、]?[ 　]*[0-9０-９]/
    )
    let isSearch = words.contains(
      /円[ので].*(?:探|教え|考え|選(?:んで|ぼ|びたい)|おすすめ(?![ァ-ヶ])|泊ま(?:れ|る|ろう)|行け|足り|でき(?:る|ます|ない)|何|どこ)/)
    let isWish =
      words.contains(
        /[いきぎしちにびみりえけげせてねべめれ見](?:たい(?:な[ぁあ]?|です|から|けど|んだ|と思う)?(?:$|[。.！!、,… ])|たくて)|[ほ欲]しい/
      )
      // 「カフェ 800円、次はケーキ食べたい」 was spent first.
      && !words.contains(/円(?:[、。]|[ 　]*また)/)
    let isQuestion = words.contains(
      /(?:[?？]|かな[ぁあ]?|[すま]か|がいい|(?:^|[^ぶ])どう(?:する|しよう|思う)?)[。… ]*$/)
    return isLimit || isSearch || isWish || isQuestion
  }

  /// Hides numbers that look like a card's, a phone's, or a member's. Amounts and dates stay.
  public static func hidden(_ words: String) -> String {
    words.split(separator: "\n", omittingEmptySubsequences: false).map { hide(String($0)) }.joined(
      separator: "\n")
  }
  private static func hide(_ line: String) -> String {
    let plain = String(
      line.map { c in
        c.wholeNumberValue.flatMap { "０" <= c && c <= "９" ? Character("\($0)") : nil }
          ?? ("‐‑–—−－".contains(c) ? "-" : c)
      })
    // Only numbers are put in one form; a line without any stays as it was.
    guard plain.contains(where: { "0" <= $0 && $0 <= "9" }) else { return line }
    var dates: [String] = []
    var out = change(
      change(plain, "(?<=[0-9])ー(?=[0-9])") { _ in "-" },
      #"(?<![0-9])(?:20)?[0-9]{2}([-/.])[0-9]{1,2}\1[0-9]{1,2}(?![0-9])|(?<![0-9])20[0-9]{2}[01][0-9][0-3][0-9](?![0-9]|(?:[- ][0-9]{4}){2})"#
    ) {
      dates.append($0); return "\u{E000}"
    }
    let long: (String) -> String = { $0.filter(\.isNumber).count >= 9 ? "■" : $0 }
    // A card's number in fours, or in the 4, 6 and 5 of some.
    out = change(out, #"(?:[0-9*xX•＊]{4}[-. \u3000]{0,2}){3,4}[0-9*xX•＊]{1,4}"#) { _ in "■" }
    out = change(out, #"(?<![0-9])[0-9]{4}[- ][0-9]{6}[- ][0-9]{5}(?![0-9])"#) { _ in "■" }
    // What comes before an amount, or stands inside one.
    let apart = #"(?<![0-9,¥￥\\]|[0-9]\.)"#
    out = change(out, #"[+＋][0-9]{1,3}(?:[-. \u3000]?\(?[0-9]{1,4}\)?){2,5}(?![0-9])"#, long)
    out = change(
      out, apart + #"\(?0[0-9]{1,4}\)?[-. \u3000]?[0-9]{1,4}[-. \u3000][0-9]{3,4}(?![0-9])"#, long)
    out = change(out, #"[0-9]+(?:-[0-9]+)+"#, long)
    out = change(
      out, apart + #"(?<![¥￥\\] (?!0))[0-9]{7,}(?![0-9,]*(?:円| 円(?!\p{Han})|\.[0-9]))"#
    ) { _ in "■" }
    for date in dates {
      if let mark = out.firstRange(of: "\u{E000}") { out.replaceSubrange(mark, with: date) }
    }
    return out
  }

  /// Swift's own patterns can't look at what comes before.
  private static func change(_ text: String, _ pattern: String, _ make: (String) -> String)
    -> String
  {
    guard let finder = try? NSRegularExpression(pattern: pattern) else {
      preconditionFailure("\(pattern) is no pattern")
    }
    var out = "", last = text.startIndex
    for found in finder.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
      guard let range = Range(found.range, in: text) else { continue }
      out += text[last..<range.lowerBound] + make(String(text[range]))
      last = range.upperBound
    }
    return out + text[last...]
  }

  /// Whether the words alone tell what a receipt says, so that the picture need not be sent.
  public static func areEnough(_ words: String) -> Bool {
    words.count >= 40 && words.contains(/合\s*計|総\s*計|お買い?上げ?|ご?請求|[Tt]otal|TOTAL/)
      && numbers(in: words).count >= 3
  }

  /// Every number that may be meant. 「100、200」 is two, or one whose comma was read as 「、」.
  static func anyNumbers(in words: String) -> Set<Decimal> {
    numbers(in: words).union(numbers(in: words.replacing(/、|[,，]\s+/, with: " ")))
  }

  public static func numbers(in words: String) -> Set<Decimal> {
    let plain =
      words.replacing(/([0-9０-９])\s*[,，、]\s*([0-9０-９]{3})/) { "\($0.1)\($0.2)" }.applyingTransform(
        .fullwidthToHalfwidth, reverse: false) ?? words
    return Set(
      plain.matches(of: /[0-9][0-9,]*(?:\.[0-9]+)?/).compactMap {
        Decimal(string: String($0.output).replacing(",", with: ""))
      })
  }
}
