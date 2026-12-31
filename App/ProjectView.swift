import Kept
import Posters
import SwiftUI

/// What a new pocket is called, and its day if it has one. Everything else is gathered later.
struct ProjectView: View {
  let project: Project
  let done: (Project) -> Void
  @State private var name: String
  @State private var day: Date?
  @State private var isPicking = false
  @State private var dictation = Dictation()
  @FocusState private var isTyping: Bool
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dismiss) private var dismiss

  init(project: Project, done: @escaping (Project) -> Void) {
    (self.project, self.done) = (project, done)
    (name, day) = (project.name, project.day)
  }
  private var poster: Poster { .usual(project.id.uuidString) }
  private var plain: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Button(.actionCancel, systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
          .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(.circle)
          .glassEffect(.regular.interactive(), in: .circle).buttonStyle(.plain)
        VStack(alignment: .leading, spacing: 4) {
          Text(.projectWhat).font(.subheadline.weight(.semibold))
          HStack(spacing: 4) {
            TextField(
              .projectWedding, text: $name,
              prompt: Text(.projectWedding).foregroundStyle(ink.opacity(0.45))
            ).font(.largeTitle.bold()).focused($isTyping).submitLabel(.done)
            DictationButton(dictation: dictation, words: $name).font(.title3.weight(.medium))
          }
        }
        if plain.isEmpty {
          Flow(gap: 8) {
            ForEach(
              [
                String(localized: .projectWedding), String(localized: .projectTrip),
                String(localized: .projectMove),
              ], id: \.self
            ) { example in
              Button(example) { name = example }.buttonStyle(Choice(isSmall: true))
            }
          }
        }
        if let day {
          DayFigure(day: day) {
            isTyping = false
            isPicking.toggle()
          }
          if isPicking {
            VStack(alignment: .leading, spacing: 0) {
              DatePicker(
                String(localized: .projectDay),
                selection: Binding {
                  day
                } set: {
                  self.day = $0
                },
                displayedComponents: .date
              ).datePickerStyle(.graphical)
              Button(.pocketNoDay) { self.day = nil }.font(.body.weight(.semibold))
                .frame(minHeight: 44)
            }.foregroundStyle(.ink).tint(.ink).modifier(Sheeted())
          }
        } else {
          Button(.pocketAddDay, systemImage: "calendar") {
            isTyping = false
            (day, isPicking) = (Calendar.current.startOfDay(for: .now), true)
          }.buttonStyle(Choice(isSmall: true))
        }
      }.padding(26)
    }
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaInset(edge: .bottom) {
      VStack(spacing: 12) {
        Text(.projectNote).font(.subheadline).foregroundStyle(.ink)
          .frame(maxWidth: .infinity, alignment: .leading).modifier(Sheeted())
        Button(.projectStart, action: start).buttonStyle(Pill(isFilled: true))
          .disabled(plain.isEmpty).opacity(plain.isEmpty ? 0.5 : 1)
      }.padding(.horizontal, 20).padding(.vertical, 10)
    }
    .foregroundStyle(ink).tint(ink)
    .background { PosterGround(poster: poster) }
    .animation(.smooth(duration: 0.3), value: day == nil)
    .animation(.smooth(duration: 0.3), value: isPicking)
    .onAppear { isTyping = plain.isEmpty }
  }
  private var ink: Color { Color(poster.ink(isDark: scheme == .dark)) }

  private func start() {
    var new = project
    (new.name, new.day) = (String(plain.prefix(30)), day)
    Projects.shared.put(new)
    dismiss()
    done(new)
  }
}

