import Foundation
import ServerAPI

extension SharedReader {
  /// Has a small screen put together for what the person has to settle. What comes back is JSON for the engine, as is what goes along: the tables, and where the last tool stands.
  public func makeTool(
    _ said: String, about: String, data: String, earlier: [(said: String, tool: String)],
    pressed: String?
  ) async throws(SharedRefusal) -> String {
    let input = Components.Schemas.ToolInput(
      timeZone: TimeZone.current.identifier,
      language: Locale.current.language.languageCode == .japanese ? .ja : .en,
      about: about.cut(toUTF16: 600), data: data,
      earlier: earlier.suffix(6).map { .init(said: $0.said.cut(toUTF16: 2000), tool: $0.tool) },
      pressed: pressed, said: said.cut(toUTF16: 2000))
    do { return try await server.makeTool(input).tool } catch Refusal.signedOut {
      onSignedOut()
      throw .signedOut
    } catch Refusal.dailyLimit {
      throw .dailyLimit
    } catch {
      throw .failed
    }
  }
}
