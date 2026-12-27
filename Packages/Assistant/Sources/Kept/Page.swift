import Foundation

/// What a web page says, taken from its HTML.
public nonisolated enum Page {
  /// What the page says of itself, for others to show along with a link to it.
  public static func description(_ html: String) -> String? {
    let tags = metas(html)
    for name in ["og:description", "twitter:description", "description"] {
      for tag in tags
      where (attribute("property", of: tag) ?? attribute("name", of: tag))?.lowercased() == name {
        let words = signs(attribute("content", of: tag) ?? "")
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty { return words }
      }
    }
    return nil
  }

  /// Every `<meta …>`. A `>` inside a quoted value does not end it, and only a quote right after `=` opens one.
  private static func metas(_ html: String) -> [String] {
    let all = Array(html.utf8), name = Array("meta".utf8)
    var tags: [String] = []
    // Where the search for a closing quote has once come up empty, a later one would too.
    var unclosed: Set<UInt8> = []
    var at = 0
    while let start = all[at...].firstIndex(of: UInt8(ascii: "<")) {
      at = start + 1
      let after = at + name.count
      guard after < all.count, all[at..<after].map({ $0 | 0x20 }) == name,
        all[after] == UInt8(ascii: "/") || isSpace(all[after])
      else { continue }
      var end = after, isValue = false
      while end < all.count, all[end] != UInt8(ascii: ">") {
        let byte = all[end]
        if isValue, byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'"),
          !unclosed.contains(byte)
        {
          if let close = all[(end + 1)...].firstIndex(of: byte) {
            end = close
          } else {
            unclosed.insert(byte)
          }
        }
        isValue = byte == UInt8(ascii: "=") || isValue && isSpace(byte)
        end += 1
      }
      guard end < all.count else { break }
      tags.append(String(decoding: all[start...end], as: UTF8.self))
      at = end + 1
    }
    return tags
  }
  private static func isSpace(_ byte: UInt8) -> Bool {
    byte == 0x20 || (0x09...0x0D).contains(byte)
  }

  private static func attribute(_ name: String, of tag: String) -> String? {
    let pattern = "\\s\(name)\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s\"'>]+)"
    guard let found = tag.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
      let equals = tag[found].firstIndex(of: "=")
    else { return nil }
    let value = tag[found][equals...].dropFirst().drop(while: \.isWhitespace)
    guard let quote = value.first, quote == "\"" || quote == "'" else { return String(value) }
    return String(value.dropFirst().dropLast())
  }

  private static func signs(_ text: String) -> String {
    let named = [
      ("&nbsp;", " "), ("&yen;", "¥"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
      ("&#39;", "'"), ("&#039;", "'"), ("&amp;", "&"),
    ]
    let numbered = text.replacing(/&#(?:[xX]([0-9A-Fa-f]{1,6})|([0-9]{1,7}));/) { match in
      let code = match.1.flatMap { UInt32($0, radix: 16) } ?? match.2.flatMap { UInt32($0) }
      return code.flatMap { $0 < 32 ? nil : Unicode.Scalar($0) }.map { String(Character($0)) }
        ?? String(match.0)
    }
    return named.reduce(numbered) { $0.replacing($1.0, with: $1.1) }
  }

  /// The words a reader would see, each line once.
  public static func plain(_ html: String) -> String {
    func change(_ text: String, _ pattern: String, _ new: String) -> String {
      text.replacingOccurrences(
        of: pattern, with: new, options: [.regularExpression, .caseInsensitive])
    }
    var out = change(html, #"(?s)<!--.*?-->"#, " ")
    out = change(out, #"(?s)<(script|style|noscript|svg|head|nav|footer)\b.*?</\1>"#, " ")
    out = change(
      change(out, #"<br\s*/?>|</(p|div|li|tr|h\d|dt|dd|section)>"#, "\u{E001}"), #"(?s)<[^>]+>"#,
      " ")
    out = signs(out)
    var seen = Set<String>()
    let lines = out.split(separator: "\u{E001}").map {
      $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty && seen.insert($0).inserted }
    return lines.joined(separator: "\n")
  }
}
