import Kept
import MapKit
import PhotosUI
import Posters
import SwiftUI

/// Pictures side by side in two columns, each as tall as it is.
struct KeptGrid: View {
  let kept: Bag
  let items: [KeptItem]
  let open: (KeptItem) -> Void

  var body: some View {
    let sides = split()
    HStack(alignment: .top, spacing: 14) {
      ForEach(0..<2, id: \.self) { side in
        LazyVStack(alignment: .leading, spacing: 20) {
          ForEach(sides[side]) { item in
            Button {
              open(item)
            } label: {
              card(item)
            }.buttonStyle(.plain)
          }
        }.frame(maxWidth: .infinity, alignment: .top)
      }
    }
  }

  private func height(_ item: KeptItem) -> Double {
    min(max(item.pictures.isEmpty ? 0.8 : item.shape ?? 1, 0.65), 1.35)
  }
  private func split() -> [[KeptItem]] {
    var sides: [[KeptItem]] = [[], []], tall = [0.0, 0.0]
    for item in items {
      let side = tall[0] <= tall[1] ? 0 : 1; sides[side].append(item);
      tall[side] += height(item) + 0.35
    }
    return sides
  }
  private func mark(_ item: KeptItem) -> String? {
    StayLog.shared.been(item).map {
      $0.isSure ? String(localized: .keptBeen) : String(localized: .keptMaybeBeen)
    }
  }
  private func card(_ item: KeptItem) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      KeptPicture(kept: kept, item: item).aspectRatio(1 / height(item), contentMode: .fit)
        .clipShape(.rect(cornerRadius: 20)).padding(.bottom, 4)
      Text(item.title).font(.subheadline.weight(.bold)).lineLimit(2)
      Text(
        kept.looking == item.id
          ? String(localized: .keptLookingUp)
          : [mark(item), item.line].dotted
      ).font(.caption).foregroundStyle(.secondary).lineLimit(2)
    }
    .contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
  }
}

/// Stands where a picture will be once it comes from the other.
struct Coming: View {
  var body: some View {
    HStack(spacing: 6) {
      ProgressView().controlSize(.small)
      Text(.pictureLoading)
    }.font(.footnote).foregroundStyle(.secondary)
  }
}

struct KeptPicture: View {
  let kept: Bag, item: KeptItem
  var wide = false
  var body: some View {
    Color.ink.opacity(0.07).overlay {
      if let picture = kept.picture(item, wide: wide) {
        Image(uiImage: picture).resizable().scaledToFill()
      } else if Sharing.shared.isComing(item.id, in: item.filed?.project) {
        Coming()
      } else {
        Image(systemName: item.symbol).font(.largeTitle).foregroundStyle(.secondary)
      }
    }.clipped().accessibilityHidden(true)
  }
}

/// One of them: its picture, what it is, and only what is known.
struct KeptView: View {
  private struct Replacing: Identifiable { let id = UUID(); var shop: KeptItem.Shop? }
  let kept: Bag, now: Now
  let id: KeptItem.ID
  /// The plan it was opened from, when only its words tie the two.
  var plan: String?
  /// Puts it into a project. Without this there is no way to.
  var put: ((Project) -> Void)?
  @State private var replacing: Replacing?
  @State private var draft: Arrival?
  @State private var note = ""
  @State private var isNoting = false
  @State private var isDeleting = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  var body: some View {
    if let item = kept.items.first(where: { $0.id == id }) {
      page(item)
    } else {
      Color.ground.onAppear { dismiss() }
    }
  }

