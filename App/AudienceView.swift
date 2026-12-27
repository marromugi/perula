import Kept
import SwiftUI

extension Sharing {
  /// Who sees it, in a few words, and what they may do.
  func said(_ id: UUID) -> (title: String, note: String) {
    let wish = wish(id), editor = person(of: id)?.name
    switch wish.range {
    case .nobody:
      return (String(localized: .audiencePrivate), String(localized: .audienceTilePrivate))
    case .some:
      return (
        String(localized: .audienceTileSome(names(Array(wish.people.keys)))),
        editor.map { String(localized: .audienceTileEdit($0)) }
          ?? String(localized: .audienceTileView)
      )
    case .everyone:
      let without = names(Array(wish.leftOut))
      return (
        without.isEmpty
          ? String(localized: .audienceEveryone) : String(localized: .audienceTileBut(without)),
        editor.map { String(localized: .audienceTileEditEveryone($0)) }
          ?? String(localized: .audienceTileViewEveryone)
      )
    }
  }
}

/// Chooses who sees a project or a notebook, what each of them may do, and from when.
struct ShareView: View {
  let thing: Sharing.Thing
  let meet: () -> Void
  /// Told what was done, and how to take it back.
  let done: (String, @escaping () -> Void) -> Void
  let sharing = Sharing.shared
  @State private var wish = Wish()
  @State private var isStopping = false
  /// Stays while the sheet is open, though the last agent is turned off in it.
  @State private var isForAgents = false
  @Environment(\.dismiss) private var dismiss
  private var isTheirs: Bool { sharing.isTheirs(thing.id) }
  private var hasReceipts: Bool { Notebooks.shared.book(thing.id)?.isMoney ?? false }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          if isForAgents {
            forAgents
          } else if isTheirs, let name = sharing.person(of: thing.id)?.name {
            head(String(localized: .shareWith(name)), String(localized: .shareWithNote(name)))
            let others = sharing.audience(thing.id)
            if !others.isEmpty {
              Text(.seenViewers(others.formatted(.list(type: .and)))).font(.subheadline)
            }
            Button(.shareStop, role: .destructive) { isStopping = true }.frame(minHeight: 44)
          } else {
            head(String(localized: .audienceTitle(thing.name)), nil)
            ranges
            if sharing.people.isEmpty {
              Text(.audienceEmpty).foregroundStyle(.secondary).lineSpacing(3)
            } else if wish.range != .nobody {
              Text(hasReceipts ? .audienceNoteBook : .audienceNote).font(.footnote)
                .foregroundStyle(.secondary).lineSpacing(3)
            }
          }
        }.padding(26).frame(maxWidth: .infinity, alignment: .leading)
      }
      .safeAreaInset(edge: .bottom) {
        if !isForAgents, !isTheirs { bottom }
      }
      .background(.ground)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionClose) { dismiss() } }
      }
    }
    .foregroundStyle(.ink).tint(.ink).presentationBackground(.ground)
    .onAppear {
      isForAgents = !sharing.agents(of: thing.id).isEmpty
      wish = sharing.wish(thing.id)
    }
    .confirmationDialog(.shareStopAsk, isPresented: $isStopping, titleVisibility: .visible) {
      Button(.shareStop, role: .destructive) {
        sharing.stop(thing.id); dismiss()
      }
    } message: {
      Text(.peoplePartNote)
    }
  }

  // MARK: People

  private var ranges: some View {
    VStack(spacing: 9) {
      range(.nobody, .audiencePrivate, .audiencePrivateNote)
      range(.some, .audienceSome, .audienceSomeNote)
      range(.everyone, .audienceEveryone, .audienceEveryoneNote(n: sharing.people.count))
    }
  }
  private func range(
    _ range: Wish.Range, _ name: LocalizedStringResource, _ note: LocalizedStringResource
  ) -> some View {
    let isOn = wish.range == range
    return VStack(spacing: 0) {
      Button {
        withAnimation(.smooth) { wish.range = range }
      } label: {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline)
            Text(note).font(.footnote).foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
          mark(isOn)
        }.padding(.horizontal, 18).padding(.vertical, 12).frame(minHeight: 64).contentShape(.rect)
      }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
      if isOn, range != .nobody {
        ForEach(sharing.people) { person($0) }.padding(.leading, 18).padding(.trailing, 10)
      }
    }
    .padding(.bottom, isOn && range != .nobody ? 8 : 0)
    .background(Color.surface, in: .rect(cornerRadius: 22)).overlay {
      RoundedRectangle(cornerRadius: 22).stroke(.ink.opacity(isOn ? 1 : 0), lineWidth: 1.5)
    }
    .disabled(range != .nobody && sharing.people.isEmpty)
    .opacity(range != .nobody && sharing.people.isEmpty ? 0.4 : 1)
  }
  private func mark(_ isOn: Bool) -> some View {
    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title2)
      .accessibilityHidden(true)
  }
  private func person(_ one: Companion) -> some View {
    let may = wish.access(one.id)
    return VStack(spacing: 0) {
      Divider()
      // Large letters leave no room beside the name.
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          chosen(one, may); Spacer(minLength: 0); choice(one, may)
        }
        VStack(alignment: .leading, spacing: 0) {
          chosen(one, may); choice(one, may)
        }
      }.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }
  }
  private func chosen(_ one: Companion, _ may: Access?) -> some View {
    Button {
      withAnimation(.smooth) { wish.set(one.id, may == nil ? .view : nil) }
    } label: {
      HStack(spacing: 12) {
        mark(may != nil)
        Text(one.name).font(.body.weight(.semibold))
      }.frame(minHeight: 48).contentShape(.rect)
    }.buttonStyle(.plain).accessibilityAddTraits(may == nil ? [] : .isSelected)
  }
  @ViewBuilder private func choice(_ one: Companion, _ may: Access?) -> some View {
    if let may {
      Picker(
        one.name,
        selection: Binding {
          may
        } set: { new in
          withAnimation(.smooth) { wish.set(one.id, new) }
        }
      ) {
        Text(.audienceView).tag(Access.view)
        Text(.audienceEdit).tag(Access.edit)
      }.pickerStyle(.segmented).fixedSize().accessibilityIdentifier("access \(one.name)")
    }
  }

  // MARK: What it comes to

  @ViewBuilder private var bottom: some View {
    let saved = sharing.wish(thing.id)
    VStack(alignment: .leading, spacing: 10) {
      if sharing.people.isEmpty, saved.range == .nobody {
        Button(.audienceConnect) {
          dismiss(); meet()
        }.buttonStyle(Pill(isFilled: true))
      } else {
        if wish.range != .nobody {
          Picker(String(localized: .audienceAll), selection: $wish.isAll) {
            Text(.audienceFromNow).tag(false)
            Text(.audienceAll).tag(true)
          }.pickerStyle(.segmented).labelsHidden()
        }
        VStack(alignment: .leading, spacing: 3) {
          ForEach(summary(saved), id: \.self) { Text($0) }
        }.font(.subheadline).fixedSize(horizontal: false, vertical: true)
        Button(
          wish.range == .nobody
            ? .audienceStop : saved.range == .nobody ? .audienceDo : .audienceChange
        ) {
          publish()
        }.buttonStyle(Pill(isFilled: true)).disabled(isNobodyChosen).opacity(
          isNobodyChosen ? 0.3 : 1)
      }
    }.padding(.horizontal, 26).padding(.vertical, 10).background(.ground)
  }
  private var seeing: [Companion] { sharing.people.filter { wish.access($0.id) != nil } }
  /// Everyone may come to nobody yet, and still be for those who come later.
  private var isNobodyChosen: Bool { wish.range == .some && seeing.isEmpty }
  private func summary(_ saved: Wish) -> [String] {
    guard wish.range != .nobody else {
      return [String(localized: .audienceSumPrivate)] + lost(saved)
    }
    guard !seeing.isEmpty else {
      return [String(localized: .audienceSumPick)] + lost(saved)
    }
    let names = seeing.map(\.name).formatted(.list(type: .and))
    let without = sharing.people.filter { wish.access($0.id) == nil }.map(\.name).formatted(
      .list(type: .and))
    let who =
      wish.range == .some || seeing.count == 1
      ? names
      : without.isEmpty
        ? String(localized: .audienceWhoAll(seeing.count))
        : String(localized: .audienceWhoBut(without, seeing.count))
    let editor = seeing.first { wish.access($0.id) == .edit }?.name
    let lower = seeing.filter { saved.access($0.id) == .edit && wish.access($0.id) == .view }
    return [
      wish.isAll
        ? String(localized: .audienceSumAll(n: sharing.count(thing), who))
        : String(localized: .audienceSumFromNow(who)),
      editor.map { String(localized: .audienceSumEdit($0)) },
    ].compactMap(\.self) + lost(saved)
      + lower.map { String(localized: .audienceSumLower($0.name)) }
  }
  private func lost(_ saved: Wish) -> [String] {
    let lost = sharing.people.filter { saved.access($0.id) != nil && wish.access($0.id) == nil }
    let viewers = lost.filter { saved.access($0.id) == .view }.map(\.name)
    return
      (viewers.isEmpty
      ? [] : [String(localized: .audienceSumLost(viewers.formatted(.list(type: .and))))])
      + lost.filter { saved.access($0.id) == .edit }.map {
        String(localized: .audienceSumLostEditor($0.name))
      }
  }
  private func publish() {
    guard let back = sharing.publish(thing, to: wish) else { return }
    done(
      wish.range == .nobody
        ? String(localized: .audienceDonePrivate) : String(localized: .audienceDone), back)
    dismiss()
  }

  // MARK: Agents

  @ViewBuilder private var forAgents: some View {
    head(String(localized: .shareAgent), String(localized: .shareAgentNote))
    VStack(spacing: 4) {
      ForEach(sharing.agents) { agent in
        Toggle(
          isOn: Binding {
            sharing.agents(of: thing.id).contains { $0.id == agent.id }
          } set: {
            if !$0 {
              sharing.stop(thing.id, with: agent.id)
            } else if let project = Projects.shared.project(thing.id) {
              sharing.share(project, with: agent)
            }
          }
        ) {
          VStack(alignment: .leading, spacing: 2) {
            Text(agent.name).font(.headline);
            Text(Self.about(agent)).font(.footnote).foregroundStyle(.secondary)
          }
        }.tint(.green).frame(minHeight: 52)
      }
    }
  }
  /// With the time it was let in, which tells two of the same name apart.
  static func about(_ agent: Companion) -> String {
    [
      agent.agent?.canWrite == true
        ? String(localized: .agentAboutWrites) : String(localized: .agentAboutReads),
      String(localized: .agentAboutSince(KeptItem.say(agent.at, true))),
    ].joined(separator: "\n")
  }
  private func head(_ title: String, _ note: String?) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.system(size: 30, weight: .bold))
      if let note { Text(note).foregroundStyle(.secondary).lineSpacing(3) }
    }
  }
}

