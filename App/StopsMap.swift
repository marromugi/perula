import Kept
import MapKit
import SwiftUI

/// Where some cards are and, with a way to go, the road through them in that order.
struct StopsMap: View {
  let stops: [Block.Stop]
  let way: Block.Way?
  @State private var road = Road()
  @Environment(\.openURL) private var openURL

  private struct Road {
    var lines: [MKPolyline] = []
    var time: TimeInterval = 0, metres: CLLocationDistance = 0
  }
  private struct Spot { var name: String, at: CLLocationCoordinate2D }

  /// One that was removed since is left out.
  private var spots: [Spot] {
    let items = Bag.shared.items
    return stops.compactMap { stop in
      let placed = { (shops: [KeptItem.Shop]) in shops.count == 1 ? shops[0].center : nil }
      let at =
        items.first { $0.id.uuidString == stop.id }.flatMap { placed($0.shops) }
        ?? items.flatMap(\.shops).first { $0.id.uuidString == stop.id }?.center
      return at.map { Spot(name: stop.name, at: $0) }
    }
  }

  var body: some View {
    let spots = spots
    VStack(alignment: .leading, spacing: 10) {
      if spots.isEmpty {
        Text(.mapGone).font(.footnote).foregroundStyle(.primary.opacity(0.6))
      } else {
        map(spots)
        if let way, road.time > 0 { told(way) }
        Button(
          way == nil ? .keptOpenMaps : .mapNavigate,
          systemImage: way == nil ? "map" : "arrow.triangle.turn.up.right.diamond"
        ) { go(spots) }.buttonStyle(Small()).accessibilityIdentifier("maps")
      }
    }.task(id: stops.map(\.id)) { await look(spots) }
  }

  private func map(_ spots: [Spot]) -> some View {
    Map(
      initialPosition: spots.count == 1
        ? .region(.init(center: spots[0].at, latitudinalMeters: 700, longitudinalMeters: 700))
        : .automatic,
      interactionModes: []
    ) {
      ForEach(road.lines.indices, id: \.self) {
        MapPolyline(road.lines[$0]).stroke(.blue, lineWidth: 5)
      }
      ForEach(spots.indices, id: \.self) { index in
        if way != nil, spots.count > 1 {
          Marker(
            spots[index].name, monogram: Text(index + 1, format: .number),
            coordinate: spots[index].at
          )
        } else {
          Marker(spots[index].name, coordinate: spots[index].at)
        }
      }
    }.frame(height: 220).clipShape(.rect(cornerRadius: 26, style: .continuous))
      .accessibilityIdentifier("map")
  }

  private func told(_ way: Block.Way) -> some View {
    HStack(spacing: 10) {
      switch way {
      case .walk: Label(.mapWalk, systemImage: "figure.walk")
      case .car: Label(.mapCar, systemImage: "car")
      case .transit: Label(.mapTransit, systemImage: "tram")
      }
      Text(
        Duration.seconds(max(road.time, 60)).formatted(
          .units(allowed: [.hours, .minutes], width: .abbreviated)))
      Text(
        Measurement(value: road.metres, unit: UnitLength.meters).formatted(
          .measurement(width: .abbreviated, usage: .road))
      ).foregroundStyle(.primary.opacity(0.66))
    }.font(.subheadline.weight(.medium)).accessibilityElement(children: .combine)
  }

  /// Without all of the road there is no telling how long it takes, so then only the places are shown.
  private func look(_ spots: [Spot]) async {
    guard let way else { return }
    var found = Road()
    for (from, to) in zip(spots, spots.dropFirst()) {
      let request = MKDirections.Request()
      (request.source, request.destination) = (item(from), item(to))
      request.transportType = way.type
      if way == .transit {
        // Its road is not given to apps.
        guard let answer = try? await MKDirections(request: request).calculateETA() else { return }
        found.time += answer.expectedTravelTime
        found.metres += answer.distance
      } else {
        guard let leg = try? await MKDirections(request: request).calculate().routes.first else {
          return
        }
        found.lines.append(leg.polyline)
        found.time += leg.expectedTravelTime
        found.metres += leg.distance
      }
    }
    road = found
  }

  private func item(_ spot: Spot) -> MKMapItem {
    let item = MKMapItem(
      location: CLLocation(latitude: spot.at.latitude, longitude: spot.at.longitude), address: nil)
    item.name = spot.name
    return item
  }
  /// From where the person is when there is only one.
  private func go(_ spots: [Spot]) {
    if let way, spots.count > 2,
      let page = way.page(
        through: spots.map { Position(latitude: $0.at.latitude, longitude: $0.at.longitude) })
    {
      return openURL(page)
    }
    MKMapItem.openMaps(
      with: spots.map(item),
      launchOptions: way.map { [MKLaunchOptionsDirectionsModeKey: $0.mode] })
  }
}

private extension Block.Way {
  var type: MKDirectionsTransportType {
    switch self {
    case .walk: .walking
    case .car: .automobile
    case .transit: .transit
    }
  }
  var mode: String {
    switch self {
    case .walk: MKLaunchOptionsDirectionsModeWalking
    case .car: MKLaunchOptionsDirectionsModeDriving
    case .transit: MKLaunchOptionsDirectionsModeTransit
    }
  }
}
