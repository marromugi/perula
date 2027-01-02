import Cards
import Foundation

/// What one question changes of what is remembered. Nothing of it is kept until the person is shown it, so that nothing
/// changes unseen, whatever Claude says of it and however the answer ends.
public struct Doings {
  private let before: Remembered
  /// As it is once the changes are kept.
  public private(set) var after: Remembered
  /// What the scripts call those that are new, with the id each is kept by.
  private var names: [String: String] = [:]
  private var written: [String] = []
  private var shown: Set<String> = []

  public init(_ before: Remembered) { (self.before, after) = (before, before) }

  public var isEmpty: Bool { after == before }

  public mutating func take(_ changes: [Remembered.Change], at: Date = .now) {
    after.take(changes, names: &names, at: at)
    for change in changes where change.does == .remember {
      let id = names[change.id] ?? change.id
      shown.remove(id)
      if !written.contains(id) { written.append(id) }
    }
  }

  /// The pieces as they are kept, with the memories in them by the ids that last.
  public mutating func show(_ blocks: [Block]) -> [Block] {
    blocks.map { block in
      if case .forms(let forms) = block {
        return .forms(
          forms.map { .init(id: names[$0.id] ?? $0.id, name: $0.name, when: $0.when) })
      }
      guard case .memories(let memories) = block else { return block }
      return .memories(
        memories.map { memory in
          let id = names[memory.id] ?? memory.id
          shown.insert(id)
          return .init(id: id, text: memory.text, of: memory.of, was: old(id, memory.text))
        })
    }
  }

  /// What was written down and not shown. `nameOf` tells what a card is called.
  public func untold(_ nameOf: (Card.ID) -> String?) -> [Block.Memory] {
    written.compactMap { id in after.memories.first { $0.id == id } }
      .filter { !shown.contains($0.id) }
      .map { .init(id: $0.id, text: $0.text, of: nameOf($0.about), was: old($0.id, $0.text)) }
  }
  /// What was there before the question and is not any more, as it was then.
  public var forgotten: [Remembered.Memory] {
    before.memories.filter { old in !after.memories.contains { $0.id == old.id } }
  }
  public var dropped: [Remembered.Form] {
    before.forms.filter { old in !after.forms.contains { $0.id == old.id } }
  }

  private func old(_ id: String, _ text: String) -> String? {
    before.memories.first { $0.id == id && $0.text != text }?.text
  }
}