  private func isComing(_ item: KeptItem) -> Bool {
    Sharing.shared.isComing(item.id, in: item.filed?.project)
  }
  private func poster(_ item: KeptItem) -> Poster {
    .calm((Pockets.holding(item.id.uuidString) ?? .shelf(item.group)).id)
  }
  private func page(_ item: KeptItem) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        head(item)
        if !item.pictures.isEmpty || isComing(item) {
          KeptPicture(kept: kept, item: item, wide: true).frame(height: 320)
            .clipShape(.rect(cornerRadius: 28))
        }
        if let shop = item.doubtful {
          VStack(alignment: .leading, spacing: 12) {
            Text(.keptIsRight).font(.headline)
            Text([shop.shownArea, shop.address].compactMap(\.self).joined(separator: "\n"))
              .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 9) {
              Button(.keptNo) { replacing = Replacing(shop: shop) }.buttonStyle(
                Choice(isWide: true))
              Button(.keptYes) { kept.confirm(item) }
                .buttonStyle(Choice(isFilled: true, isWide: true))
            }
          }.padding(.vertical, 8).modifier(Sheeted())
        }
        if let plan {
          HStack {
            Label(plan, systemImage: "calendar").font(.subheadline.weight(.semibold)).lineLimit(2)
            Spacer()
            Button(.keptNotThisPlan) {
              now.untie(plan, item.id); dismiss()
            }.font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(minHeight: 44)
          }.modifier(Sheeted())
        }
        if item.state == .unread { UnreadButtons(kept: kept, item: item) }
        if let link = item.link, let source = item.origin {
          Button(.tileOrigin, systemImage: "arrow.up.right") { openURL(link) }
            .buttonStyle(Choice(isWide: true)).accessibilityValue(source)
        }
        KnownTiles(
          known: known(item), opened: nil, draft: .constant(nil), open: { _ in }, done: {})
        if let been = StayLog.shared.been(item) { mark(item, been) }
        ForEach(item.shops) { shop in
          if let center = shop.center {
            place(shop, center, of: item).padding(.vertical, 8).modifier(Sheeted())
          }
        }
        if item.state == .settled || item.state == .found, item.finding?.kind != .article,
          item.finding?.kind != .product, item.shops.isEmpty
        {
          Button(.keptAddShop) { replacing = Replacing() }.buttonStyle(Choice(isSmall: true))
        }
        if let put, item.filed == nil, !Projects.shared.all.isEmpty {
          Menu(.keptToProject, systemImage: "folder.badge.plus") {
            ForEach(Projects.shared.all) { project in
              Button(
                Sharing.shared.partner(of: project.id).map {
                  String(localized: .chatSeenToo(project.name, $0))
                } ?? project.name
              ) {
                put(project); dismiss()
              }
            }
          }.buttonStyle(Choice(isSmall: true))
        }
        ArticleView(item: item).frame(maxWidth: .infinity, alignment: .leading)
          .modifier(Sheeted())
      }.padding(.horizontal, 14).padding(.vertical, 16)
    }
    .safeAreaInset(edge: .bottom) {
      if item.finding?.kind == .place || item.finding?.kind == .event || !item.shops.isEmpty {
        HStack(spacing: 9) {
          if item.shops.count == 1, item.doubtful == nil {
            Button(.keptWrongShop) { replacing = Replacing(shop: item.shops[0]) }
              .buttonStyle(Choice(isWide: true))
          }
          Button(.keptChooseDay) { draft = going(item) }
            .buttonStyle(Choice(isFilled: true, isWide: true))
        }.padding(.horizontal, 14).padding(.top, 28).padding(.bottom, 10).background {
          // What lies under the buttons melts into the sky.
          let sky = Color(poster(item).sky(isDark: scheme == .dark))
          LinearGradient(
            stops: [.init(color: sky.opacity(0), location: 0), .init(color: sky, location: 0.4)],
            startPoint: .top, endPoint: .bottom
          ).ignoresSafeArea().allowsHitTesting(false)
        }
      }
    }
    .foregroundStyle(.ink).tint(.ink)
    .background { PosterGround(poster: poster(item)) }
    .presentationBackground(.ground)
    .onAppear { note = item.note ?? "" }
    .sheet(item: $replacing) { ShopSearch(kept: kept, item: item, shop: $0.shop) }
    .sheet(item: $draft) { AskView(now: now, draft: $0) }
    .sheet(isPresented: $isNoting) {
      AskView(now: now, draft: Arrival(), picture: kept.whole(item))
    }
    .modifier(DeleteAsk(item: item, title: item.title, isAsking: $isDeleting) { dismiss() })
  }

  private func head(_ item: KeptItem) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Button(.actionBack, systemImage: "chevron.left") { dismiss() }
          .frame(width: 44, height: 44).contentShape(.circle)
          .glassEffect(.regular.interactive(), in: .circle)
        Spacer()
        Menu {
          if StayLog.shared.been(item) == nil, !item.shops.isEmpty {
            Button(.keptMarkBeen, systemImage: "checkmark") { kept.say(true, of: item) }
          }
          if item.hasOwnPicture {
            Button(.keptToNotebook, systemImage: "book.closed") { isNoting = true }
          }
          Button(.actionDelete, systemImage: "trash", role: .destructive) { isDeleting = true }
        } label: {
          Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.circle)
        }.accessibilityLabel(.actionMore).glassEffect(.regular, in: .circle)
      }
      .labelStyle(.iconOnly).font(.body.weight(.medium)).buttonStyle(.plain)
      .padding(.bottom, 12)
      Text(item.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
      if let words = item.finding?.summary, words != item.title {
        Text(words).font(.subheadline).lineSpacing(3)
      }
      TextField(
        .keptNote, text: $note, prompt: Text(.keptNote).foregroundStyle(ink(item).opacity(0.6)),
        axis: .vertical
      ).font(.subheadline).frame(minHeight: 44).onChange(of: note) { kept.note($1, on: item) }
    }
    .padding(.horizontal, 10).foregroundStyle(ink(item))
  }
  private func ink(_ item: KeptItem) -> Color {
    Color(poster(item).ink(isDark: scheme == .dark))
  }

  private func known(_ item: KeptItem) -> [Known] {
    var all: [Known] = []
    if let days = item.days {
      all.append(Known(id: "when", name: String(localized: .keptWhen), text: days, sign: .when))
    }
    if item.shops.count == 1 {
      let shop = item.shops[0]
      if let station = shop.station {
        all.append(
          Known(id: "station", name: String(localized: .cardStation), text: station, sign: .train))
      }
      all.append(
        Known(
          id: "place", name: String(localized: .factPlace),
          text: shop.address ?? (shop.center == nil ? shop.area : nil)
            ?? String(localized: .keptUnknown),
          sign: .place))
    }
    if item.finding?.kind == .place || item.finding?.kind == .event, item.shops.count < 2 {
      all.append(
        Known(
          id: "hours", name: String(localized: .keptHours),
          text: item.finding?.hours.map { String(localized: .keptHoursShared($0)) }
            ?? String(localized: .keptUnknown), sign: .hours))
    }
    all.append(
      Known(
        id: "day", name: String(localized: .keptDay), text: KeptItem.say(item.at, false),
        sign: .when))
    return all
  }
  private func mark(_ item: KeptItem, _ been: (day: Date?, isSure: Bool)) -> some View {
    Menu {
      if !been.isSure {
        Button(.keptBeen, systemImage: "checkmark") { kept.say(true, of: item) }
      }
      Button(.keptNotBeen, systemImage: "xmark") { kept.say(false, of: item) }
    } label: {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 3) {
          Text(.keptMark).font(.footnote).foregroundStyle(.secondary)
          Text(
            [
              String(localized: been.isSure ? .keptBeen : .keptMaybeBeen),
              been.day.map { KeptItem.say($0, false) } ?? "",
            ].dotted
          ).font(.headline)
        }
        Spacer(minLength: 0)
        SignMark(sign: .flag)
      }.frame(minHeight: 56).contentShape(.rect).modifier(Sheeted())
    }.buttonStyle(.plain)
  }
  private func place(_ shop: KeptItem.Shop, _ center: CLLocationCoordinate2D, of item: KeptItem)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      if item.shops.count > 1 {
        HStack {
          VStack(alignment: .leading) {
            Text(shop.name).font(.headline);
            if let station = shop.station {
              Text(shop.isSure ? station : String(localized: .keptMayBeOther(station))).font(
                .footnote
              ).foregroundStyle(
                .secondary)
            }
          }; Spacer();
          Button(.keptDifferent) { replacing = Replacing(shop: shop) }.font(
            .subheadline.weight(.semibold))
        }
      }
      Map(
        initialPosition: .region(
          .init(center: center, latitudinalMeters: 700, longitudinalMeters: 700)),
        interactionModes: []
      ) { Marker(shop.name, coordinate: center) }
      .frame(height: 150).clipShape(.rect(cornerRadius: 20)).id(
        "\(center.latitude) \(center.longitude)")
      Button(.keptOpenMaps) {
        MKMapItem(
          location: CLLocation(latitude: center.latitude, longitude: center.longitude), address: nil
        ).openInMaps(named: shop.name)
      }.font(.subheadline.weight(.semibold))
    }
  }

  private func going(_ item: KeptItem) -> Arrival {
    var going = Arrival()
    going.kept = item.id
    going.wish =
      item.finding?.kind == .event
      ? item.title
      : String(localized: .keptGoTo(item.shops.count == 1 ? item.shops[0].name : item.title))
    if let starts = item.starts, starts.date > .now {
      going.wishAt =
        starts.hasTime
        ? starts.date
        : Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: starts.date)
    }
    return going
  }
}