/// Says what someone new will see at once, before the two are connected.
struct WelcomeView: View {
  let name: String
  @Binding var off: Set<UUID>
  let sharing = Sharing.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(.meetShows(name)).font(.system(size: 32, weight: .bold))
      Text(.meetShowsNote(name)).foregroundStyle(.secondary).lineSpacing(3)
    }
    VStack(spacing: 9) {
      ForEach(sharing.forEveryone) { thing in
        Toggle(
          isOn: Binding {
            !off.contains(thing.id)
          } set: {
            if $0 { off.remove(thing.id) } else { off.insert(thing.id) }
          }
        ) {
          VStack(alignment: .leading, spacing: 2) {
            Text(thing.name).font(.headline)
            Text(
              off.contains(thing.id)
                ? .meetShowsOff(name)
                : thing.isBook
                  ? .meetShowsBook(n: sharing.count(thing, forSomeoneNew: true))
                  : .meetShowsProject(n: sharing.count(thing, forSomeoneNew: true))
            ).font(.footnote).foregroundStyle(.secondary)
          }
        }.tint(.green).padding(.horizontal, 18).padding(.vertical, 12).background(
          Color.surface, in: .rect(cornerRadius: 22))
      }
    }
    Text(.meetShowsOnly).font(.subheadline).foregroundStyle(.secondary)
    let count = sharing.forEveryone.count { !off.contains($0.id) }
    Text(count == 0 ? .meetShowsNone(name) : .meetShowsCount(n: count, name)).font(.subheadline)
  }
}

