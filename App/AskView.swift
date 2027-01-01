import CoreLocation
import Kept
import PhotosUI
import SwiftUI

/// One sentence in, and what was understood shown under it, to be put right before it is kept.
struct AskView: View {
  private enum Notice: Double, CaseIterable, Identifiable {
    case start = 0, half = 1800, hour = 3600, day = 86400
    var id: Self { self }
    var title: String {
      switch self {
      case .start: String(localized: .noticeStart);
      case .half: String(localized: .noticeHalfHour);
      case .hour: String(localized: .noticeHour);
      case .day: String(localized: .noticeDayBefore)
      }
    }
  }
  let now: Now
  let draft: Arrival
  /// Said already, in the bar of the first screen.
  var said = ""
  @State private var sentence: String
  @State private var title: String
  @State private var cue: Cue
  @State private var date: Date
  @State private var isPlan: Bool
  @State private var notice: Notice
  @State private var isWorking = false
  @State private var isDeleting = false
  @State private var trouble: String?
  /// What the person has set by hand is no longer read from the sentence.
  @State private var isSet = false
  @State private var isPlanSet: Bool
  @State private var link: String
  @State private var isOnlyMine: Bool?
  @State private var watch = Watch.shared
  @State private var placeID: String
  /// A name said that no place has yet.
  @State private var unknown: String?
  private enum Sheet: Identifiable {
    case place(named: String), car
    var id: String? { if case .place(let name) = self { name } else { nil } }
  }
  @State private var sheet: Sheet?
  /// Handed over with the sentence, to be read by Claude.
  @State private var picture: Data?
  @State private var picked: PhotosPickerItem?
  @State private var isCameraOpen = false
  @State private var isHanding = false
  /// What can be set here, as it was when this came up.
  private struct Settings: Equatable {
    let title: String, cue: Cue, date: Date, isPlan: Bool, notice: Notice, link: String
    let place: String, unknown: String?, isOnlyMine: Bool?
  }
  @State private var opened: Settings?
  @FocusState private var isTyping: Bool
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  init(now: Now, draft: Arrival, picture: Data? = nil, said: String = "") {
    self.said = said
    _picture = State(initialValue: picture)
    self.now = now
    self.draft = draft
    let isNew = draft.title.isEmpty
    sentence = draft.wish ?? draft.title
    title = draft.wish ?? draft.title
    cue =
      draft.wish != nil || draft.starts != nil
      ? .time : isNew ? .undecided : draft.at == nil ? draft.cue : .time
    let soon = Date.now.addingTimeInterval(3600)
    date =
      draft.wishAt ?? draft.starts ?? draft.at.map { max($0, .now) } ?? Calendar.current.date(
        bySetting: .minute, value: 0, of: soon) ?? soon
    isPlan = draft.event != nil || draft.wish != nil
    isPlanSet = draft.wish != nil
    placeID = draft.place ?? "home"
    link = draft.link?.absoluteString ?? ""
    notice =
      draft.starts.flatMap { start in
        draft.at.flatMap { Notice(rawValue: start.timeIntervalSince($0).rounded()) }
      } ?? .half
  }

  private var isNew: Bool { draft.title.isEmpty }
  private var settings: Settings {
    Settings(
      title: title, cue: cue, date: date, isPlan: isPlan, notice: notice, link: link,
      place: placeID, unknown: unknown, isOnlyMine: isOnlyMine)
  }
  private var hasChanged: Bool { opened.map { $0 != settings } == true }
  private var brought: Date { isPlan ? date.addingTimeInterval(-notice.rawValue) : date }
  /// Nothing written is no link. Nothing at all is given for what is none.
  private var page: URL?? {
    let words = link.trimmingCharacters(in: .whitespacesAndNewlines)
    if words.isEmpty { return .some(nil) }
    if words == draft.link?.absoluteString { return .some(draft.link) }
    guard let page = Arrival.page(words) ?? Arrival.page("https://\(words)"),
      page.host()?.contains(".") == true
    else { return nil }
    return page
  }
  private var showsLink: Bool { isPlan || draft.link != nil }
  private var needsPlace: Bool { cue == .leaving || cue == .home }
  private var place: Place? { unknown == nil ? watch.places.first { $0.id == placeID } : nil }
  private var isCar: Bool { unknown == nil && placeID == Place.car }
  private var isReady: Bool {
    !title.isEmpty && !isWorking && (page != nil || !showsLink)
      && (!needsPlace || isCar || place != nil)
  }
  private var placeName: String { unknown ?? place?.name ?? String(localized: .placeHome) }

