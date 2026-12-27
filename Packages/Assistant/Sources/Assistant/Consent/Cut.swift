import Foundation

extension String {
  /// Nothing where the server would find it blank. It takes off what is blank at the ends, a byte order mark too.
  nonisolated func sent(toUTF16 limit: Int) -> String? {
    let blank = CharacterSet.whitespacesAndNewlines.union(["\u{FEFF}"])
    let words = trimmingCharacters(in: blank).cut(toUTF16: limit)
    return words.isEmpty ? nil : words
  }

  /// The server counts UTF-16 units. A character is kept whole or left out.
  package nonisolated func cut(toUTF16 limit: Int) -> String {
    guard utf16.count > limit else { return self }
    var size = 0
    return String(
      prefix { character in
        size += character.utf16.count
        return size <= limit
      })
  }
}
