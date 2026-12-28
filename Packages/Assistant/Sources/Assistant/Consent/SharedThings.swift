import Foundation
import ServerAPI

/// What leaves the iPhone of something that was shared: its words, and never its picture.
public struct SharedThing: Sendable {
  public var link: URL?
  public var title: String?
  public var text: String?
  public var wordsInPicture: String?
  public var note: String?
  public init(link: URL?, title: String?, text: String?, wordsInPicture: String?, note: String?) {
    self.link = link
    self.title = title
    self.text = text
    self.wordsInPicture = wordsInPicture
    self.note = note
  }
}

/// What was found in it.
public nonisolated struct SharedFinding: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable { case place, event, product, article, other }
  public struct Place: Codable, Equatable, Sendable {
    public var name: String
    public var area: String?
    init(name: String, area: String?) { (self.name, self.area) = (name, area) }
    public static func named(_ name: String, _ area: String?) -> Place {
      .init(name: name, area: area)
    }
  }
  public var kind: Kind
  public var name: String?
  public var summary: String?
  public var places: [Place]
  /// Days as they were read, like 2026-12-24 or 2026-12-24T18:00.
  public var starts: String?, ends: String?
  public var hours: String?
  public init(
    kind: Kind, name: String?, summary: String?, places: [Place], starts: String?, ends: String?,
    hours: String?
  ) {
    (self.kind, self.name, self.summary, self.places) = (kind, name, summary, places)
    (self.starts, self.ends, self.hours) = (starts, ends, hours)
  }
}

public enum SharedRefusal: Error { case signedOut, dailyLimit, failed }

/// Reads what was shared, for a person who is signed in.
public final class SharedReader {
  let server: Server
  let onSignedOut: () -> Void
  init(server: Server, onSignedOut: @escaping () -> Void) {
    self.server = server
    self.onSignedOut = onSignedOut
  }

  public func read(_ thing: SharedThing) async throws(SharedRefusal) -> SharedFinding {
    let input = Components.Schemas.SharedInput(
      timeZone: TimeZone.current.identifier,
      language: Locale.current.language.languageCode == .japanese ? .ja : .en,
      link: thing.link.flatMap { $0.absoluteString.utf16.count <= 2000 ? $0.absoluteString : nil },
      title: thing.title?.cut(toUTF16: 1000), text: thing.text?.cut(toUTF16: 10_000),
      wordsInPicture: thing.wordsInPicture?.cut(toUTF16: 10_000),
      note: thing.note?.cut(toUTF16: 500))
    do {
      let found = try await server.readShared(input)
      return .init(
        kind: .init(rawValue: found.kind.rawValue) ?? .other, name: found.name,
        summary: found.summary,
        places: found.places.map { .init(name: $0.name, area: $0.area) }, starts: found.starts,
        ends: found.ends,
        hours: found.hours)
    } catch Refusal.signedOut {
      onSignedOut()
      throw .signedOut
    } catch Refusal.dailyLimit {
      throw .dailyLimit
    } catch {
      throw .failed
    }
  }
}
