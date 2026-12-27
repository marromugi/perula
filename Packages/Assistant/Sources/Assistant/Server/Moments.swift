import Foundation
import OpenAPIRuntime

/// Moments as the server and Claude read them: written in the person's own time zone, so that 15:00 on the calendar
/// is 15:00 to Claude, and read with or without fractions of a second.
package nonisolated struct Moments: DateTranscoder {
  private static let style = Date.ISO8601FormatStyle(timeZoneSeparator: .colon)

  package func encode(_ date: Date) -> String {
    var style = Self.style
    style.timeZone = .current
    return date.formatted(style)
  }

  package func decode(_ text: String) throws -> Date {
    do {
      return try Self.style.parse(text)
    } catch {
      return try Date.ISO8601FormatStyle(
        timeZoneSeparator: .colon, includingFractionalSeconds: true
      ).parse(text)
    }
  }

  package static let decoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      try Moments().decode(decoder.singleValueContainer().decode(String.self))
    }
    return decoder
  }()
}
