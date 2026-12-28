import Foundation

/// Somewhere the person registered. `places.json` is a list of these.
public nonisolated struct Place: Codable, Identifiable, Equatable, Sendable {
  public static let home = "home"
  /// No place on the map and never in `places.json`: arriving is getting in, leaving is getting out.
  public static let car = "car"
  public let id: String
  public var name: String
  public var latitude: Double
  public var longitude: Double
  /// Whether the person was there last. Older ones are told by the record.
  public var inside: Bool?

  public init(
    id: String, name: String, latitude: Double, longitude: Double, inside: Bool? = nil
  ) {
    (self.id, self.name, self.latitude) = (id, name, latitude)
    (self.longitude, self.inside) = (longitude, inside)
  }

  /// Names that `Ask` takes for the car, so that no place can go by them.
  public static func isCar(_ name: String) -> Bool {
    name.lowercased() == car
      || name.range(of: "^\(Ask.ownCar)$", options: .regularExpression) != nil
  }
}
