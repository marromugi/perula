import Together

/// What was said of one card, by people and by the agents that work for them. Where a person has said something, or
/// emptied it, that stands. An agent's word only fills what nobody spoke of.
struct Words {
  struct Word {
    var value: Value
    var stamp: Stamp
    /// The last thing a person had said of what the agent worked from.
    var basis: Stamp?
  }
  /// A person's word that there is to be nothing.
  static let empty = "empty|"
  private static let field = "agent"

  private var said: [Slot: Word] = [:]
  private var emptied: Set<Slot> = []
  private var guessed: [Slot: Word] = [:]

  init(_ words: [String: Replica.Word]) {
    for (written, word) in words {
      let slot = Slot(written: written)
      if slot.field == Self.field { continue }
      if let text = word.text, text != Self.empty {
        said[slot] = Word(value: Value(written: text), stamp: word.stamp)
      } else {
        emptied.insert(slot)
      }
    }
    guessed = Self.byAgents(in: words).filter { said[$0.key] == nil && !emptied.contains($0.key) }
  }

  subscript(slot: Slot) -> Word? { said[slot] ?? guessed[slot] }
  var values: [Slot: Value] {
    guessed.merging(said) { _, said in said }.mapValues(\.value)
  }
  /// Takes in what only another card that is the same knows.
  mutating func add(_ other: Words) {
    said.merge(other.said.filter { $0.key != .same }) { mine, _ in mine }
    guessed.merge(other.guessed) { mine, _ in mine }
  }

  /// Where two agents say different things, the one that knew the later word of a person is right.
  static func byAgents(in words: [String: Replica.Word]) -> [Slot: Word] {
    var best: [Slot: Word] = [:]
    for (written, word) in words {
      let slot = Slot(written: written)
      guard slot.field == field, let text = word.text else { continue }
      let of = slot.key.split(separator: "#", maxSplits: 1),
        parts = text.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
      guard of.count == 2, parts.count == 3, let count = Int(parts[0]) else { continue }
      let new = Word(
        value: Value(written: String(parts[2])), stamp: word.stamp,
        basis: Stamp(count: count, by: String(parts[1])))
      let about = Slot(written: String(of[1]))
      if let old = best[about], let (a, b) = both(old.basis, new.basis),
        (b, new.stamp) < (a, old.stamp)
      {
        continue
      }
      best[about] = new
    }
    return best
  }
  private static func both(_ a: Stamp?, _ b: Stamp?) -> (Stamp, Stamp)? {
    if let a, let b { (a, b) } else { nil }
  }
  static func byAgent(of me: String, _ slot: Slot, _ value: Value, basis: Stamp) -> (String, String)
  {
    (
      Slot(field, "\(me)#\(slot.written)").written,
      "\(basis.count)|\(basis.by)|\(value.written)"
    )
  }
  /// The slot a word is about, and its value, whoever said it.
  static func about(_ written: String, _ text: String?) -> (slot: Slot, value: Value?) {
    let slot = Slot(written: written)
    guard slot.field == field else { return (slot, text.map(Value.init(written:))) }
    let of = slot.key.split(separator: "#", maxSplits: 1).last.map(String.init) ?? ""
    let value = text?.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).last
    return (Slot(written: of), value.map { Value(written: String($0)) })
  }
  static func isByAgent(_ change: Change) -> Bool {
    change.fields.keys.allSatisfy { Slot(written: $0).field == field }
  }
  /// The last word of a person.
  static func last(in words: [String: Replica.Word]) -> Stamp? {
    words.filter { Slot(written: $0.key).field != field }.map(\.value.stamp).max()
  }
}
