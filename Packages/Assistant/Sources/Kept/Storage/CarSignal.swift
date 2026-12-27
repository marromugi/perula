import Foundation

/// The last thing the automations of the car told, and when. `car.json`.
public struct CarSignal: Codable, Equatable {
  public enum Kind: String, Codable { case started, stopped }
  public let kind: Kind
  public let at: Date

  public init(kind: Kind, at: Date) { (self.kind, self.at) = (kind, at) }
}
