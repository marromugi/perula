import CoreImage.CIFilterBuiltins
import Kept
import SwiftUI
import Together

/// Two people meet: one shows a code, the other reads it, and both say yes.
struct MeetView: View {
  let sharing = Sharing.shared
  /// Goes on to choosing what to share.
  let done: () -> Void
  @State private var name = Sharing.shared.myName
  /// Of what is for everyone, what the other won't see. Nothing until the person is asked.
  @State private var off: Set<UUID> = []
  @State private var isWelcoming = false
  @FocusState private var isTyping: Bool
  @Environment(\.dismiss) private var dismiss
  private var plain: String {
    String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        step.frame(maxWidth: .infinity, alignment: .leading).padding(26).id(
          isWelcoming ? "welcoming" : key
        ).transition(.opacity)
      }
      .animation(.smooth, value: key).animation(.smooth, value: isWelcoming)
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 10) { choices }.padding(.horizontal, 26).padding(.vertical, 10)
      }
      .background(.ground)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(.actionClose) { leave() } } }
    }
    .foregroundStyle(.ink).tint(.ink)
    // What was asked was about the one who was coming then.
    .onChange(of: coming) { isWelcoming = false }
    .interactiveDismissDisabled(sharing.stage != .none)
    .sensoryFeedback(.success, trigger: key == "connected")
  }
  private var key: String {
    switch sharing.stage {
    case .none: "none"
    case .showing: "showing"
    case .checking: "checking"
    case .reading: "reading"
    case .invited: "invited"
    case .waiting: "waiting"
    case .connected: "connected"
    case .failed: "failed"
    }
  }
  /// Whom the person is about to say yes to.
  private var coming: String? {
    switch sharing.stage {
    case .checking(let bond): bond.name
    case .invited(let host): host
    default: nil
    }
  }
  /// The person's yes, once they know what the other will see.
  private func connect() {
    guard isWelcoming || sharing.forEveryone.isEmpty else { isWelcoming = true; return }
    sharing.show(next: sharing.forEveryone.map(\.id).filter { !off.contains($0) })
    isWelcoming = false
    if case .checking = sharing.stage {
      Task { await sharing.agree() }
    } else {
      begin { await sharing.accept() }
    }
  }
  private func leave() {
    switch sharing.stage {
    case .connected, .failed: sharing.seen()
    default: Task { await sharing.refuse() }
    }
    dismiss()
  }

  @ViewBuilder private var step: some View {
    VStack(alignment: .leading, spacing: 22) {
      if isWelcoming, let coming {
        WelcomeView(name: coming, off: $off)
      } else {
        stage
      }
    }
  }
  @ViewBuilder private var stage: some View {
    Group {
      switch sharing.stage {
      case .none:
        head(String(localized: .meetStart), String(localized: .meetNote))
        naming
      case .showing(let link, let until):
        head(String(localized: .meetScan), String(localized: .meetLink))
        Code(link: link).frame(maxWidth: 260).padding(22).background(
          .white, in: .rect(cornerRadius: 32)
        ).frame(maxWidth: .infinity)
        HStack(spacing: 4) {
          Text(.meetLeft);
          Text(timerInterval: Date.now...max(until, .now), countsDown: true).monospacedDigit();
          Text(.meetOnce)
        }.font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        ShareLink(item: link) {
          Label(.meetSendLink, systemImage: "square.and.arrow.up").frame(
            maxWidth: .infinity, minHeight: 44)
        }
      case .checking(let bond):
        head(String(localized: .meetCame(bond.name)), String(localized: .meetCameNote))
        signs(bond.pictures)
      case .reading:
        ProgressView(String(localized: .agentReading)).frame(maxWidth: .infinity, minHeight: 200)
      case .invited(let host):
        head(String(localized: .meetAsk(host)), String(localized: .meetNote))
        naming
      case .waiting(let host, let pictures):
        head(
          String(localized: .meetWaiting(host)),
          pictures.isEmpty
            ? String(localized: .meetWaitingNote) : String(localized: .meetSame(host)))
        if pictures.isEmpty {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else {
          signs(pictures)
        }
      case .connected(let name):
        Sticker(sign: .met, size: 170).padding(.leading, -8)
        head(
          String(localized: .agentConnected(name)),
          sees.map { String(localized: .meetConnectedSees(name, $0)) }
            ?? String(localized: .meetConnected))
      case .failed(let words): head(String(localized: .agentFailed), words)
      }
    }
  }
  /// What the one just met can see.
  private var sees: String? {
    let things = sharing.people.max { $0.at < $1.at }.map { sharing.things(with: $0, .view) } ?? []
    return things.isEmpty ? nil : things.formatted(.list(type: .and))
  }
  private var naming: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(.meetName).font(.subheadline).foregroundStyle(.secondary)
      TextField(.meetNameExample, text: $name).font(.title3.bold()).focused($isTyping).submitLabel(
        .done
      )
      .padding(.horizontal, 20).frame(height: 56).overlay {
        Capsule().stroke(.ink, lineWidth: 1.5)
      }.accessibilityIdentifier("myName")
    }
  }
  private func head(_ title: String, _ note: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.system(size: 32, weight: .bold))
      Text(note).foregroundStyle(.secondary).lineSpacing(3)
    }
  }
  private func signs(_ pictures: [String]) -> some View {
    HStack(spacing: 14) {
      ForEach(Array(pictures.enumerated()), id: \.offset) {
        Text($1).font(.system(size: 54)).frame(maxWidth: .infinity, minHeight: 104).background(
          Color.surface, in: .rect(cornerRadius: 26))
      }
    }
    .accessibilityElement(children: .ignore).accessibilityLabel(pictures.joined(separator: " "))
    .accessibilityIdentifier("pictures")
  }

  @ViewBuilder private var choices: some View {
    switch sharing.stage {
    case .none:
      Button(.meetShowCode) { begin { await sharing.invite() } }.buttonStyle(Pill(isFilled: true))
        .disabled(plain.isEmpty).opacity(plain.isEmpty ? 0.3 : 1)
    case .checking:
      Button(isWelcoming ? .meetConnect : .meetSameConnect) { connect() }.buttonStyle(
        Pill(isFilled: true))
      Button(isWelcoming ? .actionCancel : .keptNo) {
        isWelcoming = false; Task { await sharing.refuse() }
      }.frame(minHeight: 44)
    case .invited:
      Button(.meetConnect) { connect() }.buttonStyle(Pill(isFilled: true))
        .disabled(plain.isEmpty).opacity(plain.isEmpty ? 0.3 : 1)
      Button(.actionCancel) { leave() }.frame(minHeight: 44)
    case .waiting: Button(.actionCancel) { leave() }.frame(minHeight: 44)
    case .connected:
      Button(.meetChoose) {
        sharing.seen(); dismiss(); done()
      }.buttonStyle(Pill(isFilled: true))
      Button(.actionLater) { leave() }.frame(minHeight: 44)
    case .failed:
      Button(.meetAgain) { Task { await sharing.refuse() } }.buttonStyle(Pill(isFilled: true))
    case .showing, .reading: EmptyView()
    }
  }
  private func begin(_ go: @escaping () async -> Void) {
    sharing.myName = plain; isTyping = false; Task { await go() }
  }

  private struct Code: View {
    let link: URL
    var body: some View {
      if let image {
        Image(uiImage: image).interpolation(.none).resizable().scaledToFit().accessibilityLabel(
          .meetCode
        ).accessibilityIdentifier("code").accessibilityValue(Self.told(link))
      }
    }
    private var image: UIImage? {
      let filter = CIFilter.qrCodeGenerator()
      filter.message = Data(link.absoluteString.utf8)
      filter.correctionLevel = "M"
      return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }.map {
        UIImage(cgImage: $0)
      }
    }
    /// The tests on two simulators have no camera to read it with.
    private static func told(_ link: URL) -> String {
      #if DEBUG
        link.absoluteString
      #else
        ""
      #endif
    }
  }
}