  private var isForNotebook: Bool {
    isNew && draft.wish == nil
      && (picture != nil || !isSet && cue == .undecided && Handed.isForNotebook(sentence))
  }

  var body: some View {
    if isHanding {
      NavigationStack {
        HandedView(request: sentence.trimmingCharacters(in: .whitespacesAndNewlines)) { dismiss() }
      }.tint(.ink).presentationBackground(.page).interactiveDismissDisabled()
    } else {
      asking
    }
  }
  private var asking: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        head.padding(.horizontal, 4).padding(.bottom, 4)
        if isNew, draft.wish == nil { pictures }
        if isForNotebook {
          Text(picture != nil ? .askClaude : .askNotebook).font(.subheadline)
            .foregroundStyle(.quiet).padding(.horizontal, 4)
        } else if isNew, sentence.isEmpty, Locale.current.isJapanese {
          examples
        } else if let sought {
          foundAgain(sought)
        } else {
          understood
          if isNew, draft.wish == nil, cue == .undecided, !isSet {
            Button(.askToNotebook) { isHanding = true }.font(.amount).underline()
              .frame(minHeight: 44).padding(.horizontal, 4)
          }
        }
      }.padding(.horizontal, 14).padding(.vertical, 16)
    }
    .scrollDismissesKeyboard(.immediately)
    .safeAreaInset(edge: .bottom) {
      if isForNotebook {
        Button(.askRead, action: handOver).buttonStyle(Pill(isFilled: true))
          .padding(.horizontal, 18).padding(.vertical, 10).background(.page)
      } else if isNew, sought == nil {
        Button(isPlan && cue == .time ? .askWithCalendar : .askDo) { Task { await keep() } }
          .buttonStyle(Pill(isFilled: true)).disabled(!isReady).opacity(isReady ? 1 : 0.3)
          .padding(.horizontal, 18).padding(.vertical, 10).background(.page)
      }
    }
    .animation(.smooth(duration: 0.3), value: hasChanged)
    .animation(.smooth(duration: 0.3), value: cue)
    .animation(.smooth(duration: 0.3), value: isPlan)
    .presentationBackground(.page)
    .foregroundStyle(.ink)
    .tint(.ink)
    .onAppear {
      if opened == nil { opened = settings }
      if !said.isEmpty {
        sentence = said
      } else if isNew, draft.wish == nil, picture == nil {
        isTyping = true
      }
    }
    .confirmationDialog(
      .deleteAsk(draft.title), isPresented: $isDeleting, titleVisibility: .visible
    ) {
      if draft.event != nil {
        Button(.askDeleteWithPlan, role: .destructive) {
          now.remove(draft, withPlan: true); dismiss()
        }
        Button(.askDeleteOnly, role: .destructive) {
          now.remove(draft, withPlan: false); dismiss()
        }
      } else {
        Button(.actionDelete, role: .destructive) {
          now.remove(draft, withPlan: false); dismiss()
        }
      }
    }
    .onChange(of: picked) { _, new in
      guard let new else { return }
      picked = nil
      Task {
        if let data = try? await new.loadTransferable(type: Data.self),
          let small = PagePreview.shrink(data, to: 2400)
        {
          picture = small
        } else {
          trouble = String(localized: .askPictureFailed)
        }
      }
    }
    .fullScreenCover(isPresented: $isCameraOpen) {
      Camera { data in
        if let data { picture = PagePreview.shrink(data, to: 2400) }; isCameraOpen = false
      }.ignoresSafeArea()
    }
    .sheet(item: $sheet) {
      switch $0 {
      case .place(let name):
        PlaceView(watch: watch, name: name) {
          placeID = $0.id; unknown = nil
        }
      case .car: CarView(log: .shared)
      }
    }
    .alert(
      String(localized: .askNotAdded),
      isPresented: Binding {
        trouble != nil
      } set: {
        if !$0 { trouble = nil }
      }
    ) {
      Button(.actionOpenSettings) {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
      }
      Button(.actionClose, role: .cancel) {}
    } message: {
      Text(trouble ?? "")
    }
  }

  private var head: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        RoundButton(.actionCancel, "xmark") { dismiss() }
        Spacer()
        if !isNew {
          RoundButton(.actionDelete, "trash") { isDeleting = true }
          if hasChanged { KeepButton(isReady: isReady) { Task { await keep() } } }
        }
      }.padding(.bottom, 12)
      TextField(
        .askWhat, text: $sentence,
        prompt: Text(picture != nil ? .askNote : isNew ? .askExample : .askWhat)
          .foregroundStyle(.quiet), axis: .vertical
      )
      .font(.pageTitle).lineLimit(1...4).focused($isTyping).submitLabel(.done)
      .onChange(of: sentence) { _, new in
        // The keyboard's Return is an answer, not a new line.
        if new.contains("\n") {
          sentence = new.replacing("\n", with: ""); isTyping = false; return
        }
        read(new)
      }
    }
  }
  private var examples: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(.askExamples).font(.head).padding(.horizontal, 4).padding(.bottom, 8)
      VStack(alignment: .leading, spacing: 0) {
        let all = [
          String(localized: .askExamplesDentist), String(localized: .askExamplesUmbrella),
          String(localized: .askExamplesExpenses), String(localized: .askExamplesBooks),
        ]
        ForEach(all, id: \.self) { example in
          if example != all.first { Divider() }
          Button {
            sentence = example
          } label: {
            Text(example).font(.line).multilineTextAlignment(.leading).padding(.vertical, 12)
              .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
          }.buttonStyle(.plain)
        }
      }.modifier(Sheeted(vertical: 2))
    }.padding(.top, 8)
  }

  /// The words that look for something kept, when that is what the sentence asks.
  private var sought: String? {
    isNew && draft.wish == nil && !Bag.shared.items.isEmpty ? KeptItem.sought(in: sentence) : nil
  }
  private func foundAgain(_ words: String) -> some View {
    let found = Bag.shared.items.matching(words)
    return VStack(alignment: .leading, spacing: 16) {
      Text(found.isEmpty ? String(localized: .askNotFound(words)) : String(localized: .askIsItThis))
        .font(.head).padding(.horizontal, 4)
      KeptGrid(kept: .shared, items: Array(found.prefix(20))) { item in
        dismiss(); Bag.shared.opened = item.id
      }
    }
  }

  @ViewBuilder private var pictures: some View {
    if let picture, let image = UIImage(data: picture) {
      Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260).clipShape(
        .rect(cornerRadius: 16)
      ).accessibilityLabel(.askPicture)
        .overlay(alignment: .topTrailing) {
          Button(.askPictureRemove, systemImage: "xmark.circle.fill") { self.picture = nil }
            .labelStyle(
              .iconOnly
            ).font(.title2).padding(8)
        }
    } else {
      HStack(spacing: 12) {
        if Camera.isThere {
          Button(.askPictureTake, systemImage: "camera") {
            isTyping = false; isCameraOpen = true
          }
        }
        PhotosPicker(selection: $picked, matching: .images) {
          Label(.askPictureChoose, systemImage: "photo")
        }
      }.buttonStyle(Choice(isSmall: true))
    }
  }

  @ViewBuilder private var understood: some View {
    VStack(alignment: .leading, spacing: 2) {
      if title != sentence.trimmingCharacters(in: .whitespaces) || title.isEmpty {
        Text(title.isEmpty ? String(localized: .askWhat) : title).font(.line)
      }
      Text(summary).font(.subheadline).foregroundStyle(.quiet)
    }.accessibilityElement(children: .combine).padding(.horizontal, 4).padding(.bottom, 4)
    when.modifier(Sheeted())
    if needsPlace {
      VStack(alignment: .leading, spacing: 10) { placeRows }.padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading).modifier(Sheeted())
    }
    if showsLink { linkRow.modifier(Sheeted(vertical: 4)) }
    // The others are told of what has a time or none, and not of what waits for a place.
    if !needsPlace { seen }
  }

  private var when: some View {
    VStack(alignment: .leading, spacing: 0) {
      // What is in the calendar always has a time.
      if draft.event == nil {
        Text(.askWhen).font(.footnote).foregroundStyle(.quiet).padding(.vertical, 6)
        Flow(gap: 8) {
          chip(.factWhen, .time)
          chip(.askLeaving, .leaving)
          chip(.askArriving, .home)
          chip(.askUndecided, .undecided)
        }.padding(.bottom, cue == .time ? 12 : 6)
        if cue == .time { Divider() }
      }
      if cue == .time {
        row {
          DatePicker(
            isPlan ? String(localized: .askStarts) : String(localized: .factWhen),
            selection: Binding {
              date
            } set: {
              date = $0; isSet = true
            }, displayedComponents: [.date, .hourAndMinute])
        }
        if !isPlan, date <= .now { warning(.askTimePassed) }
        if draft.event == nil {
          Divider()
          row {
            Toggle(
              .askAlsoCalendar,
              isOn: Binding {
                isPlan
              } set: {
                isPlan = $0; isPlanSet = true
              }
            ).tint(.green)
          }
        }
        if isPlan {
          Divider()
          row {
            Text(.askNotice)
            Spacer()
            Picker(.askNotice, selection: $notice) {
              ForEach(Notice.allCases) { Text($0.title).tag($0) }
            }.labelsHidden()
          }
          if brought <= .now { warning(.askNoticePassed) }
        }
      }
    }
  }
  private func row(@ViewBuilder _ content: () -> some View) -> some View {
    HStack(spacing: 8, content: content).font(.line).padding(.vertical, 4).frame(minHeight: 48)
  }

  /// What is for something the person keeps to themself is kept with it.
  @ViewBuilder private var seen: some View {
    if let project = draft.project, let kept = draft.kept,
      Sharing.shared.isHidden(kept, in: project),
      Sharing.shared.giver(of: draft.id, in: project) == nil
    {
      Text(.entryOnlyYou).font(.footnote).foregroundStyle(.quiet).padding(.horizontal, 4)
    } else {
      SeenBy(
        thing: draft.id, whole: draft.project, isOnlyMine: $isOnlyMine, plan: (true, draft.kept))
    }
  }
  private var summary: String {
    switch cue {
    case .time:
      isPlan
        ? notice == .start
          ? String(localized: .askSummaryStart(Arrival.say(date)))
          : String(localized: .askSummaryBefore(Arrival.say(date), notice.title))
        : String(localized: .askSummaryTime(Arrival.say(date)))
    case .leaving where isCar: String(localized: .askSummaryGettingOut)
    case .home where isCar: String(localized: .askSummaryGettingIn)
    case .leaving: String(localized: .askSummaryLeaving(placeName))
    case .home: String(localized: .askSummaryArriving(placeName))
    case .undecided: String(localized: .askSummaryUndecided)
    }
  }

  @ViewBuilder private var placeRows: some View {
    if isCar || place != nil {
      HStack {
        Text(.factPlace).font(.line)
        Spacer()
        Menu(isCar ? String(localized: .car) : placeName) {
          choices
          if watch.places.count < Watch.most {
            Button(.askOtherPlace, systemImage: "magnifyingglass") {
              isTyping = false; sheet = .place(named: "")
            }
          }
        }.font(.amount)
      }.frame(minHeight: 44)
      if let place {
        PlaceGlance(place: place)
        PlaceWarning(watch: watch)
        if cue == .leaving {
          Text(.askLeavingNote).font(.footnote).foregroundStyle(.quiet)
        }
      } else if DriveLog.shared.signal == nil {
        Button(.carConnect) {
          isTyping = false; sheet = .car
        }.buttonStyle(Pill(isFilled: false))
      }
    } else {
      Text(.askWhereIs(placeName)).font(.line)
      Text(.askWhereIsNote).font(.footnote).foregroundStyle(.quiet)
      if watch.places.count < Watch.most {
        Button(.askFindOnMap) {
          isTyping = false; sheet = .place(named: placeName)
        }.buttonStyle(Pill(isFilled: false))
      }
      Group {
        if watch.places.isEmpty { choices } else { Menu(.askChoosePlace) { choices } }
      }.font(.amount)
    }
  }

  @ViewBuilder private var choices: some View {
    ForEach(watch.places) { place in
      Button(place.name, systemImage: place.id == "home" ? "house" : "mappin") {
        choose(place.id)
      }
    }
    Button(.car, systemImage: "car") { choose(Place.car) }
  }
  private func choose(_ id: String) { (placeID, unknown, isSet) = (id, nil, true) }

  private func warning(_ words: LocalizedStringResource) -> some View {
    Label(words, systemImage: "exclamationmark.triangle.fill").font(.footnote.weight(.semibold))
      .foregroundStyle(.soon).padding(.bottom, 10)
  }

  private var linkRow: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        TextField(.cardLink, text: $link, prompt: Text(.askLink).foregroundStyle(.quiet))
          .font(.line).keyboardType(.URL).textInputAutocapitalization(.never)
          .autocorrectionDisabled().accessibilityIdentifier("link").frame(minHeight: 44)
        if case .some(let page?) = page {
          Button(.askLinkOpen, systemImage: "arrow.up.right") { openURL(page) }
            .labelStyle(.iconOnly).font(.amount).frame(minWidth: 44, minHeight: 44)
        } else {
          SignMark(sign: .link)
        }
      }
      if page == nil { warning(.askLinkWrong) }
    }
  }
  private func chip(_ name: LocalizedStringResource, _ value: Cue) -> some View {
    Button(name) {
      cue = value; isSet = true; isTyping = false; if value != .time { isPlan = false }
    }
    .buttonStyle(Choice(isFilled: cue == value, isSmall: true))
    .accessibilityAddTraits(cue == value ? .isSelected : [])
  }

  /// Gives what was said, and the picture with it, to be read by Claude.
  private func handOver() {
    isTyping = false
    guard let picture else { isHanding = true; return }
    let said = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    dismiss()
    Handing.shared.show()
    Task { await Handing.shared.hand(picture, request: said) }
  }
  private func read(_ words: String) {
    let ask = Ask.read(words, places: watch.places.map(\.name))
    // An old one keeps its time unless the new words say another.
    guard draft.wish == nil else {
      // Begun from a kept thing: only a time said changes the time.
      title = ask.title
      if !isSet, let found = ask.date { date = found }
      return
    }
    guard isNew || ask.cue != .undecided && words != draft.title else {
      title = words.trimmingCharacters(in: .whitespaces); return
    }
    title = ask.title
    // The day it was begun with stays until the words say another.
    guard !isSet, ask.cue != .undecided || draft.starts == nil else { return }
    cue = ask.cue
    if ask.cue == .leaving || ask.cue == .home {
      let known =
        ask.place.map { name in
          name == Place.car ? Place.car : watch.places.first { $0.name == name }?.id
        } ?? "home"
      (placeID, unknown) = (known ?? "home", known == nil ? ask.place : nil)
    }
    if let found = ask.date { date = found }
    if !isPlanSet, draft.event == nil { isPlan = ask.isPlan }
  }

  private func keep() async {
    isWorking = true
    defer { isWorking = false }
    var kept = draft
    kept.title = title
    (kept.wish, kept.wishAt) = (nil, nil)
    kept.cue = cue
    kept.at = cue == .time ? brought : nil
    kept.place = needsPlace && placeID != "home" ? placeID : nil
    kept.starts = nil
    kept.link = page ?? draft.link
    if cue == .time, isPlan {
      kept.starts = date
      guard let id = await now.plan(kept, was: draft.event == nil ? nil : draft) else {
        trouble = String(localized: .askCalendarFailed)
        return
      }
      kept.event = id
    }
    SeenBy.keep(isOnlyMine, kept.id, in: kept.project)
    await now.put(kept)
    dismiss()
  }
}