private extension MKMapItem {
  func openInMaps(named name: String) { self.name = name; openInMaps() }
}

/// A picture of the post tells what its link would not.
struct UnreadButtons: View {
  let kept: Bag, item: KeptItem
  @State private var picked: PhotosPickerItem?
  var body: some View {
    HStack(spacing: 12) {
      Button(.keptFine) { kept.settle(item) }.buttonStyle(Pill(isFilled: false))
      PhotosPicker(selection: $picked, matching: .images) { Text(.keptSendScreen) }.buttonStyle(
        Pill(isFilled: true))
    }
    .onChange(of: picked) { _, new in
      guard let new else { return }
      picked = nil
      Task {
        if let data = try? await new.loadTransferable(type: Data.self) {
          await kept.add(data, to: item)
        } else {
          kept.trouble = String(localized: .askPictureFailed)
        }
      }
    }
  }
}

private struct ShopSearch: View {
  let kept: Bag, item: KeptItem
  let shop: KeptItem.Shop?
  @State private var words = ""
  @State private var found: [MKMapItem] = []
  @State private var said = String(localized: .keptSearchNote)
  @FocusState private var isTyping: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        if let shop, shop.center != nil {
          Button(.keptNoneOfThese) {
            Task {
              await kept.set(nil, for: item, instead: shop); dismiss()
            }
          }
        }
        ForEach(found, id: \.self) { place in
          Button {
            Task {
              await kept.set(place, for: item, instead: shop); dismiss()
            }
          } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(place.name ?? "").font(.headline);
              Text(place.address?.fullAddress.replacing("\n", with: " ") ?? "").font(.footnote)
                .foregroundStyle(.secondary)
            }
          }.accessibilityIdentifier("shop")
        }
        Text(said).font(.footnote).foregroundStyle(.secondary)
      }
      .scrollContentBackground(.hidden).background(.ground)
      .searchable(
        text: $words, placement: .navigationBarDrawer(displayMode: .always),
        prompt: String(localized: .keptSearchExample)
      )
      .navigationTitle(.keptWhichShop).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionCancel) { dismiss() } }
      }
    }
    .foregroundStyle(.ink).tint(.ink)
    .onAppear {
      words = [shop?.name, item.finding?.places.first { $0.name == shop?.name }?.area].compactMap(
        \.self
      ).joined(separator: " ")
    }
    .task(id: words) {
      let asked = words.trimmingCharacters(in: .whitespaces)
      guard !asked.isEmpty else { found = []; return }
      try? await Task.sleep(for: .milliseconds(450))
      guard !Task.isCancelled else { return }
      do {
        let new = try await Bag.search(asked)
        guard !Task.isCancelled else { return }
        found = new
        said = new.isEmpty ? String(localized: .keptSearchNone) : String(localized: .keptSearchNote)
      } catch { if !Task.isCancelled { said = String(localized: .keptSearchFailed) } }
    }
  }
}
