import Foundation

/// A stretch of an answer's words, drawn in one way.
nonisolated public struct Span: Equatable, Sendable {
  public enum Style: Sendable { case bold, italic, struck, code }
  public var text: String
  public var styles: Set<Style>
  public var link: URL?

  public init(_ text: String, _ styles: Set<Style> = [], link: URL? = nil) {
    self.text = text
    self.styles = styles
    self.link = link
  }
}

/// One part of an answer, from the Markdown that Claude writes.
nonisolated public enum Passage: Equatable, Sendable {
  public enum Mark: Equatable, Sendable { case dot, number(Int), box(isTicked: Bool) }
  public enum Side: Sendable { case leading, center, trailing }

  case text([Span])
  /// From 1, the largest, to 6.
  case heading(Int, [Span])
  case item(Mark, depth: Int, [Span])
  case quote([Passage])
  case code(String)
  /// Every row has as many cells as there are sides.
  case table(sides: [Side], head: [[Span]], rows: [[[Span]]])
  case rule

  /// While the words still come, a mark without its end is taken to have one, so that it is never seen.
  public static func all(in words: String, isGrowing: Bool = false) -> [Passage] {
    var reader = PassageReader(
      lines: words.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(
        String.init), isGrowing: isGrowing)
    return reader.read()
  }
}