/// Puts right what the companion read, or where it put it.
struct SortingView: View {
  let id: KeptItem.ID
  @State private var name = ""
  @State private var kind = ""
  /// What was written for a kind that is not among the choices.
  @State private var other = ""
  @State private var facts: [String: String] = [:]
  @State private var isOnlyMine: Bool?
  @State private var isDeleting = false
  /// The fact that is being changed.
  @State private var changing: String?
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dismiss) private var dismiss
  /// As it was when this came up.
  @State private var opened: KeptItem?
  private var item: KeptItem? { Bag.shared.items.first { $0.id == id } }
  private var hasChanged: Bool {
    guard let opened, let before = opened.filed else { return false }
    return name != opened.title || kind != before.kind ?? "" || isOnlyMine != nil
      || Filed.names.contains { (facts[$0] ?? "") != (before.text($0) ?? "") }
  }

  var body: some View {
    ScrollView {
      if let item, let filed = item.filed {
        let poster = Poster.calm(filed.project.uuidString)
        VStack(alignment: .leading, spacing: 12) {
          head.padding(.horizontal, 10).padding(.bottom, 8)
            .foregroundStyle(Color(poster.ink(isDark: scheme == .dark)))
          kinds(filed).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Sheeted())
          if kind != Filed.memo {
            KnownTiles(
              known: known(filed), opened: changing,
              draft: Binding {
                changing.flatMap { facts[$0] }.map { Value(text: $0, source: .said) }
              } set: {
                if let changing { facts[changing] = $0?.text }
              }, open: { changing = $0.id }, done: { changing = nil })
          }
          if Sharing.shared.partner(of: filed.project) != nil {
            SeenBy(thing: id, whole: filed.project, isOnlyMine: $isOnlyMine, isInTile: true)
              .padding(.vertical, 8).modifier(Sheeted())
          }
          ways(filed).modifier(Sheeted())
        }.padding(.horizontal, 14).padding(.vertical, 16)
      }
    }
    .animation(.smooth(duration: 0.3), value: changing)
    .animation(.smooth(duration: 0.3), value: hasChanged)
    .scrollDismissesKeyboard(.immediately)
    .foregroundStyle(.ink).tint(.ink)
    .background {
      if let filed = item?.filed { PosterGround(poster: .calm(filed.project.uuidString)) }
    }
    .presentationBackground(.ground)
    .onAppear {
      guard let item else { dismiss(); return }
      opened = item
      (name, kind) = (item.title, item.filed?.kind ?? "")
      if let filed = item.filed, !choices(filed).contains(kind) { other = Filed.title(kind) }
      for fact in item.filed?.facts ?? [] { facts[fact.name] = fact.text }
    }
    .modifier(DeleteAsk(item: item, title: name, isAsking: $isDeleting) { dismiss() })
  }

  private var head: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 8) {
        Button(.actionCancel, systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
          .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(.circle)
          .glassEffect(.regular.interactive(), in: .circle)
        Spacer()
        if hasChanged {
          let isWanting = name.isEmpty || kind.isEmpty
          Button(.handedKeep, action: keep).font(.body.weight(.semibold))
            .padding(.horizontal, 18).frame(minHeight: 44).contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .disabled(isWanting).opacity(isWanting ? 0.5 : 1)
        }
      }.buttonStyle(.plain)
      TextField(.fieldName, text: $name, axis: .vertical).font(.title.bold())
    }
  }
  private func kinds(_ filed: Filed) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(.sortKind).font(.footnote).foregroundStyle(.secondary)
      Flow(gap: 8) {
        ForEach(choices(filed), id: \.self) { each in
          Button(Filed.title(each)) { (kind, other) = (each, "") }
            .buttonStyle(Choice(isFilled: kind == each, isSmall: true))
            .accessibilityAddTraits(kind == each ? .isSelected : [])
        }
      }
      HStack(spacing: 8) {
        TextField(
          .sortOtherKind,
          text: Binding {
            other
          } set: {
            other = $0
            kind = $0.isEmpty ? opened?.filed?.kind ?? "" : Filed.kind(titled: $0)
          }
        ).font(.headline).frame(minHeight: 44)
        SignMark(sign: .sort)
      }
    }
  }
  private func choices(_ filed: Filed) -> [String] {
    Projects.shared.kinds(filed.project).map(\.name).filter { $0 != Filed.memo }
  }
  /// The day is decided as a plan, not here.
  private func known(_ filed: Filed) -> [Known] {
    Filed.names.filter { $0 != Filed.when }.map { each in
      let fact = filed.facts.first { $0.name == each }
      let text = facts[each] ?? ""
      let isSame = text == fact?.text
      return Known(
        id: each, name: Filed.title(each), text: text.isEmpty ? nil : text,
        sign: .init(fact: each), isGuessed: isSame && fact?.source == .guessed,
        source: isSame ? fact?.source.words : nil,
        field: Field(name: Filed.title(each), type: .text))
    }
  }
  private func ways(_ filed: Filed) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Projects.shared.all.filter { $0.id != filed.project }) { other in
        // Only the person's here, it is so there too.
        let isMine = isOnlyMine ?? Sharing.shared.isHidden(id, in: filed.project)
        let seers = isMine ? nil : Sharing.shared.partner(of: other.id)
        way(
          seers.map { String(localized: .sortMoveSeen(other.name, $0)) }
            ?? String(localized: .sortMove(other.name)), "folder"
        ) {
          Bag.shared.move(id, to: other.id, isOnlyMine: isMine); dismiss()
        }
      }
      if kind != Filed.memo {
        way(
          String(localized: .sortTakeOut(Projects.shared.project(filed.project)?.name ?? "")),
          "tray.and.arrow.up"
        ) {
          Bag.shared.take(id, outOf: filed.project); dismiss()
        }
      }
      way(String(localized: .actionDelete), "trash") { isDeleting = true }.foregroundStyle(.red)
    }
  }
  private func way(_ title: String, _ symbol: String, _ press: @escaping () -> Void) -> some View {
    Button(action: press) {
      HStack(spacing: 8) {
        Text(title).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
        Spacer(minLength: 0)
        Image(systemName: symbol).font(.title3).opacity(0.62).frame(minWidth: 26)
          .accessibilityHidden(true)
      }.frame(minHeight: 52).contentShape(.rect)
    }.buttonStyle(.plain)
  }

  /// Only what was changed becomes the person's word.
  private func keep() {
    guard let item, var filed = item.filed, let opened, let before = opened.filed else {
      dismiss(); return
    }
    let kind =
      kind == before.kind
      ? kind
      : Filed.kind(titled: String(kind.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20)))
    filed.take(kind: kind, facts: facts, since: before)
    SeenBy.keep(isOnlyMine, id, in: filed.project)
    Bag.shared.set(id, name: name == opened.title ? item.title : name, filed)
    dismiss()
  }
}