/// Who else sees one thing, and the way to keep it to oneself. Nothing where nobody else sees any of it. What someone
/// else put in stays with both.
struct SeenBy: View {
  let thing: UUID
  /// The project or the notebook, which says who sees it.
  let whole: UUID?
  /// What the person chose, until it is kept with the rest.
  @Binding var isOnlyMine: Bool?
  /// A plan or a to-do, and the thing it is for.
  var plan: (isOne: Bool, kept: UUID?) = (false, nil)
  let sharing = Sharing.shared

  var body: some View {
    if let whole, let who = sharing.partner(of: whole),
      !plan.isOne || sharing.isSeenByPeople(whole)
    {
      let isHidden = isOnlyMine ?? sharing.isHidden(thing, in: whole)
      VStack(alignment: .leading, spacing: 6) {
        if let giver = sharing.giver(of: thing, in: whole) {
          Text(.deedBy(giver)).font(.subheadline)
        } else {
          Toggle(
            .tileOnlyYou,
            isOn: Binding {
              isHidden
            } set: {
              isOnlyMine = $0
            }
          )
          .font(.subheadline).tint(.green)
        }
        Text(said(whole, who, isHidden)).font(.footnote).foregroundStyle(.secondary)
        Divider()
      }
    }
  }
  private func said(_ whole: UUID, _ who: String, _ isHidden: Bool) -> String {
    if isHidden { return sharing.late(thing, in: whole) ?? String(localized: .entryOnlyYou) }
    guard plan.isOne else {
      return String(localized: .tileSeenToo(sharing.seers(of: thing, in: whole) ?? who))
    }
    // Shown again and not kept yet, it is still counted as hidden.
    let isShownAgain = isOnlyMine == false && sharing.isHidden(thing, in: whole)
    let seers = sharing.seers(
      ofPlan: isShownAgain ? plan.kept ?? thing : thing, for: plan.kept, in: whole)
    return seers.map { String(localized: .tileSeenToo($0)) }
      ?? String(localized: isShownAgain ? .tileSeenToo(who) : .entryOnlyYou)
  }
  /// Kept with the thing itself, in one go, so that it is never told of in between.
  static func keep(_ isOnlyMine: Bool?, _ thing: UUID, in whole: UUID?) {
    guard let whole, let isOnlyMine, isOnlyMine != Sharing.shared.isHidden(thing, in: whole) else {
      return
    }
    Sharing.shared.hide(thing, isOnlyMine, in: whole)
  }
}

/// What was just done, and the way back, where the main screen is covered.
struct Passing: View {
  let words: String
  let undo: (() -> Void)?

  var body: some View {
    HStack(spacing: 14) {
      Text(words).frame(maxWidth: .infinity, alignment: .leading)
      if let undo { Button(.handedTakeBack, action: undo) }
    }
    .font(.subheadline.weight(.semibold)).padding(.horizontal, 20).padding(.vertical, 14)
    .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous)).padding(16)
    .transition(.opacity.combined(with: .offset(y: 10)))
  }
}
