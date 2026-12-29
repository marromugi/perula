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
    /// How long each way from one to the next takes.
    var times: [TimeInterval] = []
  }
  private struct Spot {
    var name: String, time: String?, picture: UIImage?, at: CLLocationCoordinate2D
  }

  /// Apple's maps go through more than two only by car. Else each way from one to the next is opened by itself.
  private func isByParts(_ spots: [Spot]) -> Bool { spots.count > 2 && way != nil && way != .car }

  /// One that was removed since is left out.
  private var spots: [Spot] {
    let bag = Bag.shared
    return stops.compactMap { stop in
      guard case .kept(let item)? = Behind(stop.id) else { return nil }
      let shop =
        item.shops.first { $0.id.uuidString == stop.id }
        ?? (item.shops.count == 1 ? item.shops[0] : nil)
      return shop?.center.map {
        Spot(name: stop.name, time: stop.at, picture: bag.picture(item), at: $0)
      }
    }
  }

  var body: some View {
    let spots = spots
    VStack(alignment: .leading, spacing: 12) {
      if spots.isEmpty {
        Text(.mapGone).font(.footnote).foregroundStyle(.primary.opacity(0.6))
      } else {
        map(spots)
        if spots.count > 1 { rows(spots) }
        Button {
          go(spots)
        } label: {
          HStack(spacing: 8) {
            Text(way == nil || isByParts(spots) ? .mapOpen : .mapNavigate)
            Image(systemName: "arrow.up.right").font(.footnote.weight(.bold))
              .accessibilityHidden(true)
          }.font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            .background(.primary.opacity(0.07), in: .capsule).contentShape(.capsule)
        }.buttonStyle(Sinking()).accessibilityIdentifier("maps")
      }
    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
      .glassEffect(.regular, in: .rect(cornerRadius: 30, style: .continuous))
      .task(id: stops.map(\.id)) { await look(spots) }
  }

  private func map(_ spots: [Spot]) -> some View {
    Map(
      initialPosition: spots.count == 1
        ? .region(.init(center: spots[0].at, latitudinalMeters: 700, longitudinalMeters: 700))
        : .automatic,
      interactionModes: []
    ) {
      ForEach(road.lines.indices, id: \.self) {
        MapPolyline(road.lines[$0]).stroke(
          .deepOrange, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
      }
      ForEach(spots.indices, id: \.self) { index in
        let spot = spots[index]
        if let picture = spot.picture {
          Annotation(spot.name, coordinate: spot.at, anchor: .bottom) {
            Image(uiImage: picture).resizable().scaledToFill().frame(width: 44, height: 52)
              .clipShape(.rect(cornerRadius: 13, style: .continuous)).padding(3)
              .background(.white, in: .rect(cornerRadius: 16, style: .continuous))
              .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
              .overlay(alignment: .topLeading) {
                if way != nil, spots.count > 1 {
                  Text(index + 1, format: .number).font(.caption.weight(.bold))
                    .foregroundStyle(.white).frame(minWidth: 22, minHeight: 22)
                    .background(.red, in: .circle).padding(6)
                }
              }
          }
        } else if way != nil, spots.count > 1 {
          Marker(spot.name, monogram: Text(index + 1, format: .number), coordinate: spot.at)
        } else {
          Marker(spot.name, coordinate: spot.at)
        }
      }
    }.mapStyle(.standard(emphasis: .muted))
      // A picture stands above its place, which the map does not leave room for by itself.
      .safeAreaPadding(.top, spots.count > 1 && spots.contains { $0.picture != nil } ? 20 : 0)
      .frame(height: spots.count == 1 ? 150 : 240)
      .clipShape(.rect(cornerRadius: 20, style: .continuous)).accessibilityIdentifier("map")
  }

  /// Where to be when, and how long it takes from one to the next.
  private func rows(_ spots: [Spot]) -> some View {
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
      ForEach(spots.indices, id: \.self) { index in
        GridRow {
          if spots.contains(where: { $0.time != nil }) {
            Text(spots[index].time?.clock ?? "").fontWeight(.bold).monospacedDigit()
          }
          Text(spots[index].name)
        }.accessibilityElement(children: .combine)
        if let way, road.times.indices.contains(index) {
          GridRow {
            if spots.contains(where: { $0.time != nil }) { Text(verbatim: "") }
            if isByParts(spots) {
              Button {
                open([spots[index], spots[index + 1]])
              } label: {
                HStack(spacing: 6) {
                  Text(way.said(road.times[index]))
                  Image(systemName: "arrow.up.right").font(.caption.weight(.bold))
                    .accessibilityHidden(true)
                }.padding(.horizontal, 14).frame(minHeight: 44)
                  .background(.primary.opacity(0.07), in: .capsule).contentShape(.capsule)
              }.buttonStyle(Sinking()).accessibilityHint(Text(.mapNavigate))
                .accessibilityIdentifier("leg")
            } else {
              Text(way.said(road.times[index])).foregroundStyle(.primary.opacity(0.66))
            }
          }.accessibilityElement(children: isByParts(spots) ? .contain : .combine)
        }
      }
    }.font(.subheadline).padding(.horizontal, 4)
  }

  /// Without all of the road only the places are shown, and not a part of it as if it were all.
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
        found.times.append(answer.expectedTravelTime)
      } else {
        guard let leg = try? await MKDirections(request: request).calculate().routes.first else {
          return
        }
        found.lines.append(leg.polyline)
        found.times.append(leg.expectedTravelTime)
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
    if isByParts(spots) {
      MKMapItem.openMaps(with: spots.map(item))
      return
    }
    if let way, spots.count > 2,
      let page = way.page(
        through: spots.map { Position(latitude: $0.at.latitude, longitude: $0.at.longitude) })
    {
      return openURL(page)
    }
    open(spots)
  }
  private func open(_ spots: [Spot]) {
    MKMapItem.openMaps(
      with: spots.map(item),
      launchOptions: way.map { [MKLaunchOptionsDirectionsModeKey: $0.mode] })
  }
}

private extension Block.Way {
  func said(_ time: TimeInterval) -> LocalizedStringResource {
    let long = Duration.seconds(max(time, 60)).formatted(
      .units(allowed: [.hours, .minutes], width: .abbreviated))
    return switch self {
    case .walk: .mapWalk(long)
    case .car: .mapCar(long)
    case .transit: .mapTransit(long)
    }
  }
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
