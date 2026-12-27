import Kept
import SwiftUI
import Together

/// An outside agent asks to come in, and the person chooses what it sees.
struct AgentView: View {
  let code: AgentCode
  let sharing = Sharing.shared
  private enum Step: Equatable {
    case looking, asking(Sharing.Caller), letIn(String), failed(String)
  }
  @State private var step = Step.looking
  @State private var chosen: Set<Project.ID> = []
  /// Made on this screen, and kept only once the agent is let in.
  @State private var drafts: [Project] = []
  @State private var canWrite = false
  @State private var isBusy = false
  @State private var trouble: String?
  @Environment(\.dismiss) private var dismiss
  private var isAsking: Bool { if case .asking = step { true } else { false } }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          switch step {
          case .looking:
            ProgressView(String(localized: .agentReading)).frame(
              maxWidth: .infinity, minHeight: 200)
          case .asking(let caller): ask(caller)
          case .letIn(let name):
            Sticker(sign: .met, size: 170).padding(.leading, -8)
            head(
              String(localized: .agentConnected(name)), String(localized: .agentConnectedNote))
          case .failed(let words): head(String(localized: .agentFailed), words)
          }
        }.padding(26).frame(maxWidth: .infinity, alignment: .leading)
      }
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 10) {
          if let trouble { Text(trouble).font(.footnote).foregroundStyle(.secondary) }
          switch step {
          case .asking(let caller):
            Button(chosen.isEmpty ? String(localized: .agentChoose) : String(localized: .agentShow))
            { letIn(caller) }.buttonStyle(
              Pill(isFilled: !chosen.isEmpty)
            ).disabled(chosen.isEmpty || isBusy).opacity(isBusy ? 0.3 : 1)
          case .letIn, .failed: Button(.actionClose) { dismiss() }.buttonStyle(Pill(isFilled: true))
          case .looking: EmptyView()
          }
        }.padding(.horizontal, 26).padding(.vertical, 10).background(.ground)
      }
      .background(.ground)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          if step == .looking || isAsking { Button(.actionCancel) { dismiss() } }
        }
      }
    }
    .foregroundStyle(.ink).tint(.ink)
    .task {
      do throws(Link.Failure) { step = .asking(try await sharing.caller(code)) } catch {
        let words =
          switch error {
          case .offline: String(localized: .agentOffline)
          case .refused(401): String(localized: .agentNeedsSignIn)
          case .refused: String(localized: .agentCodeUsed)
          }
        step = .failed(words)
      }
    }
  }

  @ViewBuilder private func ask(_ caller: Sharing.Caller) -> some View {
    let name = Self.short(caller.name)
    head(
      String(localized: .agentAsk(name)),
      caller.isLocal
        ? String(localized: .agentFromComputer)
        : caller.isVerified
          ? String(localized: .agentFromHost(caller.host))
          : String(localized: .agentFromUnverified(caller.host))
    )
    Shown(chosen: $chosen, agent: nil, drafts: drafts) { drafts.append($0) }
    VStack(alignment: .leading, spacing: 4) {
      Toggle(.agentCanWrite, isOn: $canWrite).font(.headline).tint(.green).frame(minHeight: 44)
      Text(.agentCanWriteNote).font(.footnote).foregroundStyle(.secondary)
    }
    Text(
      .agentSees(name)
    ).font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
  }
  private func head(_ title: String, _ note: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.system(size: 30, weight: .bold));
      Text(note).foregroundStyle(.secondary).lineSpacing(3)
    }
  }
  /// Without what a program adds after its name, such as the server's own name.
  private static func short(_ name: String) -> String {
    String(name.prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces).prefix(24))
  }

  private func letIn(_ caller: Sharing.Caller) {
    isBusy = true
    trouble = nil
    let made = drafts.filter { chosen.contains($0.id) }
    made.forEach(Projects.shared.put)
    Task {
      do throws(Link.Failure) {
        try await sharing.letIn(
          code, as: Self.short(caller.name), Projects.shared.all.filter { chosen.contains($0.id) },
          canWrite: canWrite)
        withAnimation(.smooth) { step = .letIn(Self.short(caller.name)) }
      } catch {
        if case .offline = error {
          trouble = String(localized: .agentTryAgain)
        } else {
          made.forEach(Projects.shared.remove); step = .failed(String(localized: .agentTimedOut))
        }
      }
      isBusy = false
    }
  }
}

