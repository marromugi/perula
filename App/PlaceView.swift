import Kept
import MapKit
import SwiftUI

private func around(_ center: CLLocationCoordinate2D) -> MapCameraPosition {
  .region(.init(center: center, latitudinalMeters: 900, longitudinalMeters: 900))
}

/// The place and how far around it counts.
struct PlaceArea: MapContent {
  let name: String
  let center: CLLocationCoordinate2D
  var body: some MapContent {
    MapCircle(center: center, radius: Watch.radius).foregroundStyle(.blue.opacity(0.14)).stroke(
      .blue, lineWidth: 2)
    Marker(name, systemImage: Place.isHome(name) ? "house.fill" : "mappin", coordinate: center)
      .tint(.blue)
  }
}

/// A look at one place, not to be moved.
struct PlaceGlance: View {
  let place: Place
  var body: some View {
    Map(initialPosition: around(place.center), interactionModes: []) {
      PlaceArea(name: place.name, center: place.center)
    }
    .frame(height: 160).clipShape(.rect(cornerRadius: 20)).id(
      "\(place.id) \(place.latitude) \(place.longitude)"
    )
    .accessibilityLabel(.placeMap(place.name))
  }
}

/// Every place perula knows, on one map.
struct PlacesView: View {
  private struct Editing: Identifiable { let id = UUID(); var place: Place? }
  let watch: Watch
  @State private var camera = MapCameraPosition.automatic
  @State private var editing: Editing?

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        Map(position: $camera) {
          UserAnnotation()
          ForEach(watch.places) { PlaceArea(name: $0.name, center: $0.center) }
          ForEach(Bag.shared.items.flatMap(\.shops).filter { $0.center != nil }) { shop in
            Marker(shop.name, systemImage: "bag.fill", coordinate: shop.center ?? .init()).tint(
              .orange)
          }
        }
        .frame(maxHeight: .infinity)
        List {
          PlaceWarning(watch: watch)
          ForEach(watch.places) { place in
            HStack {
              Button {
                withAnimation { camera = around(place.center) }
              } label: {
                Label(place.name, systemImage: place.id == "home" ? "house" : "mappin").frame(
                  maxWidth: .infinity, alignment: .leading
                ).contentShape(.rect)
              }
              Button(.actionEdit) { editing = Editing(place: place) }.font(
                .subheadline.weight(.semibold)
              )
              .accessibilityLabel(.placeEditNamed(place.name))
            }.buttonStyle(.borderless)
          }
          Button(.placeAdd, systemImage: "plus") { editing = Editing() }.disabled(
            watch.places.count >= Watch.most)
          Text(
            watch.places.count >= Watch.most
              ? String(localized: .placeMost(Watch.most)) : String(localized: .placePrivacy)
          ).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxHeight: .infinity)
      }
      .scrollContentBackground(.hidden).background(.ground).foregroundStyle(.ink)
      .navigationTitle(.factPlace).navigationBarTitleDisplayMode(.inline)
      // The button to go back stands where the title would be.
      .toolbar(removing: .title)
    }
    .sheet(item: $editing) {
      PlaceView(watch: watch, place: $0.place) { place in camera = around(place.center) }
    }
  }
}

struct PlaceWarning: View {
  let watch: Watch
  @Environment(\.openURL) private var openURL
  var body: some View {
    if !watch.places.isEmpty, watch.status != .authorizedAlways || !watch.precise {
      VStack(alignment: .leading, spacing: 8) {
        Label(
          .placePermission, systemImage: "exclamationmark.triangle.fill"
        ).font(.footnote.weight(.semibold)).foregroundStyle(.orange)
        Button(.actionOpenSettings) {
          if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }.font(.subheadline.weight(.semibold))
      }
    }
  }
}

/// Finds a place by words or by moving the map under the pin, and names it.
struct PlaceView: View {
  let watch: Watch
  var place: Place?
  let done: (Place) -> Void
  @State private var name: String
  @State private var words: String
  @State private var found: [MKMapItem] = []
  @State private var said: String?
  @State private var camera: MapCameraPosition
  @State private var region: MKCoordinateRegion?
  @State private var isWorking = false
  @State private var chosen = 0
  @State private var isDeleting = false
  @State private var isLooking = false
  @FocusState private var isSearching: Bool
  @Environment(\.dismiss) private var dismiss

  /// Where to begin, when that is known.
  private let start: CLLocationCoordinate2D?

  init(
    watch: Watch, place: Place? = nil, name: String = "", at start: CLLocationCoordinate2D? = nil,
    done: @escaping (Place) -> Void
  ) {
    (self.watch, self.place, self.done, self.start) = (watch, place, done, start)
    self.name = place?.name ?? name
    words = ""
    camera =
      (place?.center ?? start).map(around) ?? watch.home.map { around($0.center) } ?? .automatic
  }

