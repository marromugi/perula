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
  /// What was said and answered before, as Claude is given it again.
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
}
