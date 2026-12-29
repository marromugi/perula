/// What the person has let go to Claude. Each kind is asked about once, the first time something of it would be sent.
public struct Permits {
  public enum Kind: String, CaseIterable, Identifiable, Sendable {
    case words, collected, records, todos, pictures, plans, receipts, days
    public var id: Self { self }
    /// Where the answer is kept. The builds before wrote under the same names.
    public var key: String {
      switch self {
      case .collected: "maySend-collected-looked-up"
      case .plans: "maySend-plans-in-talk"
      case .days: "maySend-days-with-pockets"
      default: "maySend-\(rawValue)"
      }
    }
  }
  private var said: [Kind: Bool] = [:]
  private let saidOfShared: Bool?

  /// `stored` gives the answer kept under a name, and nil where there was none.
  public init(_ stored: (String) -> Bool?) {
    // Before kinds were told apart, a yes for what is shared took in the words in its pictures.
    saidOfShared = stored("mayAskAboutShared")
    for kind in Kind.allCases { said[kind] = stored(kind.key) }
    if said[.words] == nil { said[.words] = saidOfShared }
    // A yes given when only the open place was sent, or only what the words matched, does not reach what is looked up
    // for the answer. A no still holds.
    let before = ["maySend-collected-everywhere", "maySend-collected"].lazy.compactMap(stored).first
    if said[.collected] == nil, before == false { said[.collected] = false }
    // Plans once went only from the conversation in the menu.
    if said[.plans] == nil, stored("maySend-plans") == false { said[.plans] = false }
    // A yes given before the names of the pockets were among it does not reach them.
    if said[.days] == nil, stored("maySend-days") == false { said[.days] = false }
  }

  public func may(_ kind: Kind) -> Bool? { said[kind] }
  public mutating func set(_ kind: Kind, _ may: Bool) { said[kind] = may }
  /// Whether the words in a picture that was shared may go. The picture itself never does.
  public var mayOfSharedPictures: Bool? { said[.pictures] ?? (saidOfShared == true ? true : nil) }

  /// The kinds still to be asked about.
  public func unasked(_ needed: [Kind]) -> [Kind] { needed.filter { said[$0] == nil } }
  /// Nothing goes unless the person has said yes to every kind in it.
  public func allows(_ needed: [Kind]) -> Bool { needed.allSatisfy { said[$0] == true } }

  /// What talking sends. A receipt being split goes alone, without what is collected.
  public static func ofTalk(isReceipt: Bool) -> [Kind] {
    [.words, isReceipt ? .receipts : .collected]
  }
  /// What the agent is told of as well where the person lets it. Without a yes it answers from the rest.
  public static let ofTalkIfAllowed: [Kind] = [.records, .todos, .plans]
  /// What the person is to be asked before a talk goes on. What it can do without is asked by itself, so that a no to
  /// that leaves the talk.
  public func unasked(ofTalk isReceipt: Bool) -> [Kind] {
    let needed = Self.ofTalk(isReceipt: isReceipt), first = unasked(needed)
    if !first.isEmpty || isReceipt || !allows(needed) { return first }
    return unasked(Self.ofTalkIfAllowed)
  }
  /// What handing something to a notebook sends.
  public static func ofHanded(hasWords: Bool, hasPicture: Bool) -> [Kind] {
    (hasWords ? [.words] : []) + (hasPicture ? [.pictures] : [])
  }
  /// What reading a picture that was handed over sends.
  public static func kinds(of picture: HandedPicture) -> [Kind] {
    ofHanded(hasWords: picture.request?.isEmpty == false, hasPicture: true)
  }
  /// Whether it may be read, and nil when the person was not asked about all of it. A no to any of it holds.
  public func mayRead(_ picture: HandedPicture) -> Bool? {
    let answers = Self.kinds(of: picture).map(may)
    return answers.contains(false) ? false : answers.contains(nil) ? nil : true
  }
  /// The kinds the person has to be asked about before every picture that waits may be read.
  public func unasked(for pictures: HandedPictures) -> [Kind] {
    let waiting = pictures.all.filter { $0.state == .waiting && mayRead($0) == nil }
    let kinds = waiting.flatMap { unasked(Self.kinds(of: $0)) }
    return Kind.allCases.filter(kinds.contains)
  }
  /// Whether a shared thing may be read now. A memo is the person's own words, and is never read.
  public func mayRead(_ item: KeptItem) -> Bool {
    item.state == .waiting && item.filed?.kind != Filed.memo
      && answers(for: item).values.allSatisfy { $0 == true }
  }
  /// What reading a shared thing sends, with the answer to each.
  public func answers(for item: KeptItem) -> [Kind: Bool?] {
    var kinds: [Kind: Bool?] = [:]
    if item.filed?.kind == Filed.memo { return kinds }
    if item.link != nil || !(item.text ?? "").isEmpty || !(item.note ?? "").isEmpty {
      kinds[.words] = .some(may(.words))
    }
    if item.hasOwnPicture { kinds[.pictures] = .some(mayOfSharedPictures) }
    return kinds
  }
}
