import Assistant
import Foundation

/// Something found by what was said, wherever on the iPhone it is.
public enum Found: Codable, Hashable {
  case kept(UUID), arrival(UUID), entry(UUID), event(String, Date)
}

/// The talk that belongs to one place. All of them are kept in `talks.json`, by the place.
public struct KeptTalk: Codable {
  /// What an answer is made of, in its order.
  public enum Bit: Codable {
    case words(String), drawing, piece(TalkPiece), tool(Tool), lost, block(Block)
  }
  /// A small screen to press, with the tables it is about and where it stands after the presses.
  public struct Tool: Codable, Equatable {
    public var made: String, data: String
    public var state: String?
    public var pressed: String?
    public init(made: String, data: String, state: String? = nil, pressed: String? = nil) {
      (self.made, self.data, self.state, self.pressed) = (made, data, state, pressed)
    }
  }
  public struct Message: Identifiable, Codable {
    public enum Kind: Codable {
      case said(String, about: String?), answer([Bit])
      /// From the iPhone itself: something was done, or why nothing came.
      case note(String, String?)
      case found([Found])
    }
    public let id: Int
    public var kind: Kind
    public init(id: Int, kind: Kind) { (self.id, self.kind) = (id, kind) }
  }
  /// What was said and answered before about a receipt being split, as Claude is given it again.
  public struct Before: Codable {
    public var said: String, answer: String
    public init(said: String, answer: String) { (self.said, self.answer) = (said, answer) }
  }
  public var messages: [Message] = []
  public var earlier: [Before] = []
  /// The number each thing was told to Claude by.
  public var numbers: [UUID: Int] = [:]
  public var at = Date.now
  public init() {}

  /// What was asked and answered so far, as the agent is told it. `fill` puts names where older answers only point.
  public func answered(_ fill: (String) -> String) -> [(said: String, answer: String)] {
    var all: [(said: String, answer: String)] = []
    var asked: String?
    for message in messages {
      switch message.kind {
      case .said(let words, let about): asked = Self.asked(words, about: about)
      case .answer(let bits):
        guard let said = asked else { continue }
        let told = bits.compactMap { bit -> String? in
          switch bit {
          case .words(let words): fill(words)
          case .block(let block): block.told
          case .drawing, .piece, .tool, .lost: nil
          }
        }.filter { !$0.isEmpty }.joined(separator: "\n")
        if !told.isEmpty { all.append((said, told)) }
        asked = nil
      case .note, .found: break
      }
    }
    return all
  }
  /// What was asked before the app was closed can't be answered any more, so it was not done.
  public mutating func dropAsked() {
    for index in messages.indices {
      guard case .answer(let bits) = messages[index].kind else { continue }
      messages[index].kind = .answer(
        bits.map { bit in
          guard case .block(.changes(var changes)) = bit, changes.state == .asked else {
            return bit
          }
          changes.state = .dropped
          return .block(.changes(changes))
        })
    }
  }
  /// The words with what they are about, which the person sees above them.
  public static func asked(_ words: String, about: String?) -> String {
    about.map { "「\($0)」について: \(words)" } ?? words
  }
}