/// The projects an agent can be shown, and a new one made on the spot. Those that people see too can't be, and say who.
struct Shown: View {
  @Binding var chosen: Set<Project.ID>
  let agent: Companion.ID?
  /// Made here and not kept yet.
  var drafts: [Project] = []
  let make: (Project) -> Void
  @State private var name = ""
  @State private var isNaming = false
  @State private var trouble: String?
  @FocusState private var isWriting: Bool
  private var all: [Project] {
    drafts + Projects.shared.all.filter { one in !drafts.contains { $0.id == one.id } }
  }
  private func isFree(_ project: Project) -> Bool { Sharing.shared.isFree(project.id) }
  private func others(_ project: Project) -> [String] {
    Sharing.shared.agents(of: project.id).filter { $0.id != agent }.map(\.name)
  }

  var body: some View {
    let free = all.filter(isFree), taken = all.filter { !isFree($0) }
    VStack(alignment: .leading, spacing: 8) {
      ForEach(free) { project in
        let isOn = chosen.contains(project.id)
        Button {
          if isOn { chosen.remove(project.id) } else { chosen.insert(project.id) }
        } label: {
          row(
            project.name,
            [
              String(localized: .countItems(Projects.shared.items(project.id).count)),
              others(project).isEmpty
                ? nil
                : String(localized: .agentAlsoShown(others(project).formatted(.list(type: .and)))),
            ].dotted,
            isOn ? "checkmark.circle.fill" : "circle"
          ).overlay {
            RoundedRectangle(cornerRadius: 20).stroke(.ink.opacity(isOn ? 1 : 0.15), lineWidth: 1.5)
          }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
      }
      if isNaming {
        HStack {
          TextField(.agentNewExample, text: $name).font(.headline).focused($isWriting).submitLabel(
            .done
          ).onSubmit(add).task { isWriting = true }
          Button(.agentNewMake, action: add).font(.headline).frame(minWidth: 44, minHeight: 44)
            .disabled(
              trimmed.isEmpty)
        }.padding(.horizontal, 18).padding(.vertical, 6).overlay {
          RoundedRectangle(cornerRadius: 20).stroke(.ink.opacity(0.4), lineWidth: 1.5)
        }
        if let trouble { Text(trouble).font(.footnote).foregroundStyle(.secondary) }
      } else {
        Button {
          isNaming = true
        } label: {
          row(String(localized: .agentNew), String(localized: .agentNewNote), "plus").overlay {
            RoundedRectangle(cornerRadius: 20).stroke(
              .ink.opacity(0.3), style: .init(lineWidth: 1.5, dash: [5, 5]))
          }.contentShape(.rect)
        }.buttonStyle(.plain)
      }
      ForEach(taken) { project in
        row(
          project.name,
          Sharing.shared.person(of: project.id).map { String(localized: .agentSharedWith($0.name)) }
            ?? Sharing.shared.said(project.id).title, "lock"
        )
        .foregroundStyle(.secondary).accessibilityElement(children: .combine)
      }
      if free.contains(where: { chosen.contains($0.id) && !others($0).isEmpty }) {
        Text(.agentEachOther).font(.footnote).foregroundStyle(.secondary)
      }
      if !taken.isEmpty {
        Text(.agentNotShared).font(.footnote).foregroundStyle(.secondary)
      }
    }
  }
  private func row(_ name: String, _ note: String, _ sign: String) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.headline); Text(note).font(.footnote).foregroundStyle(.secondary)
      }; Spacer(); Image(systemName: sign).font(.title3)
    }.padding(.horizontal, 18).padding(.vertical, 12)
  }
  private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private func add() {
    guard !trimmed.isEmpty else { return }
    if let same = all.first(where: { $0.name == trimmed }) {
      guard isFree(same) else { trouble = String(localized: .agentSameName); return }
      chosen.insert(same.id)
    } else {
      let project = Project(name: String(trimmed.prefix(40)))
      make(project)
      chosen.insert(project.id)
    }
    (name, isNaming, trouble) = ("", false, nil)
  }
}
