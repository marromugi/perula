import Foundation

#if canImport(CoreGraphics)
  import CoreGraphics
#endif

/// A line of words found in a picture, and where: from 0 to 1, from the top left.
public nonisolated struct FoundLine: Equatable, Sendable {
  public var words: String
  public var place: CGRect
  public init(words: String, place: CGRect) { (self.words, self.place) = (words, place) }
}

extension [FoundLine] {
  /// The part of the picture the person needs to see to answer, as wide as the words beside it reach.
  public func spot(for question: HandedPicture.Question) -> CGRect? {
    let line: FoundLine?
    switch question {
    case .isAmount, .amount:
      let named = filter { $0.isOfTotal(beside: row($0)) }
      line = named.first { row($0).contains { $0.plain.contains(/[0-9]/) } } ?? named.first
    case .isDay: line = first { $0.hasDay }
    case .isSame, .makeNotebook, .isSeen, .what: return nil
    }
    guard let line else { return nil }
    let row = row(line).reduce(line.place) { $0.union($1.place) }
    return row.insetBy(dx: -0.03, dy: -row.height * 0.4).intersection(
      CGRect(x: 0, y: 0, width: 1, height: 1))
  }
  private func row(_ line: FoundLine) -> [FoundLine] {
    filter { $0.place.midY > line.place.minY && $0.place.midY < line.place.maxY }
  }
}

extension FoundLine {
  /// Full-width digits and signs are read as the usual ones.
  fileprivate var plain: String { words.precomposedStringWithCompatibilityMapping }
  /// A count, a day or thanks may be called the same. An amount beside it settles that it is the total.
  fileprivate func isOfTotal(beside row: [FoundLine]) -> Bool {
    let plain = plain
    guard plain.contains(/合\s*計|総\s*計|お買い?上げ?|ご?請求|(?i:\btotal\b)/),
      !plain.contains(/小\s*計|(?i:sub\s*-?total)/)
    else { return false }
    return row.contains { $0.hasAmount }
      || !plain.contains(/点\s*数|上げ?日|請求書|ありがとう|(?i:\bitems?\b|\bqty\b)/)
  }
  private var hasAmount: Bool {
    plain.contains(
      /[¥$€£]\s*[0-9]|[0-9],[0-9]{3}|[0-9]\s*円|(?:^|[^0-9.])[0-9]+\.[0-9]{2}(?:[^0-9.]|$)/)
  }
  fileprivate var hasDay: Bool {
    let plain = plain
    return plain.contains(/[0-9]{1,2}\s*月\s*[0-9]{1,2}\s*日/)
      // The year first, also counted from 2019. The time may be read as one with the day.
      || plain.contains(
        /(?:(?:^|[^0-9,.\-\/])(?:20)?[0-9]{2}|(?:(?:^|[^A-Za-z])R|令和)\s*[0-9])\s*[年\/.\-]\s*(?:1[0-2]|0?[1-9])\s*[月\/.\-]\s*(?:3[01]|[12][0-9]|0?[1-9])(?:[^0-9\-]|$|-?[0-9]{1,2}:)/
      )
      // The year last. Two digits after a hyphen are more often an address.
      || plain.contains(
        /(?:^|[^0-9,.\-\/])(?:3[01]|[12][0-9]|0?[1-9])[\/.\-](?:3[01]|[12][0-9]|0?[1-9])(?:[\/.\-]20|[\/.])[0-9]{2}(?:[^0-9.\-\/]|\.?$|-?[0-9]{1,2}:)/
      )
  }
}
