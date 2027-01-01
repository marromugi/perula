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
            people
            if sharing.wish(thing.id).range == .everyone { later }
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

  private var people: some View {
    VStack(spacing: 8) {
      ForEach(sharing.people) { person($0) }
    }
  }
  private func person(_ one: Companion) -> some View {
    // Large letters leave no room beside the name.
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        called(one); Spacer(minLength: 0); choice(one)
      }
      VStack(alignment: .leading, spacing: 8) {
        called(one); choice(one)
      }
    }.frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
  }
  private func called(_ one: Companion) -> some View {
    HStack(spacing: 12) {
      Initial(name: one.name, size: 28)
      Text(one.name).font(.body.weight(.semibold))
    }
  }
  private func choice(_ one: Companion) -> some View {
    Picker(
      one.name,
      selection: Binding<Access?> {
        wish.access(one.id)
      } set: { new in
        withAnimation(.smooth) { wish.allow(one.id, new) }
      }
    ) {
      Text(.audienceNot).tag(Access?.none)
      Text(.audienceView).tag(Access?.some(.view))
      Text(.audienceEdit).tag(Access?.some(.edit))
    }.pickerStyle(.segmented).fixedSize().accessibilityIdentifier("access \(one.name)")
  }
  /// Only for what was made so before: nothing is shown anew to those who are not known yet.
  private var later: some View {
    Toggle(
      .audienceLater,
      isOn: Binding {
        wish.range == .everyone
      } set: { isOn in
        withAnimation(.smooth) { wish.isForLater(isOn, knowing: sharing.people.map(\.id)) }
      }
    ).tint(.green).frame(minHeight: 48)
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
            Text(.audienceAll).tag(true)
            Text(.audienceFromNow).tag(false)
          }.pickerStyle(.segmented).labelsHidden()
        }
        VStack(alignment: .leading, spacing: 3) {
          ForEach(summary(saved), id: \.self) { Text($0) }
        }.font(.subheadline).fixedSize(horizontal: false, vertical: true)
        Button(.audienceDecide) { publish() }.buttonStyle(Pill(isFilled: true))
          .disabled(wish == saved).opacity(wish == saved ? 0.3 : 1)
      }
    }.padding(.horizontal, 26).padding(.vertical, 10).background(.ground)
  }
  private var seeing: [Companion] { sharing.people.filter { wish.access($0.id) != nil } }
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
  /// Among other lines of a card, and so without one of its own.
  var isInCard = false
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
        Text(said(whole, who, isHidden)).font(.footnote).foregroundStyle(.quiet)
      }.padding(.vertical, isInCard ? 0 : 8).modifier(Sheeted(isOn: !isInCard))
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

/// Who sees the article and the facts of the person's own on something. What was there before others could see any of
/// it is shown to them only once the person says so.
struct OwnWordsSeen: View {
  let item: KeptItem
  let hasPictures: Bool
  private let sharing = Sharing.shared

  var body: some View {
    let own = Articles.shared.words(on: item)
    if let home = item.filed?.project, sharing.isSeen(home), hasPictures || !own.words.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        if let who = sharing.seesOwnWords(item) {
          if sharing.holdsBack(item) {
            Text(.articleHeldBack(who))
            Button(.articleShowHeldBack(who)) { sharing.showHeldBack(item) }
              .font(.subheadline.weight(.semibold)).foregroundStyle(.ink).frame(minHeight: 44)
          } else {
            Text(.tileSeenToo(who))
          }
          if hasPictures { Text(.articlePicturesStay(who)) }
          if let others = sharing.seesLess(item) { Text(.articleNotSeen(others)) }
        } else {
          Text(.articleOnlyMine)
        }
      }.font(.footnote).foregroundStyle(.secondary)
    }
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
