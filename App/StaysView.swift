import Kept
import MapKit
import SwiftUI

/// One day, stop by stop.
struct StaysView: View {
  let log: StayLog
  let watch: Watch
  @State private var day = Calendar.current.startOfDay(for: .now)
  @State private var camera = MapCameraPosition.automatic
  private enum Sheet: Identifiable {
    case stay(Stay), car
    var id: Stay.ID? { if case .stay(let stay) = self { stay.id } else { nil } }
  }
  @State private var opened: Sheet?
  @State private var clearing: Clearing?
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  private enum Clearing { case day, all }

  var body: some View {
    let stops = log.on(day), drives = log.drives(on: day)
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Button(.staysPrevious, systemImage: "chevron.left") { move(-1) }.disabled(!hasEarlier)
            Text(title).font(.title2.bold()).frame(maxWidth: .infinity)
            Button(.staysNext, systemImage: "chevron.right") { move(1) }.disabled(
              Calendar.current.isDateInToday(day))
          }.labelStyle(.iconOnly).font(.title3.weight(.semibold)).buttonStyle(.plain).frame(
            height: 44)
          if !stops.isEmpty {
            Map(position: $camera) {
              ForEach(Array(stops.enumerated()), id: \.element.id) { index, stay in
                Annotation(log.title(stay), coordinate: stay.center) { Number(value: index + 1) }
                  .annotationTitles(.hidden)
              }
            }
            .frame(height: 240).clipShape(.rect(cornerRadius: 24))
          }
          permission
          if stops.isEmpty, drives.isEmpty {
            Text(
              Calendar.current.isDateInToday(day)
                ? String(localized: .staysEmptyToday) : String(localized: .staysEmpty)
            ).foregroundStyle(.secondary)
          }
          VStack(alignment: .leading, spacing: 0) {
            ForEach(DayLine.all(stops, drives)) { line in
              switch line {
              case .stay(let number, let stay):
                Button {
                  opened = .stay(stay)
                } label: {
                  row(number, stay)
                }.buttonStyle(.plain)
              case .drive(let drive): row(drive)
              case .moving(let gap, _):
                Text(.staysMoving(StayView.length(gap))).font(.footnote).foregroundStyle(
                  .secondary
                ).padding(.leading, 50).padding(.vertical, 6)
              }
            }
          }
          if log.isCutOff {
            Button(.staysLookUpAgain, systemImage: "arrow.clockwise") {
              Task { await log.lookUp(log.on(day)) }
            }.font(.footnote.weight(.semibold))
          }
          Text(.staysPrivacy).font(.footnote)
            .foregroundStyle(.secondary)
        }.padding(.horizontal, 26).padding(.bottom, 40)
      }
      .background(.ground)
      .navigationTitle(.staysTitle).navigationBarTitleDisplayMode(.inline)
      // The button to go back stands where the title would be.
      .toolbar(removing: .title)
      .toolbar {
        Menu(.staysSettings, systemImage: "ellipsis") {
          Toggle(
            .staysKeep,
            isOn: Binding {
              log.isOn
            } set: {
              log.keep($0)
              // Asking for permission belongs to the button.
              if $0, watch.status == .authorizedAlways { watch.begin() }
            })
          Button(.carConnect, systemImage: "car") { opened = .car }
          Button(.staysDeleteDay, systemImage: "trash", role: .destructive) { clearing = .day }
            .disabled(stops.isEmpty && drives.isEmpty)
          Button(.staysDeleteAll, systemImage: "trash", role: .destructive) { clearing = .all }
            .disabled(!hasAny(before: .distantFuture))
        }
      }
      .confirmationDialog(
        clearing == .all
          ? String(localized: .staysDeleteAllAsk) : String(localized: .staysDeleteDayAsk(title)),
        isPresented: Binding {
          clearing != nil
        } set: {
          if !$0 { clearing = nil }
        }, titleVisibility: .visible
      ) {
        Button(.actionDelete, role: .destructive) {
          if clearing == .all { log.forgetAll() } else { log.forgetDay(day) }
        }
      } message: {
        Text(clearing == .all ? .staysDeleteAllNote : .staysDeleteDayNote)
      }
    }
    .foregroundStyle(.ink)
    .task(id: "\(day) \(scenePhase) \(stops.count)") {
      if scenePhase == .active { camera = .automatic; await log.lookUp(log.on(day)) }
    }
    .sheet(item: $opened) {
      switch $0 {
      case .stay(let stay): StayView(log: log, watch: watch, stay: stay)
      case .car: CarView(log: .shared)
      }
    }
  }

  @ViewBuilder private var permission: some View {
    if !log.isOn {
      Text(.staysOff).font(.subheadline.weight(.semibold))
    } else if watch.status == .notDetermined {
      Button(.staysStart) {
        log.keep(true); watch.begin()
      }.buttonStyle(Pill(isFilled: true))
    } else if watch.status != .authorizedAlways {
      VStack(alignment: .leading, spacing: 8) {
        Label(.staysPermission, systemImage: "exclamationmark.triangle.fill").font(
          .footnote.weight(.semibold)
        ).foregroundStyle(.orange)
        Button(.actionOpenSettings) {
          log.keep(true); watch.begin();
          if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }.font(.subheadline.weight(.semibold))
      }
    }
  }

  private var title: String {
    Calendar.current.isDateInToday(day)
      ? String(localized: .dayToday)
      : Calendar.current.isDateInYesterday(day)
        ? String(localized: .dayYesterday) : KeptItem.say(day, false)
  }
  private var hasEarlier: Bool { hasAny(before: day) }
  private func hasAny(before date: Date) -> Bool {
    log.stays.all.contains { ($0.from ?? $0.to ?? .now) < date }
      || DriveLog.shared.on(.init(start: .distantPast, end: date)).contains { $0.from < date }
  }
  private func move(_ days: Int) {
    if let to = Calendar.current.date(byAdding: .day, value: days, to: day) { day = to }
  }

  private func row(_ number: Int, _ stay: Stay) -> some View {
    HStack(alignment: .top, spacing: 16) {
      Number(value: number)
      VStack(alignment: .leading, spacing: 3) {
        Text(log.title(stay)).font(.headline)
        Text(StayView.time(stay, in: day)).font(.subheadline).foregroundStyle(.secondary)
          .monospacedDigit()
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right").foregroundStyle(.secondary).padding(.top, 6)
    }.padding(.vertical, 8).contentShape(.rect)
  }

  private func row(_ drive: Drive) -> some View {
    let words =
      switch drive.end {
      case .driving: String(localized: .driveGoing(StayView.since(drive.from, in: day)))
      case .at(let to): String(localized: .drive(StayView.time(drive.from, to, in: day)))
      case .unknown: String(localized: .drive(StayView.since(drive.from, in: day)))
      }
    return Label(words, systemImage: "car.fill").font(.subheadline).monospacedDigit().padding(
      .leading, 50
    ).padding(.vertical, 8)
  }
}

