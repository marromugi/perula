import Foundation

/// What an agent hears of what it wrote.
public struct CardReport: Encodable, Equatable, Sendable {
  public enum Result: String, Encodable, Sendable {
    case saved
    /// All of it is kept, and some should be looked at.
    case check
    /// None of it is kept.
    case refused
    /// None of it is kept until the person says yes.
    case waits
  }
  public struct Problem: Encodable, Equatable, Sendable {
    /// The id, and what the card is called.
    public var card: String
    public var name: String?
    public var label: String?
    /// The id of the row, and which one it is from the top.
    public var row: String?
    public var number: Int?
    public var column: String?
    public var why: String
    /// What would do.
    public var kind: String?
    public var from: String?
    public var to: String?
    public var choices: [String]?
    public var most: Int?
    /// To be asked of the person. Otherwise the agent puts it right from what it has.
    public var ask: Bool
  }
  public var result: Result
  public var problems: [Problem]
  /// Whether the agent may write again to put it right.
  public var again: Bool
}

/// How often an agent may put right what it wrote for one question. After that it is for the person to say.
public struct CardTries: Equatable, Sendable {
  public static let most = 2
  private var left = Self.most
  /// Told of once that something is wrong, the next write is one to put it right.
  private var isMending = false

  public init() {}

  /// Whether another write may be done at all.
  public var mayWrite: Bool { !isMending || left > 0 }

  public mutating func report(
    _ result: Result<[CardProblem], Cabinet.Refusal>, in cabinet: Cabinet
  ) -> CardReport {
    if isMending { left -= 1 }
    let (outcome, problems): (CardReport.Result, [CardProblem]) =
      switch result {
      case .success(let marks): (marks.isEmpty ? .saved : .check, marks)
      case .failure(.refused(let problems)): (.refused, problems)
      case .failure(.asks(let plan)): (.waits, plan.marks)
      }
    isMending = !problems.isEmpty
    let (cards, listed) = (cabinet.book.reading(), cabinet.catalog.reading())
    let again = problems.contains { !$0.isForThePerson } && left > 0
    return CardReport(
      result: outcome,
      problems: problems.map { problem in
        var told = problem.told(cards, listed)
        if left <= 0 { told.ask = true }
        return told
      }, again: again)
  }
}

extension CardProblem {
  /// Nothing the agent has at hand says what is right. It must not make up a value that fits: what stands on a receipt
  /// stands there.
  var isForThePerson: Bool {
    switch reason {
    case .missing, .tooMany, .outOfRange, .notSetHere: true
    default: false
    }
  }

  func told(_ cards: Book.Reading, _ listed: Catalog.Reading) -> CardReport.Problem {
    let card = cards.card(self.card)
    let name = { (id: CardLabel.ID?) in id.map { listed.label($0)?.name ?? $0 } }
    let rows = label.flatMap { card?.table($0).rows } ?? []
    var told = CardReport.Problem(
      card: self.card, name: card?.name, label: name(label), row: row,
      number: rows.firstIndex { $0.id == row }.map { $0 + 1 }, column: name(column), why: "",
      ask: isForThePerson)
    switch reason {
    case .noSuchCard: told.why = "no-such-card"
    case .noSuchPerson: told.why = "no-such-person"
    case .noSuchLabel: told.why = "no-such-label"
    case .alreadyThere: told.why = "already-there"
    case .notAPocket: told.why = "not-a-pocket"
    case .insideItself: told.why = "inside-itself"
    case .notSetHere: told.why = "not-set-here"
    case .notAlike: told.why = "not-alike"
    case .otherKind(let kind): (told.why, told.kind) = ("other-kind", kind.rawValue)
    case .missing: told.why = "missing"
    case .tooMany(let most): (told.why, told.most) = ("too-many", most)
    case .outOfRange(let from, let to):
      (told.why, told.from, told.to) = ("out-of-range", from?.written, to?.written)
    case .notAChoice(let choices): (told.why, told.choices) = ("not-a-choice", choices)
    }
    return told
  }
}
