import Cards
import Foundation

/// What the person had the agent remember, and the looks it keeps. `remembered.json`.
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
  /// The look of a screen, to be filled with something else another time.
  public struct Form: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// What it is good for, in the agent's words.
    public var when: String
    /// As `cards.mjs` wrote it. It holds nothing of what the screen was filled with.
    public var design: String
    public init(id: String = UUID().uuidString, name: String, when: String, design: String) {
      (self.id, self.name, self.when, self.design) = (id, name, when, design)
    }
  }
  /// What a script or an answer did, as `cards.mjs` tells it.
  public nonisolated struct Change: Decodable, Equatable, Sendable {
    public enum Does: String, Decodable, Sendable { case remember, forget, keepForm, dropForm }
    public var does: Does
    public var id: String
    public var about: Card.ID?
    public var text: String?
    /// Of the look of a screen.
    public var name: String?, when: String?, design: String?
    public init(
      does: Does, id: String, about: Card.ID? = nil, text: String? = nil, name: String? = nil,
      when: String? = nil, design: String? = nil
    ) {
      (self.does, self.id, self.about, self.text) = (does, id, about, text)
      (self.name, self.when, self.design) = (name, when, design)
    }
  }
  public var memories: [Memory]
  /// In the order they were kept, which is what the scripts number them by.
  public var forms: [Form]

  public init(memories: [Memory] = [], forms: [Form] = []) {
    (self.memories, self.forms) = (memories, forms)
  }
  /// There were no forms at first.
  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: CodingKeys.self)
    memories = try box.decode([Memory].self, forKey: .memories)
    forms = try box.decodeIfPresent([Form].self, forKey: .forms) ?? []
  }

  /// Puts back what was forgotten, unless it is there.
  public mutating func restore(_ gone: [Memory]) {
    memories += gone.filter { old in !memories.contains { $0.id == old.id } }
  }

  /// Puts back what was dropped, unless it is there.
  public mutating func restore(_ gone: [Form]) {
    forms += gone.filter { old in !forms.contains { $0.id == old.id } }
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
      case .dropForm: forms.removeAll { $0.id == id }
      case .keepForm:
        guard let name = change.name, let when = change.when, let design = change.design else {
          continue
        }
        if let old = forms.firstIndex(where: { $0.id == id }) {
          forms[old] = Form(id: id, name: name, when: when, design: design)
        } else {
          let form = Form(name: name, when: when, design: design)
          names[change.id] = form.id
          forms.append(form)
        }
      }
    }
  }
}
