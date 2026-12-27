import Foundation

/// One time iOS woke the app, and when it said so.
public struct LogEntry: Codable, Identifiable {
  public enum Kind: String, Codable {
    case left = "出た", entered = "着いた", stayed = "滞在の始まり", moved = "滞在の終わり", refreshed = "定期の起動",
      launched = "裏で起動", failed = "失敗"
  }
  /// What the person says about how late a notice was.
  public enum Answer: String, Codable, CaseIterable { case now, few, many, wrong }
  public var id = UUID()
  public let kind: Kind
  public let place: String
  /// When iOS says it happened, and when this app was told.
  public let at: Date, heard: Date
  public let battery: Int
  public var inBackground: Bool
  public var answer: Answer?
  public init(
    kind: Kind, place: String, at: Date, heard: Date, battery: Int, inBackground: Bool,
    answer: Answer? = nil
  ) {
    (self.kind, self.place, self.at, self.heard) = (kind, place, at, heard)
    (self.battery, self.inBackground, self.answer) = (battery, inBackground, answer)
  }
}
