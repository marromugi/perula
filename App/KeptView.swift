import Kept
import MapKit
import PhotosUI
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
  @State private var picked: PhotosPickerItem?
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
  private func page(_ item: KeptItem) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        KeptPicture(kept: kept, item: item, wide: true).frame(
          height: item.pictures.isEmpty && !isComing(item) ? 180 : 360)
        VStack(alignment: .leading, spacing: 20) {
          VStack(alignment: .leading, spacing: 8) {
            Text(item.title).font(.title.bold())
            if let words = item.finding?.summary, words != item.title { Text(words) }
            TextField(.keptNote, text: $note, axis: .vertical).foregroundStyle(.secondary).onChange(
              of: note
            ) { kept.note($1, on: item) }
          }
          if let shop = item.doubtful {
            VStack(alignment: .leading, spacing: 12) {
              Text(.keptIsRight).font(.headline)
              Text([shop.shownArea, shop.address].compactMap(\.self).joined(separator: "\n")).font(
                .subheadline
              ).foregroundStyle(.secondary)
              HStack(spacing: 12) {
                Button(.keptNo) { replacing = Replacing(shop: shop) }.buttonStyle(
                  Pill(isFilled: false))
                Button(.keptYes) { kept.confirm(item) }.buttonStyle(Pill(isFilled: true))
              }
            }
          }
          if let plan {
            HStack {
              Label(plan, systemImage: "calendar").font(.subheadline.weight(.semibold)).lineLimit(2)
              Spacer()
              Button(.keptNotThisPlan) {
                now.untie(plan, item.id); dismiss()
              }.font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(minHeight: 44)
            }
          }
          if item.state == .unread { UnreadButtons(kept: kept, item: item) }
          if let put, item.filed == nil, !Projects.shared.all.isEmpty {
            Menu(.keptToProject, systemImage: "folder.badge.plus") {
              ForEach(Projects.shared.all) { project in
                Button(
                  Sharing.shared.partner(of: project.id).map {
                    String(localized: .chatSeenToo(project.name, $0))
                  }
                    ?? project.name
                ) {
                  put(project); dismiss()
                }
              }
            }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
          }
          ArticleView(item: item)
          rows(item)
          ForEach(item.shops) { shop in
            if let center = shop.center { place(shop, center, of: item) }
          }
          if item.state == .settled || item.state == .found, item.finding?.kind != .article,
            item.finding?.kind != .product, item.shops.isEmpty
          {
            Button(.keptAddShop) { replacing = Replacing() }.font(.subheadline.weight(.semibold))
              .frame(height: 44)
          }
        }
        .padding(26)
      }
    }
    .ignoresSafeArea(edges: .top)
    .safeAreaInset(edge: .bottom) {
      if item.finding?.kind == .place || item.finding?.kind == .event || !item.shops.isEmpty {
        HStack(spacing: 12) {
          if item.shops.count == 1, item.doubtful == nil {
            Button(.keptWrongShop) { replacing = Replacing(shop: item.shops[0]) }.buttonStyle(
              Pill(isFilled: false))
          }
          Button(.keptChooseDay) { draft = going(item) }.buttonStyle(Pill(isFilled: true))
        }.padding(.horizontal, 26).padding(.vertical, 10).background(.ground)
      }
    }
    .overlay(alignment: .top) {
      HStack {
        Button(.actionBack, systemImage: "chevron.left") { dismiss() }
        Spacer()
        Menu(.actionMore, systemImage: "ellipsis") {
          if StayLog.shared.been(item) == nil, !item.shops.isEmpty {
            Button(.keptMarkBeen, systemImage: "checkmark") { kept.say(true, of: item) }
          }
          if item.hasOwnPicture {
            Button(.keptToNotebook, systemImage: "book.closed") { isNoting = true }
          }
          Button(.actionDelete, systemImage: "trash", role: .destructive) { isDeleting = true }
        }
      }
      .labelStyle(.iconOnly).font(.headline).buttonStyle(.glass).buttonBorderShape(.circle)
      .controlSize(.large).padding(16)
    }
    .background(.ground).foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
    .onAppear { note = item.note ?? "" }
    .sheet(item: $replacing) { ShopSearch(kept: kept, item: item, shop: $0.shop) }
    .sheet(item: $draft) { AskView(now: now, draft: $0) }
    .sheet(isPresented: $isNoting) {
      AskView(now: now, draft: Arrival(), picture: kept.whole(item))
    }
    .confirmationDialog(
      .deleteAsk(item.title), isPresented: $isDeleting, titleVisibility: .visible
    ) {
      Button(.actionDelete, role: .destructive) {
        kept.remove(item); dismiss()
      }
    }
  }

  @ViewBuilder private func rows(_ item: KeptItem) -> some View {
    VStack(spacing: 0) {
      if let days = item.days { row(String(localized: .keptWhen), days) }
      if item.shops.count == 1 {
        let shop = item.shops[0];
        row(
          String(localized: .factPlace),
          [shop.station, shop.address ?? (shop.center == nil ? shop.area : nil)].compactMap(\.self)
            .joined(separator: "\n").nonEmpty ?? String(localized: .keptUnknown))
      }
      if item.finding?.kind == .place || item.finding?.kind == .event, item.shops.count < 2 {
        row(
          String(localized: .keptHours),
          item.finding?.hours.map { String(localized: .keptHoursShared($0)) }
            ?? String(localized: .keptUnknown))
      }
      if let link = item.link, let source = item.origin {
        Button {
          openURL(link)
        } label: {
          row(String(localized: .keptOrigin), "\(source) ›")
        }.buttonStyle(.plain)
      }
      if let been = StayLog.shared.been(item) {
        Menu {
          if !been.isSure {
            Button(.keptBeen, systemImage: "checkmark") { kept.say(true, of: item) }
          }
          Button(.keptNotBeen, systemImage: "xmark") { kept.say(false, of: item) }
        } label: {
          row(
            String(localized: .keptMark),
            "\(been.isSure ? String(localized: .keptBeen) : String(localized: .keptMaybeBeen))\(been.day.map { "(\(KeptItem.say($0, false)))" } ?? "") ›"
          )
        }.buttonStyle(.plain)
      }
      row(String(localized: .keptDay), KeptItem.say(item.at, false))
    }
  }
  private func row(_ name: String, _ value: String) -> some View {
    VStack(spacing: 0) {
      Divider()
      HStack(alignment: .top) {
        Text(name).foregroundStyle(.secondary); Spacer(minLength: 24);
        Text(value).multilineTextAlignment(.trailing)
      }.font(.subheadline).padding(.vertical, 14).contentShape(.rect)
    }.accessibilityElement(children: .combine)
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

private extension String { var nonEmpty: String? { isEmpty ? nil : self } }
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
