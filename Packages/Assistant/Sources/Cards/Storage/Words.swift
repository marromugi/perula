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
  /// No field a person names is written like this, since `Slot` writes a `%` in another way.
  private static let agents = "%agent#"

  private var said: [Slot: Word] = [:]
  private var emptied: Set<Slot> = []
  private var guessed: [Slot: Word] = [:]

  init(_ words: [String: Replica.Word]) {
    for (written, word) in Self.inOrder(words) where Self.ofAgent(written) == nil {
      let slot = Slot(written: written)
      if let text = word.text, text != Self.empty {
        said[slot] = Word(value: Value(written: text), stamp: word.stamp)
        emptied.remove(slot)
      } else {
        said[slot] = nil
        emptied.insert(slot)
      }
    }
    guessed = Self.byAgents(in: words)
    leaveGuessesWhereNobodySpoke()
  }
  /// Whether a person said something there, or emptied it.
  func isSpokenOf(_ slot: Slot) -> Bool { said[slot] != nil || emptied.contains(slot) }
  private mutating func leaveGuessesWhereNobodySpoke() {
    guessed = guessed.filter { !isSpokenOf($0.key) }
  }
  /// One slot can be written in two ways by another's iPhone, and the later word counts on every iPhone.
  private static func inOrder(
    _ words: [String: Replica.Word]
  ) -> [(key: String, value: Replica.Word)] {
    words.sorted { ($0.value.stamp, $0.key) < ($1.value.stamp, $1.key) }
  }

  subscript(slot: Slot) -> Word? { said[slot] ?? guessed[slot] }
  var values: [Slot: Value] {
    guessed.merging(said) { _, said in said }.mapValues(\.value)
  }
  /// Takes in what only another card that is the same knows.
  mutating func add(_ other: Words) {
    said.merge(other.said.filter { $0.key != .same }) { mine, _ in mine }
    emptied.formUnion(other.emptied)
    guessed.merge(other.guessed.filter { $0.key != .same }) { mine, _ in mine }
    leaveGuessesWhereNobodySpoke()
  }

  /// Where two agents say different things, the one that knew the later word of a person is right.
  static func byAgents(in words: [String: Replica.Word]) -> [Slot: Word] {
    var best: [Slot: Word] = [:]
    for (written, word) in inOrder(words) {
      guard let about = ofAgent(written), let text = word.text, let (basis, value) = guess(text)
      else { continue }
      let new = Word(value: value, stamp: word.stamp, basis: basis)
      if let old = best[about], let (a, b) = both(old.basis, new.basis),
        (b, new.stamp) < (a, old.stamp)
      {
        continue
      }
      best[about] = new
    }
    return best
  }
  /// The slot an agent's word is about. Nothing when it is a person's.
  private static func ofAgent(_ written: String) -> Slot? {
    guard written.unicodeScalars.starts(with: agents.unicodeScalars) else { return nil }
    let who = written.cut(at: "#").1
    return Slot(written: who?.cut(at: "#").1 ?? "")
  }
  private static func guess(_ text: String) -> (basis: Stamp, value: Value)? {
    let (count, rest) = text.cut(at: "|")
    let (by, value) = (rest ?? "").cut(at: "|")
    guard let count = Int(count), let value else { return nil }
    return (Stamp(count: count, by: by), Value(written: value))
  }
  private static func both(_ a: Stamp?, _ b: Stamp?) -> (Stamp, Stamp)? {
    if let a, let b { (a, b) } else { nil }
  }
  static func byAgent(of me: String, _ slot: Slot, _ value: Value, basis: Stamp) -> (String, String)
  {
    (
      "\(agents)\(me)#\(slot.written)",
      "\(basis.count)|\(basis.by)|\(value.written)"
    )
  }
  /// The slot a word is about, and its value, whoever said it.
  static func about(_ written: String, _ text: String?) -> (slot: Slot, value: Value?) {
    guard let slot = ofAgent(written) else {
      return (Slot(written: written), text == empty ? nil : text.map(Value.init(written:)))
    }
    return (slot, text.flatMap(guess)?.value)
  }
  static func isByAgent(_ change: Change) -> Bool {
    change.fields.keys.allSatisfy { ofAgent($0) != nil }
  }
  /// The last word of a person.
  static func last(in words: [String: Replica.Word]) -> Stamp? {
    words.filter { ofAgent($0.key) == nil }.map(\.value.stamp).max()
  }
}
