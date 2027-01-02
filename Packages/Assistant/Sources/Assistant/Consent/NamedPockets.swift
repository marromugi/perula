import Foundation
import ServerAPI

extension SharedReader {
  /// How many pockets the server takes at once.
  public static let mostPockets = 50

  /// An icon and a color for each pocket, by its name. Nothing else of it is sent, and nothing comes back for one that
  /// has no name or is too many.
  public func looks(for names: [String]) async throws(SharedRefusal) -> [(
    icon: String, color: String
  )?] {
    let sent = names.enumerated().compactMap { place, name in
      name.sent(toUTF16: 60).map { (place, $0) }
    }.prefix(Self.mostPockets)
    var looks: [(icon: String, color: String)?] = names.map { _ in nil }
    guard !sent.isEmpty else { return looks }
    do {
      let chosen = try await server.choosePocketLooks(
        .init(timeZone: TimeZone.current.identifier, names: sent.map(\.1)))
      for ((place, _), look) in zip(sent, chosen.looks) { looks[place] = (look.icon, look.color) }
      return looks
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