  private var title: String { name.trimmingCharacters(in: .whitespaces) }
  /// From far away the pin could mean anywhere.
  private var center: CLLocationCoordinate2D? {
    region.flatMap { $0.span.latitudeDelta < 0.06 ? $0.center : nil }
  }
  private var problem: String? {
    if watch.places.contains(where: {
      $0.id != place?.id && ($0.name == title || $0.id == "home" && Place.isHome(title))
    }) || title != place?.name && Place.isCar(title) {
      return String(localized: .placeSameName)
    }
    if let place, (place.id == "home") != Place.isHome(title), !title.isEmpty {
      return place.id == "home"
        ? String(localized: .placeHomeName) : String(localized: .placeHomeAnew)
    }
    if isLooking, center == nil { return String(localized: .placeLocating) }
    return center == nil ? String(localized: .placeZoomIn) : nil
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(.placeSearch, text: $words).focused($isSearching).submitLabel(.search)
            .autocorrectionDisabled()
          if !words.isEmpty {
            Button(.placeSearchClear, systemImage: "xmark.circle.fill") {
              words = ""; found = []; said = nil
            }.labelStyle(.iconOnly).foregroundStyle(.secondary)
          }
        }
        .padding(12).background(.quaternary, in: .rect(cornerRadius: 14)).padding(.horizontal, 16)
        .padding(.bottom, 10)
        ZStack(alignment: .top) {
          Map(position: $camera) {
            UserAnnotation()
            if let center {
              PlaceArea(name: title.isEmpty ? String(localized: .placeHere) : title, center: center)
            }
          }
          .onMapCameraChange(frequency: .continuous) { region = $0.region }
          if isSearching || !found.isEmpty || said != nil { results }
        }
        VStack(alignment: .leading, spacing: 12) {
          TextField(.placeName, text: $name).font(.title3.weight(.semibold)).submitLabel(.done)
            .disabled(place?.id == "home")
          if place == nil, title.isEmpty {
            HStack {
              ForEach(
                [
                  String(localized: .placeHome), String(localized: .placeWork),
                  String(localized: .placeSchool), String(localized: .placeGym),
                ].filter { n in !watch.places.contains { $0.name == n } },
                id: \.self
              ) { n in Button(n) { name = n }.buttonStyle(.bordered) }
            }
          }
          Text(problem ?? String(localized: .placeRadius)).font(.footnote).foregroundStyle(
            .secondary)
          Button(
            isWorking
              ? String(localized: .placeSaving)
              : place == nil ? String(localized: .placeSave) : String(localized: .actionChange)
          ) { Task { await keep() } }
          .buttonStyle(Pill(isFilled: true)).disabled(!isReady).opacity(isReady ? 1 : 0.3)
        }
        .padding(16)
      }
      .background(.ground)
      .navigationTitle(place == nil ? String(localized: .placeAdd) : String(localized: .placeEdit))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionCancel) { dismiss() } }
        ToolbarItemGroup(placement: .primaryAction) {
          Button(.placeCurrent, systemImage: "location") {
            isSearching = false; Task { await goHere() }
          }.disabled(isLooking)
          if place != nil {
            Button(.actionDelete, systemImage: "trash", role: .destructive) { isDeleting = true }
          }
        }
      }
    }
    .foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
    .interactiveDismissDisabled(isWorking)
    .task { if place == nil, start == nil { await goHere() } }
    .task(id: words) { await search() }
    .confirmationDialog(
      .deleteAsk(place?.name ?? ""), isPresented: $isDeleting, titleVisibility: .visible
    ) {
      Button(.placeDelete, role: .destructive) {
        if let place {
          Task {
            await watch.forget(place); dismiss()
          }
        }
      }
    } message: {
      Text(.placeDeleteNote)
    }
  }

  private var isReady: Bool { !title.isEmpty && problem == nil && !isWorking }

  private var results: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(found, id: \.self) { item in
          Button {
            isSearching = false
            if title.isEmpty { name = item.name ?? "" }
            camera = around(item.location.coordinate)
            chosen += 1
            found = []; said = nil; words = ""
          } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(item.name ?? "").font(.headline)
              Text(item.address?.fullAddress.replacing("\n", with: " ") ?? "").font(.footnote)
                .foregroundStyle(.secondary).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10).contentShape(
              .rect)
          }.buttonStyle(.plain).accessibilityIdentifier("found")
          Divider()
        }
        Text(said ?? String(localized: .placeSearchNote)).font(.footnote).foregroundStyle(
          .secondary
        ).padding(.vertical, 10)
      }.padding(.horizontal, 16)
    }
    .frame(maxHeight: found.isEmpty ? 60 : .infinity).background(.ground)
  }

  /// Goes to where the phone is, unless a place was chosen meanwhile.
  private func goHere() async {
    isLooking = true
    defer { isLooking = false }
    let before = chosen
    guard let spot = await watch.spot(), chosen == before, !Task.isCancelled else { return }
    withAnimation { camera = around(spot.coordinate) }
  }

  private func search() async {
    let asked = words.trimmingCharacters(in: .whitespaces)
    guard !asked.isEmpty else { return }
    try? await Task.sleep(for: .milliseconds(450))
    guard !Task.isCancelled else { return }
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = asked
    if let region { request.region = region }
    do {
      let items = try await MKLocalSearch(request: request).start().mapItems
      guard !Task.isCancelled else { return }
      (found, said) = (items, items.isEmpty ? String(localized: .keptSearchNone) : nil)
    } catch {
      guard !Task.isCancelled else { return }
      (found, said) = (
        [],
        (error as? MKError)?.code == .placemarkNotFound
          ? String(localized: .keptSearchNone) : String(localized: .placeSearchFailed)
      )
    }
  }

  private func keep() async {
    guard let center else { return }
    isWorking = true
    defer { isWorking = false }
    done(await watch.keep(place, name: title, at: center))
    dismiss()
  }
}