nonisolated private struct PassageReader {
  let lines: [String]
  let isGrowing: Bool
  private var next = 0
  private var found: [Passage] = []
  private var paragraph: [String] = []
  /// How far in each list around the current item begins.
  private var indents: [Int] = []

  init(lines: [String], isGrowing: Bool) {
    self.lines = lines
    self.isGrowing = isGrowing
  }

  mutating func read() -> [Passage] {
    while next < lines.count {
      let line = lines[next], bare = line.trimmingCharacters(in: .whitespaces)
      if bare.isEmpty {
        endParagraph()
        next += 1
      } else if let fence = bare.prefixMatch(of: /`{3,}|~{3,}/) {
        endParagraph()
        readCode(until: String(fence.output), indent: line.prefix { $0 == " " }.count)
      } else if bare.wholeMatch(of: /(?:-\s*){3,}|(?:\*\s*){3,}|(?:_\s*){3,}/) != nil {
        endList()
        found.append(.rule)
        next += 1
      } else if let heading = bare.wholeMatch(of: /(#{1,6})\s+(.*?)(?:\s+#+)?/) {
        endList()
        found.append(.heading(heading.1.count, spans(heading.2)))
        next += 1
      } else if bare.hasPrefix(">") {
        endList()
        readQuote()
      } else if let sides = tableSides() {
        endList()
        readTable(sides)
      } else if let item = line.wholeMatch(of: /(\s*)(?:[-*+•]|(\d{1,3})[.)])\s+(.*)/) {
        endParagraph()
        add(indent: item.1.count, number: item.2.flatMap { Int($0) }, item.3)
        next += 1
      } else {
        // Indented under an item, it goes on with that item.
        if paragraph.isEmpty, line.first?.isWhitespace == true, !indents.isEmpty,
          case .item(let mark, let depth, let before)? = found.last
        {
          found[found.count - 1] = .item(
            mark, depth: depth, before + [Span("\n")] + spans(bare[...]))
        } else {
          if paragraph.isEmpty { indents = [] }
          paragraph.append(bare)
        }
        next += 1
      }
    }
    endParagraph()
    return found
  }

  private func spans(_ words: Substring) -> [Span] {
    SpanReader(words, isGrowing: isGrowing && next >= lines.count - 1).read()
  }
  private mutating func endParagraph() {
    guard !paragraph.isEmpty else { return }
    let words = paragraph.joined(separator: "\n")
    paragraph = []
    let isLast = isGrowing && next >= lines.count
    found.append(.text(SpanReader(words[...], isGrowing: isLast).read()))
  }
  private mutating func endList() {
    endParagraph()
    indents = []
  }

  private mutating func add(indent: Int, number: Int?, _ words: Substring) {
    while let last = indents.last, last > indent { indents.removeLast() }
    if indents.last != indent { indents.append(indent) }
    let depth = indents.count - 1
    if let number {
      found.append(.item(.number(number), depth: depth, spans(words)))
    } else if let box = words.prefixMatch(of: /\[([ xX])\]\s+/) {
      found.append(
        .item(.box(isTicked: box.1 != " "), depth: depth, spans(words[box.range.upperBound...])))
    } else {
      found.append(.item(.dot, depth: depth, spans(words)))
    }
  }

  private mutating func readCode(until fence: String, indent: Int) {
    next += 1
    var code: [String] = []
    while next < lines.count {
      let line = lines[next], bare = line.trimmingCharacters(in: .whitespaces)
      next += 1
      if bare.hasPrefix(fence), bare.allSatisfy({ $0 == fence.first }) { break }
      code.append(String(line.dropFirst(min(indent, line.prefix { $0 == " " }.count))))
    }
    found.append(.code(code.joined(separator: "\n")))
  }

  private mutating func readQuote() {
    var inside: [String] = []
    while next < lines.count {
      let bare = lines[next].trimmingCharacters(in: .whitespaces)
      guard bare.hasPrefix(">") else { break }
      inside.append(String(bare.dropFirst(bare.hasPrefix("> ") ? 2 : 1)))
      next += 1
    }
    var reader = PassageReader(lines: inside, isGrowing: isGrowing && next >= lines.count)
    found.append(.quote(reader.read()))
  }

  /// Nothing where no table begins: it takes a head and the line under it.
  private func tableSides() -> [Passage.Side]? {
    guard lines[next].contains("|"), next + 1 < lines.count, lines[next + 1].contains("|") else {
      return nil
    }
    let under = Self.cells(lines[next + 1])
    guard under.allSatisfy({ $0.wholeMatch(of: /:?-+:?/) != nil }),
      under.count == Self.cells(lines[next]).count
    else { return nil }
    return under.map {
      switch ($0.hasPrefix(":"), $0.hasSuffix(":")) {
      case (true, true): .center
      case (false, true): .trailing
      default: .leading
      }
    }
  }
  private mutating func readTable(_ sides: [Passage.Side]) {
    let head = Self.cells(lines[next]).map { spans($0[...]) }
    next += 2
    var rows: [[[Span]]] = []
    while next < lines.count, lines[next].contains("|") {
      let cells = Self.cells(lines[next]).prefix(sides.count).map { spans($0[...]) }
      rows.append(cells + Array(repeating: [], count: sides.count - cells.count))
      next += 1
    }
    found.append(.table(sides: sides, head: head, rows: rows))
  }
  private static func cells(_ line: String) -> [String] {
    var bare = line.trimmingCharacters(in: .whitespaces)[...]
    if bare.hasPrefix("|") { bare.removeFirst() }
    if bare.hasSuffix("|"), !bare.hasSuffix("\\|") { bare.removeLast() }
    var cells = [""], isEscaped = false
    for letter in bare {
      if letter == "|", !isEscaped {
        cells.append("")
      } else {
        if letter == "|" { cells[cells.count - 1].removeLast() }
        cells[cells.count - 1].append(letter)
      }
      isEscaped = letter == "\\" && !isEscaped
    }
    return cells.map { $0.trimmingCharacters(in: .whitespaces) }
  }
}

/// Reads what is marked within a line. Markdown's own rules do not see bold that ends in a Japanese mark, as in
/// **2,900,000 円〜**だよ, so here a mark needs only something other than a space on its inner side.
nonisolated private struct SpanReader {
  private let letters: [Character]
  private let isGrowing: Bool

  init(_ words: Substring, isGrowing: Bool) {
    letters = Array(words)
    self.isGrowing = isGrowing
  }

  func read() -> [Span] { spans(letters[...], [], nil) }

  private static let marks: [(mark: [Character], styles: Set<Span.Style>)] = [
    (["*", "*", "*"], [.bold, .italic]), (["*", "*"], [.bold]), (["_", "_"], [.bold]),
    (["~", "~"], [.struck]), (["*"], [.italic]), (["_"], [.italic]),
  ]

  private func spans(_ part: ArraySlice<Character>, _ styles: Set<Span.Style>, _ link: URL?)
    -> [Span]
  {
    var found: [Span] = [], plain = "", at = part.startIndex
    func flush() {
      if !plain.isEmpty { found.append(Span(plain, styles, link: link)) }
      plain = ""
    }
    while at < part.endIndex {
      let letter = part[at], after = at + 1
      if letter == "\\", after < part.endIndex, part[after].isASCII,
        part[after].isPunctuation || part[after].isSymbol
      {
        plain.append(part[after])
        at += 2
      } else if letter == "`", let (inside, end) = code(at, part) {
        flush()
        if !inside.isEmpty { found.append(Span(inside, styles.union([.code]), link: link)) }
        at = end
      } else if link == nil, let (inside, url, end) = linked(at, part) {
        flush()
        found += spans(inside, styles, url)
        at = end
      } else if let (inside, more, end) = marked(at, part) {
        flush()
        found += spans(inside, styles.union(more), link)
        at = end
      } else {
        plain.append(letter)
        at += 1
      }
    }
    flush()
    return found
  }

  /// Whether more words may still come right after this part.
  private func isOpen(_ part: ArraySlice<Character>) -> Bool {
    isGrowing && part.endIndex == letters.endIndex
  }

  private func code(_ at: Int, _ part: ArraySlice<Character>) -> (String, Int)? {
    let count = part[at...].prefix { $0 == "`" }.count, start = at + count
    var end = start
    while end < part.endIndex {
      let run = part[end...].prefix { $0 == "`" }.count
      if run == count {
        return (String(part[start..<end]).trimmingCharacters(in: .whitespaces), end + run)
      }
      end += max(run, 1)
    }
    return isOpen(part) ? (String(part[start...]), part.endIndex) : nil
  }

  private func marked(_ at: Int, _ part: ArraySlice<Character>) -> (
    ArraySlice<Character>, Set<Span.Style>, Int
  )? {
    for (mark, styles) in Self.marks where part[at...].starts(with: mark) {
      let start = at + mark.count
      guard start < part.endIndex else {
        return isOpen(part) ? (part[start...], styles, start) : nil
      }
      guard !part[start].isWhitespace, part[start] != mark[0] else { continue }
      // 2*3*4 and snake_case hold no marks.
      if mark.count == 1 || mark[0] == "_", at > part.startIndex, joins(part[at - 1], mark[0]) {
        continue
      }
      if let end = end(of: mark, from: start, part) {
        return (part[start..<end], styles, end + mark.count)
      }
      if isOpen(part) {
        // The first half of the mark that ends it.
        let hasHalf = mark.count > 1 && part.last == mark[0] && part.endIndex - 1 > start
        return (part[start..<(part.endIndex - (hasHalf ? 1 : 0))], styles, part.endIndex)
      }
    }
    return nil
  }
  private func end(of mark: [Character], from start: Int, _ part: ArraySlice<Character>) -> Int? {
    var at = start
    while at < part.endIndex {
      if part[at] == "\\" {
        at += 2
      } else if part[at] == "`", let (_, end) = code(at, part) {
        at = end
      } else if part[at] == mark[0] {
        let run = part[at...].prefix { $0 == mark[0] }.count, after = at + run
        let isEnd =
          at > start && !part[at - 1].isWhitespace
          && !((mark.count == 1 || mark[0] == "_") && after < part.endIndex
            && joins(part[after], mark[0]))
        // In **a *b*** the inner mark ends first.
        if isEnd, run == mark.count || run == 3 { return after - mark.count }
        at = after
      } else {
        at += 1
      }
    }
    return nil
  }
  private func joins(_ letter: Character, _ mark: Character) -> Bool {
    (letter.isLetter || letter.isNumber) && (mark == "_" || letter.isASCII)
  }

  private func linked(_ at: Int, _ part: ArraySlice<Character>) -> (
    ArraySlice<Character>, URL, Int
  )? {
    if part[at] == "[" || (part[at] == "!" && part[at...].starts(with: ["!", "["])) {
      let start = at + (part[at] == "!" ? 2 : 1)
      guard let close = part[start...].firstIndex(of: "]"), close > start,
        part[close...].starts(with: ["]", "("])
      else { return nil }
      var depth = 0
      for end in (close + 1)..<part.endIndex {
        if part[end] == "(" { depth += 1 }
        if part[end] == ")" { depth -= 1 }
        guard depth == 0 else { continue }
        // What stands after the address is a title.
        let address = part[(close + 2)..<end].prefix { !$0.isWhitespace }
        return Self.page(address).map { (part[start..<close], $0, end + 1) }
      }
      return nil
    }
    let isHeld = part[at] == "<", start = at + (isHeld ? 1 : 0)
    guard part[start...].starts(with: "https://") || part[start...].starts(with: "http://") else {
      return nil
    }
    // An address ends where Japanese begins.
    var address = part[start...].prefix {
      $0.isASCII && !$0.isWhitespace && !"<>\"`*|".contains($0)
    }
    if isHeld {
      guard address.endIndex < part.endIndex, part[address.endIndex] == ">" else { return nil }
      return Self.page(address).map { (address, $0, address.endIndex + 1) }
    }
    while let last = address.last,
      ".,:;!?'".contains(last) || (last == ")" && !address.contains("("))
    { address.removeLast() }
    return Self.page(address).map { (address, $0, address.endIndex) }
  }
  /// Only pages of the web: any other address could start something in another app.
  private static func page(_ address: ArraySlice<Character>) -> URL? {
    guard let url = URL(string: String(address)),
      ["http", "https"].contains(url.scheme?.lowercased()),
      url.host()?.isEmpty == false
    else { return nil }
    return url
  }
}