private struct Number: View {
  let value: Int
  var body: some View {
    Text(value.formatted()).font(.subheadline.bold()).foregroundStyle(.ground).frame(
      width: 34, height: 34
    )
    .background(.ink, in: .circle).overlay { Circle().stroke(.ground, lineWidth: 2) }
  }
}

/// One stop: what it was, and what to do with it.
private struct StayView: View {
  let log: StayLog
  let watch: Watch
  let stay: Stay
  @State private var name = ""
  @State private var isDeleting = false
  @State private var isAdding = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let known = log.known(stay)
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Map(
            initialPosition: .region(
              .init(center: stay.center, latitudinalMeters: 400, longitudinalMeters: 400)),
            interactionModes: []
          ) {
            MapCircle(center: stay.center, radius: max(stay.accuracy, 20)).foregroundStyle(
              .blue.opacity(0.14)
            ).stroke(.blue, lineWidth: 2)
          }.frame(height: 200).clipShape(.rect(cornerRadius: 24))
          VStack(alignment: .leading, spacing: 4) {
            Text(log.title(stay)).font(.title.bold())
            Text(Self.time(stay, in: nil)).foregroundStyle(.secondary)
          }
          if log.place(stay) == nil {
            VStack(alignment: .leading, spacing: 12) {
              Text(known == nil ? String(localized: .stayWhere) : String(localized: .stayRename))
                .font(.headline)
              ForEach((stay.nearby ?? []).filter { $0 != known }, id: \.self) { near in
                Button {
                  choose(near)
                } label: {
                  Text(near).frame(maxWidth: .infinity, alignment: .leading).padding(
                    .horizontal, 18
                  ).frame(minHeight: 48).overlay { Capsule().stroke(.ink, lineWidth: 1.5) }
                    .contentShape(.capsule)
                }.buttonStyle(.plain)
              }
              TextField(.stayOwn, text: $name).submitLabel(.done).onSubmit {
                choose(name)
              }
              .padding(.horizontal, 18).frame(height: 48).overlay {
                Capsule().stroke(.secondary, lineWidth: 1)
              }
              Text(.stayOwnNote).font(.footnote).foregroundStyle(.secondary)
            }
            Button(.stayToPlace, systemImage: "mappin.and.ellipse") { isAdding = true }.font(
              .headline
            ).frame(minHeight: 44).disabled(watch.places.count >= Watch.most)
          }
          Button(.stayDelete, systemImage: "trash", role: .destructive) { isDeleting = true }
            .foregroundStyle(.red).frame(minHeight: 44)
        }.padding(26)
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.notebookClose) { dismiss() } }
      }
      .confirmationDialog(.entryDelete, isPresented: $isDeleting, titleVisibility: .visible) {
        Button(.actionDelete, role: .destructive) {
          log.forget([stay]); dismiss()
        }
      } message: {
        Text(.stayDeleteNote)
      }
      .sheet(isPresented: $isAdding) {
        PlaceView(watch: watch, name: known ?? "", at: stay.center) { _ in dismiss() }
      }
    }
    .foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
  }

  private func choose(_ given: String) {
    let said = given.trimmingCharacters(in: .whitespaces)
    guard !said.isEmpty else { return }
    log.call(stay, said)
    dismiss()
  }

  /// The hour, with the day where it is not the one being looked at.
  private static func say(_ date: Date, in day: Date?) -> String {
    let hour = date.formatted(.dateTime.hour().minute())
    return day.map { Calendar.current.isDate($0, inSameDayAs: date) } == true
      ? hour : "\(KeptItem.say(date, false)) \(hour)"
  }
  static func time(_ stay: Stay, in day: Date?) -> String {
    switch (stay.from, stay.to) {
    case (let from?, let to?): time(from, to, in: day)
    case (let from?, nil):
      String(
        localized: .spanLasting(
          String(localized: .spanSinceNow(say(from, in: day))),
          length(Date.now.timeIntervalSince(from))))
    case (nil, let to?): String(localized: .spanUntil(say(to, in: day)))
    case (nil, nil): ""
    }
  }
  static func time(_ from: Date, _ to: Date, in day: Date?) -> String {
    String(
      localized: .spanLasting(
        String(localized: .range(say(from, in: day), say(to, in: day))),
        length(to.timeIntervalSince(from))))
  }
  static func since(_ from: Date, in day: Date?) -> String {
    String(localized: .spanSince(say(from, in: day)))
  }
  static func length(_ seconds: TimeInterval) -> String {
    let minutes = max(Int(seconds / 60), 1)
    return Duration.seconds(minutes * 60).formatted(
      .units(allowed: [.hours, .minutes], width: .narrow))
  }
}
