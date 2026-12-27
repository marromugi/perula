import Assistant
import Kept
import SwiftUI

/// What came of a request in words: something to keep, an answer, or a question back.
struct HandedView: View {
  private enum Step: Equatable {
    case asking([Sending.Kind]), reading, deciding, changing, kept, open, said(isQuestion: Bool),
      stuck(String)
  }
  @State var request: String
  let close: () -> Void
  @Environment(\.split) private var split
  @State private var books = Notebooks.shared
  @State private var step = Step.reading
  @State private var book: Notebook?
  @State private var isNew = false
  @State private var entry: Entry?
  @State private var isOnlyMine: Bool?
  @State private var words = ""
  @State private var reply = ""
  @State private var opened: Notebook?
  /// Counts the times it was asked, so that asking again starts over.
  @State private var asked = 0

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) { content }.padding(26).animation(
        .smooth, value: step)
    }
    .safeAreaInset(edge: .bottom) {
      buttons.padding(.horizontal, 26).padding(.vertical, 10).background(.ground)
    }
    .foregroundStyle(.ink).background(.ground)
    .task(id: asked) { await go() }
    .sheet(
      isPresented: Binding {
        if case .asking = step { true } else { false }
      } set: { _ in
      }
    ) {
      if case .asking(let kinds) = step {
        SendingConsent(kinds: kinds) {
          if $0 {
            step = .reading; asked += 1
          } else {
            step = .stuck(String(localized: .handedNotSent))
          }
        }
        .presentationBackground(.ground).interactiveDismissDisabled()
      }
    }
    .sheet(item: $opened, onDismiss: close) { NotebookView(id: $0.id) }
  }

  @ViewBuilder private var content: some View {
    switch step {
    case .asking: EmptyView()
    case .reading:
      HStack(spacing: 14) {
        ProgressView(); Text(.handedReading).font(.title3.weight(.semibold))
      }
    case .deciding:
      if let book {
        Text(isNew ? String(localized: .handedMake(book.name)) : String(localized: .handedKeepThis))
          .font(.system(size: 32, weight: .bold))
          .lineSpacing(6)
        Text(
          isNew ? String(localized: .handedMakeNote) : String(localized: .handedCheck(book.name))
        ).foregroundStyle(
          .secondary)
        values(book)
        if let entry, !isNew {
          SeenBy(thing: entry.id, whole: book.id, isOnlyMine: $isOnlyMine)
        }
        if isNew {
          Text(.handedMakePrivacy).font(.footnote).foregroundStyle(
            .secondary)
        }
      }
    case .changing:
      if let book {
        FieldsEditor(
          book: Binding {
            self.book ?? book
          } set: {
            self.book = $0
          })
      }
    case .kept:
      if let book {
        Text(.handedKept(book.name)).font(.system(size: 32, weight: .bold)).lineSpacing(6)
        if let entry, !entry.values.isEmpty {
          VStack(alignment: .leading, spacing: 12) {
            ForEach(book.shown) { field in
              if let value = entry.values[field.id] { FieldLine(field: field, value: value) }
            }
          }
          if let who = Sharing.shared.seers(of: entry.id, in: book.id) {
            Text(.tileSeenToo(who)).font(.footnote).foregroundStyle(.secondary)
          }
        }
      }
    case .open:
      if let book {
        Text(request).foregroundStyle(.secondary)
        Text(answer(book)).font(.system(size: 32, weight: .bold)).lineSpacing(6)
      }
    case .said(let isQuestion):
      if !request.isEmpty { Text(request).foregroundStyle(.secondary) }
      Text(words).font(.title2.bold()).lineSpacing(6).textSelection(.enabled)
      if isQuestion {
        TextField(.handedAnswer, text: $reply, axis: .vertical).padding(.horizontal, 20).padding(
          .vertical, 14
        ).overlay { RoundedRectangle(cornerRadius: 24).stroke(.ink, lineWidth: 1.5) }
      }
    case .stuck(let why): Text(why).font(.title3.weight(.semibold)).lineSpacing(6)
    }
  }

  private func values(_ book: Notebook) -> some View {
    let doubts = entry.map { books.doubts($0, in: book) } ?? [:]
    return VStack(alignment: .leading, spacing: 16) {
      ForEach(book.shown) { field in
        ValueEditor(
          field: field,
          value: Binding {
            entry?.values[field.id]
          } set: {
            entry?.values[field.id] = $0
          }, doubt: hasValues || !isNew ? doubts[field.id] : nil)
      }
    }
  }
  private var hasValues: Bool { entry?.values.isEmpty == false }

  /// Counted here, from what is kept on this iPhone.
  private func answer(_ book: Notebook) -> String {
    let month = books.entries(book, in: .now)
    let sums = Money.total(month.compactMap { $0.money(book) }).map(\.said).formatted(
      .list(type: .and))
    return sums.isEmpty
      ? String(localized: .handedCount(book.name, n: books.entries(book).count))
      : String(localized: .handedSum(sums, n: month.count))
  }

  @ViewBuilder private var buttons: some View {
    switch step {
    case .asking: EmptyView()
    case .reading: Button(.actionCancel, action: close).buttonStyle(Pill(isFilled: false))
    case .deciding:
      VStack(spacing: 10) {
        HStack(spacing: 12) {
          if isNew {
            Button(.handedFields) { step = .changing }.buttonStyle(Pill(isFilled: false))
          } else {
            Button(.handedDontKeep, action: close).buttonStyle(Pill(isFilled: false))
          }
          Button(isNew ? String(localized: .agentNewMake) : String(localized: .handedKeep)) {
            keep()
          }.buttonStyle(Pill(isFilled: true))
        }
        if isNew {
          Button(.handedNotNow) {
            if let book { books.decline(book.name) }; close()
          }.font(.subheadline.weight(.semibold)).frame(height: 44)
        }
      }
    case .changing:
      Button(.handedRight) { step = .deciding }.buttonStyle(Pill(isFilled: true)).disabled(
        book?.shown.isEmpty != false)
    case .kept:
      VStack(spacing: 12) {
        if let split, let book, let entry, entry.splittable(book) != nil {
          Button(.handedSplit, systemImage: "person.2") {
            close(); split(entry.id)
          }.buttonStyle(Pill(isFilled: false))
        }
        HStack(spacing: 12) {
          if hasValues, !isNew {
            Button(.handedTakeBack) {
              if let entry { books.remove(entry) }; close()
            }.buttonStyle(Pill(isFilled: false))
          } else {
            Button(.handedSeeNotebook) { opened = book }.buttonStyle(Pill(isFilled: false))
          }
          Button(.handedFinish, action: close).buttonStyle(Pill(isFilled: true))
        }
      }
    case .open:
      HStack(spacing: 12) {
        Button(.handedFinish, action: close).buttonStyle(Pill(isFilled: false))
        Button(.handedSeeNotebook) { opened = book }.buttonStyle(Pill(isFilled: true))
      }
    case .said(let isQuestion):
      HStack(spacing: 12) {
        Button(.handedFinish, action: close).buttonStyle(Pill(isFilled: !isQuestion))
        if isQuestion {
          Button(.handedAnswer) {
            request = [request, reply].filter { !$0.isEmpty }.joined(separator: "\n"); reply = "";
            step = .reading; asked += 1
          }.buttonStyle(Pill(isFilled: true)).disabled(
            reply.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
    case .stuck:
      HStack(spacing: 12) {
        Button(.handedFinish, action: close).buttonStyle(Pill(isFilled: false))
        Button(.actionAgain) {
          step = .reading; asked += 1
        }.buttonStyle(Pill(isFilled: true))
      }
    }
  }

  private func go() async {
    guard step == .reading else { return }
    let needed = Permits.ofHanded(hasWords: !request.isEmpty, hasPicture: false)
    let missing = needed.filter { Sending.shared.may($0) != true }
    guard missing.isEmpty else { step = .asking(missing); return }
    guard let reader = Bag.shared.reader() else {
      step = .stuck(String(localized: .handedNeedsSignIn)); return
    }
    do {
      let reading = try await reader.read(
        HandedThing(
          request: request.isEmpty ? nil : request, wordsInPicture: nil, picture: nil,
          notebooks: books.books.map(\.shape), declined: books.declined))
      guard !Task.isCancelled else { return }
      take(reading)
    } catch {
      guard !Task.isCancelled else { return }
      let why =
        switch error {
        case .signedOut: String(localized: .handedSignedOut)
        case .dailyLimit: String(localized: .handedUsedUp)
        case .failed: String(localized: .handedFailed)
        }
      step = .stuck(why)
    }
  }

  private func take(_ reading: HandedReading) {
    func fill(_ book: Notebook, _ values: [HandedReading.Value], _ items: [HandedReading.Item]) {
      var entry = Entry(
        notebook: book.id, request: request.isEmpty ? nil : request)
      for value in values {
        if let field = book.shown.first(where: { $0.name == value.field }) {
          entry.values[field.id] = Value(
            text: value.value, source: .init(rawValue: value.source.rawValue) ?? .guessed)
        }
      }
      let currency = entry.money(book)?.currency
      let read = items.compactMap { item in
        Money(item.amount).flatMap { $0.currency == currency ? (item.name, $0.amount) : nil }
      }
      if !read.isEmpty {
        entry.items = read.enumerated().map {
          .init(id: "i\($0.offset + 1)", name: $0.element.0, price: $0.element.1)
        }
      }
      (self.book, self.entry) = (book, entry)
    }
    switch reading {
    case .propose(let shape, let values, let items):
      isNew = true; fill(Notebook(shape), values, items); step = .deciding
    case .write(let shape, let values, let items):
      guard let book = books.book(named: shape.name) else {
        step = .stuck(String(localized: .handedNoNotebookToKeep)); return
      }
      isNew = false
      fill(book, values, items)
      // Where others see it, nothing goes in before the person has seen it.
      if let entry, !entry.values.isEmpty, books.doubts(entry, in: book).isEmpty,
        !Sharing.shared.isSeen(book.id)
      {
        keep()
      } else {
        step = .deciding
      }
    case .open(let shape):
      guard let book = books.book(named: shape.name) else {
        step = .stuck(String(localized: .handedNoNotebook)); return
      }
      self.book = book; step = .open
    case .answer(let said): words = said; step = .said(isQuestion: false)
    case .ask(let said):
      words = said ?? String(localized: .handedWhat); step = .said(isQuestion: true)
    }
  }

  private func keep() {
    guard let book, let entry else { return }
    if isNew { books.make(book) }
    if hasValues {
      SeenBy.keep(isOnlyMine, entry.id, in: book.id)
      books.put(entry)
    }
    step = .kept
  }
}

/// The camera, for a picture that is only handed over and not put in the album.
struct Camera: UIViewControllerRepresentable {
  let done: (Data?) -> Void
  static var isThere: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
  func makeUIViewController(context: Context) -> UIImagePickerController {
    let camera = UIImagePickerController()
    camera.sourceType = .camera
    camera.delegate = context.coordinator
    return camera
  }
  func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}
  func makeCoordinator() -> Coordinator { Coordinator(done) }
  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate
  {
    private let done: (Data?) -> Void
    init(_ done: @escaping (Data?) -> Void) { self.done = done }
    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) { done((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9)) }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
  }
}
