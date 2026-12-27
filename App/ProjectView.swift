import Kept
import SwiftUI

/// Its name and its day. Everything else is gathered later.
struct ProjectView: View {
  let done: (Project) -> Void
  /// As it was when this came up.
  @State private var opened: Project
  @State private var isNew: Bool
  @State private var name: String
  @State private var hasDay: Bool
  @State private var day: Date
  @State private var isDeleting = false
  @FocusState private var isTyping: Bool
  @Environment(\.dismiss) private var dismiss

  init(project: Project, done: @escaping (Project) -> Void) {
    self.done = done
    opened = project
    isNew = Projects.shared.project(project.id) == nil
    name = project.name
    hasDay = project.day != nil
    day = project.day ?? .now
  }
  /// As it is by now. None once it is gone.
  private var current: Project? { isNew ? opened : Projects.shared.project(opened.id) }
  private var plain: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 26) {
          Text(isNew ? String(localized: .projectWhat) : String(localized: .projectNameAndDay))
            .font(.system(size: 30, weight: .bold))
          TextField(.projectWedding, text: $name).font(.title2.bold()).focused($isTyping)
            .submitLabel(.done)
            .padding(.horizontal, 20).frame(height: 58).overlay {
              Capsule().stroke(.ink, lineWidth: 1.5)
            }
          if isNew, plain.isEmpty {
            HStack(spacing: 8) {
              ForEach(
                [
                  String(localized: .projectWedding), String(localized: .projectTrip),
                  String(localized: .projectMove),
                ], id: \.self
              ) { example in
                Button(example) { name = example }.font(.subheadline).padding(.horizontal, 16)
                  .frame(height: 44).background(.ink.opacity(0.08), in: .capsule)
              }
            }
          }
          Toggle(.projectHasDay, isOn: $hasDay).tint(.green)
          if hasDay {
            DatePicker(String(localized: .projectDay), selection: $day, displayedComponents: .date)
          }
          if isNew {
            Text(.projectNote).font(.subheadline).foregroundStyle(
              .secondary)
          } else {
            Button(
              (current ?? opened).isPutAway
                ? String(localized: .projectResume) : String(localized: .projectPutAway)
            ) {
              if var new = current { new.isPutAway.toggle(); Projects.shared.put(new) }
              dismiss()
            }.frame(minHeight: 44)
            Button(.actionDelete, role: .destructive) { isDeleting = true }.frame(minHeight: 44)
          }
        }.padding(26)
      }
      .safeAreaInset(edge: .bottom) {
        Button(isNew ? String(localized: .projectStart) : String(localized: .actionChange)) {
          var edited = opened
          if name != opened.name { edited.name = String(plain.prefix(30)) }
          edited.day = hasDay ? day : nil
          let new = current?.taking(edited, since: opened)
          if let new { Projects.shared.put(new) }
          dismiss()
          if isNew, let new { done(new) }
        }.buttonStyle(Pill(isFilled: true)).disabled(plain.isEmpty).opacity(plain.isEmpty ? 0.3 : 1)
          .padding(.horizontal, 26).padding(.vertical, 10)
      }
      .background(.ground)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(.actionCancel) { dismiss() } }
      }
    }
    .foregroundStyle(.ink).tint(.ink)
    .onAppear { isTyping = isNew && plain.isEmpty }
    .confirmationDialog(
      .deleteAsk((current ?? opened).name), isPresented: $isDeleting, titleVisibility: .visible
    ) {
      Button(.actionDelete, role: .destructive) {
        Projects.shared.remove(opened); dismiss()
      }
    } message: {
      Text(.projectDeleteNote)
    }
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
