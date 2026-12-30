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
  @State private var facts: [String: String] = [:]
  @State private var isOnlyMine: Bool?
  @State private var isDeleting = false
  @Environment(\.dismiss) private var dismiss
  /// As it was when this came up.
  @State private var opened: KeptItem?
  private var item: KeptItem? { Bag.shared.items.first { $0.id == id } }

  var body: some View {
    NavigationStack {
      ScrollView {
        if let item, let filed = item.filed {
          VStack(alignment: .leading, spacing: 24) {
            TextField(.fieldName, text: $name, axis: .vertical).font(.title2.bold())
            VStack(alignment: .leading, spacing: 12) {
              Text(.sortKind).font(.subheadline).foregroundStyle(.secondary)
              ScrollView(.horizontal) {
                HStack(spacing: 8) {
                  ForEach(
                    Projects.shared.kinds(filed.project).map(\.name).filter { $0 != Filed.memo },
                    id: \.self
                  ) { each in
                    Button(Filed.title(each)) { kind = each }.font(.subheadline.weight(.semibold))
                      .padding(
                        .horizontal, 16
                      ).frame(height: 44).foregroundStyle(kind == each ? .ground : .ink).background(
                        kind == each ? Color.ink : .ink.opacity(0.08), in: .capsule)
                  }
                }
              }.scrollIndicators(.hidden)
              TextField(
                .sortOtherKind,
                text: Binding {
                  Filed.title(kind)
                } set: {
                  kind = Filed.kind(titled: $0)
                }
              ).padding(.horizontal, 20).frame(height: 50).overlay {
                Capsule().stroke(.ink, lineWidth: 1.5)
              }
            }
            if kind != Filed.memo {
              ForEach(Filed.names.filter { $0 != Filed.when }, id: \.self) { each in
                VStack(alignment: .leading, spacing: 6) {
                  Text(
                    filed.facts.first { $0.name == each }.map {
                      [Filed.title(each), $0.source.words].dotted
                    }
                      ?? Filed.title(each)
                  ).font(.subheadline).foregroundStyle(.secondary)
                  TextField(
                    .fieldEmpty,
                    text: Binding {
                      facts[each] ?? ""
                    } set: {
                      facts[each] = $0
                    }, axis: .vertical
                  ).font(.headline)
                  Divider()
                }
              }
            }
            SeenBy(thing: id, whole: filed.project, isOnlyMine: $isOnlyMine)
            ForEach(Projects.shared.all.filter { $0.id != filed.project }) { other in
              // Only the person's here, it is so there too.
              let isMine = isOnlyMine ?? Sharing.shared.isHidden(id, in: filed.project)
              let seers = isMine ? nil : Sharing.shared.partner(of: other.id)
              Button(
                seers.map { String(localized: .sortMoveSeen(other.name, $0)) }
                  ?? String(localized: .sortMove(other.name))
              ) {
                Bag.shared.move(id, to: other.id, isOnlyMine: isMine); dismiss()
              }.frame(minHeight: 44)
            }
            if kind != Filed.memo {
              Button(.sortTakeOut(Projects.shared.project(filed.project)?.name ?? "")) {
                Bag.shared.take(id, outOf: filed.project); dismiss()
              }.frame(minHeight: 44)
            }
            Button(.actionDelete, role: .destructive) { isDeleting = true }.frame(minHeight: 44)
          }.padding(26)
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button(.actionEdit, action: keep).buttonStyle(Pill(isFilled: true)).disabled(
          name.isEmpty || kind.isEmpty
        ).padding(.horizontal, 26).padding(.vertical, 10)
      }
      .background(.ground)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionCancel) { dismiss() } }
      }
    }
    .foregroundStyle(.ink).tint(.ink)
    .onAppear {
      guard let item else { dismiss(); return }
      opened = item
      (name, kind) = (item.title, item.filed?.kind ?? "")
      for fact in item.filed?.facts ?? [] { facts[fact.name] = fact.text }
    }
    .confirmationDialog(.deleteAsk(name), isPresented: $isDeleting, titleVisibility: .visible) {
      Button(.actionDelete, role: .destructive) {
        if let item { Bag.shared.remove(item) }; dismiss()
      }
    }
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
