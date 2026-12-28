import Cards
import Foundation

/// What one question changed of what is remembered, so that the person is always shown it, whatever Claude says of it.
public struct Doings {
  /// What the scripts call those that are new, with the id each is kept by.
  private var names: [String: String] = [:]
  private var before: [Remembered.Memory] = []
  private var written: [String] = []
  private var shown: Set<String> = []

  public init() {}

  public mutating func take(_ changes: [Remembered.Change], into kept: inout Remembered) {
    before += kept.memories.filter { memory in !before.contains { $0.id == memory.id } }
    kept.take(changes, names: &names)
    for change in changes where change.does == .remember {
      let id = names[change.id] ?? change.id
      shown.remove(id)
      if !written.contains(id) { written.append(id) }
    }
  }

  /// The pieces as they are kept, with the memories in them by the ids that last.
  public mutating func show(_ blocks: [Block]) -> [Block] {
    blocks.map { block in
      guard case .memories(let memories) = block else { return block }
      return .memories(
        memories.map { memory in
          let id = names[memory.id] ?? memory.id
          shown.insert(id)
          return .init(id: id, text: memory.text, of: memory.of)
        })
    }
  }

  /// What was written down and has not been shown. From then on it has been.
  public mutating func untold(in kept: Remembered) -> [Remembered.Memory] {
    let left = written.compactMap { id in kept.memories.first { $0.id == id } }
      .filter { !shown.contains($0.id) }
    shown.formUnion(left.map(\.id))
    return left
  }
  /// What was there before the question and is not any more. Each is told of once.
  public mutating func forgotten(in kept: Remembered) -> [Remembered.Memory] {
    let gone = before.filter { memory in
      !written.contains(memory.id) && !kept.memories.contains { $0.id == memory.id }
    }
    before = []
    return gone
  }
}
