import Cards
import Foundation

/// What the person had the agent remember. `remembered.json`.
public struct Remembered: Codable, Equatable {
  public static let me = "me"
  public struct Memory: Codable, Equatable, Identifiable {
    public var id: String
    /// `me`, or the card it is about.
    public var about: Card.ID
    public var text: String
    public var at: Date
    public init(id: String = UUID().uuidString, about: Card.ID, text: String, at: Date = .now) {
      (self.id, self.about, self.text, self.at) = (id, about, text, at)
    }
  }
  /// What a script did, as `cards.mjs` tells it.
  public nonisolated struct Change: Decodable, Equatable, Sendable {
    public enum Does: String, Decodable, Sendable { case remember, forget }
    public var does: Does
    public var id: String
    public var about: Card.ID?
    public var text: String?
    public init(does: Does, id: String, about: Card.ID? = nil, text: String? = nil) {
      (self.does, self.id, self.about, self.text) = (does, id, about, text)
    }
  }
  public var memories: [Memory]

  public init(memories: [Memory] = []) { self.memories = memories }

  /// Puts back what was forgotten, unless it is there.
  public mutating func restore(_ gone: [Memory]) {
    memories += gone.filter { old in !memories.contains { $0.id == old.id } }
  }

  public mutating func rewrite(_ id: String, _ text: String) {
    guard let index = memories.firstIndex(where: { $0.id == id }) else { return }
    memories[index].text = text
  }

  /// The script names what is new by itself, so `names` keeps which one each came to be for the rest of the question.
  public mutating func take(_ changes: [Change], names: inout [String: String], at: Date = .now) {
    for change in changes {
      let id = names[change.id] ?? change.id
      let old = memories.firstIndex { $0.id == id }
      switch change.does {
      case .forget: if let old { memories.remove(at: old) }
      case .remember:
        guard let about = change.about, let text = change.text else { continue }
        if let old {
          (memories[old].text, memories[old].at) = (text, at)
        } else {
          let memory = Memory(about: about, text: text, at: at)
          names[change.id] = memory.id
          memories.append(memory)
        }
      }
    }
  }
}