/// Those the person is connected with, and what is shared with each.
struct PeopleView: View {
  let sharing = Sharing.shared
  @State private var isMeeting = false
  @State private var parting: Companion?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(.peopleTitle).font(.system(size: 30, weight: .bold)).padding(.top, 30)
        if sharing.people.isEmpty {
          Text(.peopleEmpty).foregroundStyle(.secondary)
        }
        ForEach(sharing.people) { companion in
          let used = sharing.things(with: companion, .edit),
            shown = sharing.things(with: companion, .view)
          VStack(alignment: .leading, spacing: 8) {
            Text(companion.name).font(.title2.bold())
            Text(
              used.isEmpty && shown.isEmpty
                ? String(localized: .peopleSeesNothing)
                : [
                  used.isEmpty
                    ? nil : String(localized: .peopleSees(used.formatted(.list(type: .and)))),
                  shown.isEmpty
                    ? nil : String(localized: .peopleShows(shown.formatted(.list(type: .and)))),
                ].compactMap(\.self).joined(separator: "\n")
            ).font(.subheadline).foregroundStyle(.secondary)
            Button(.peoplePart, role: .destructive) { parting = companion }.font(.subheadline)
              .frame(
                minHeight: 44)
          }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(
            Color.surface, in: .rect(cornerRadius: 26))
        }
        if !sharing.agents.isEmpty { Text(.peopleAgents).font(.title2.bold()).padding(.top, 12) }
        ForEach(sharing.agents) { companion in
          VStack(alignment: .leading, spacing: 10) {
            Text(companion.name).font(.title2.bold())
            Text(ShareView.about(companion)).font(.subheadline).foregroundStyle(.secondary)
            Shown(
              chosen: Binding {
                Set(sharing.projects(with: companion).map(\.id))
              } set: { new in
                for project in Projects.shared.all {
                  let isShown = sharing.agents(of: project.id).contains { $0.id == companion.id }
                  if new.contains(project.id), !isShown {
                    sharing.share(project, with: companion)
                  } else if !new.contains(project.id), isShown {
                    sharing.stop(project.id, with: companion.id)
                  }
                }
              }, agent: companion.id
            ) { Projects.shared.put($0) }
            Button(.peoplePart, role: .destructive) { parting = companion }.font(.subheadline)
              .frame(
                minHeight: 44)
          }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(
            Color.surface, in: .rect(cornerRadius: 26))
        }
        if sharing.isOffline {
          Text(.peopleOffline).font(.footnote).foregroundStyle(.secondary)
        }
        if sharing.unread > 0 {
          Text(.peopleUnread(sharing.unread)).font(.footnote)
            .foregroundStyle(.secondary)
        }
        Button(.meetStart, systemImage: "qrcode") { isMeeting = true }.buttonStyle(
          Pill(isFilled: true))
        Text(
          [
            String(localized: .peopleSealed),
            sharing.agents.isEmpty
              ? nil : String(localized: .peopleSealedAgents),
          ].compactMap(\.self).joined(separator: "\n")
        ).font(.footnote).foregroundStyle(.secondary)
      }.padding(26)
    }
    .foregroundStyle(.ink).tint(.ink).background(.ground)
    .sheet(isPresented: $isMeeting) { MeetView {} }
    .confirmationDialog(
      .peoplePartAsk(parting?.name ?? ""),
      isPresented: Binding {
        parting != nil
      } set: {
        if !$0 { parting = nil }
      }, titleVisibility: .visible, presenting: parting
    ) { companion in
      Button(.peoplePart, role: .destructive) { sharing.part(from: companion) }
    } message: { companion in
      Text(
        companion.agent == nil
          ? String(localized: .peoplePartNotePeople) : String(localized: .peoplePartAgent))
    }
  }
}
