import Kept
import SwiftUI
import Vision

/// One picture that was handed over, with what is asked about it and the answers to press.
struct HandedCard: View {
  let picture: HandedPicture
  let wish: (HandedPicture.Wish) -> Void
  let dropped: () -> Void
  @State private var handing = Handing.shared
  @State private var books = Notebooks.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let image = handing.image(picture.id) {
        Image(uiImage: image).resizable().scaledToFill().frame(width: 88, height: 88).clipShape(
          .rect(cornerRadius: 16)
        ).accessibilityLabel(.handedPicture).padding(.bottom, 6)
      }
      Text(picture.title).font(.pageTitle).lineSpacing(3).accessibilityIdentifier("handed")
      if case .asking(let question) = picture.state {
        HandedSpot(picture: picture.id, question: question)
      }
      Text(picture.note).font(.subheadline).lineSpacing(4).foregroundStyle(.quiet)
      Flow(gap: 10) { choices }.padding(.top, 10)
    }
  }

  @ViewBuilder private var choices: some View {
    if case .asking(let question) = picture.state {
      switch question {
      case .isAmount, .isDay, .isSeen:
        press(question == .isSeen ? .handedKeep : .handedYes, isFilled: true) { .yes(question) }
        Button(.handedFix) { wish(.init(picture: picture.id, does: .change)) }.buttonStyle(Choice())
        no(.handedLeaveOut)
      case .amount:
        Button(.handedEnter) { wish(.init(picture: picture.id, does: .change)) }.buttonStyle(
          Choice(isFilled: true))
        no(.handedLeaveOut)
      case .isSame:
        no(.handedSame, isFilled: true)
        press(.handedOther) { .yes(question) }
      case .makeNotebook:
        press(picture.isMade ? .handedKeep : .handedMakeIt, isFilled: true) { .yes(question) }
        if !picture.isMade {
          Button(.handedChangeFields) { wish(.init(picture: picture.id, does: .change)) }
            .buttonStyle(
              Choice())
        }
        no(.handedNoThanks)
      case .what:
        // Without words there is nothing to copy.
        if picture.hasWords {
          press(.handedKeepWords, isFilled: true) { .keepWords }
        }
        if HandedPicture.hasNotebook {
          Menu(.handedPutIn) {
            ForEach(books.books) { book in
              Button(book.name) { say(.put(in: book.id)) }
            }
          }.buttonStyle(Choice())
        }
        no(.handedNothing)
        Button(.handedWriteBack) { wish(.init(picture: picture.id, does: .reply)) }.buttonStyle(
          Choice())
      }
    } else {
      if picture.state == .unread {
        Button(.handedRetake) { wish(.init(picture: picture.id, does: .retake)) }.buttonStyle(
          Choice(isFilled: true))
      }
      if HandedPicture.hasNotebook {
        Button(.handedByHand) { wish(.init(picture: picture.id, does: .write)) }.buttonStyle(
          Choice(isFilled: picture.state != .unread))
      }
      no(.handedDiscard)
    }
  }
  private func press(
    _ title: LocalizedStringResource, isFilled: Bool = false,
    _ answer: @escaping () -> HandedPicture.Answer
  ) -> some View {
    Button(title) { say(answer()) }.buttonStyle(Choice(isFilled: isFilled))
  }
  private func no(_ title: LocalizedStringResource, isFilled: Bool = false) -> some View {
    Button(title) {
      Task { await handing.answer(.no, about: picture.id, done: dropped) }
    }.buttonStyle(Choice(isFilled: isFilled))
  }
  private func say(_ answer: HandedPicture.Answer) {
    Task { await handing.answer(answer, about: picture.id) }
  }
}

/// The part of the picture that settles the question, large enough to read.
struct HandedSpot: View {
  let picture: UUID, question: HandedPicture.Question
  @State private var part: UIImage?

  var body: some View {
    // A Group without anything in it would not run the task.
    ZStack {
      if let part {
        Image(uiImage: part).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 96)
          .padding(8).background(.white, in: .rect(cornerRadius: 16)).accessibilityLabel(
            .handedSpot
          ).accessibilityIdentifier("spot").transition(.opacity)
      }
    }
    .task(id: "\(picture) \(question)") {
      let found = await cut()
      withAnimation(.smooth) { part = found }
    }
  }
  private func cut() async -> UIImage? {
    guard let image = Handing.shared.image(picture, size: 2400), let whole = image.cgImage,
      let place = await Self.lines(in: whole).spot(for: question)
    else { return nil }
    let size = CGSize(width: whole.width, height: whole.height)
    return whole.cropping(
      to: CGRect(
        x: place.minX * size.width, y: place.minY * size.height, width: place.width * size.width,
        height: place.height * size.height)
    ).map { UIImage(cgImage: $0) }
  }
  @concurrent private static func lines(in image: CGImage) async -> [FoundLine] {
    var request = RecognizeTextRequest()
    request.recognitionLanguages = [.init(identifier: "ja-JP"), .init(identifier: "en-US")]
    return ((try? await request.perform(on: image)) ?? []).compactMap { found in
      guard let words = found.topCandidates(1).first?.string else { return nil }
      let box = found.boundingBox.cgRect
      return FoundLine(
        words: words,
        place: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
    }
  }
}

/// What takes more than a press: putting a value right, choosing fields, writing by hand, or a reply.
struct HandedSheet: View {
  let wish: HandedPicture.Wish
  @State private var handing = Handing.shared
  @State private var books = Notebooks.shared
  @State private var values: [Field.ID: Value]
  @State private var made: Notebook?
  @State private var chosen: Notebook.ID?
  @State private var reply = ""
  @State private var isOnlyMine: Bool?
  @Environment(\.dismiss) private var dismiss

  init(wish: HandedPicture.Wish) {
    self.wish = wish
    let picture = Handing.shared.picture(wish.picture), all = Notebooks.shared.books
    let isMaking = picture?.state == .asking(.makeNotebook)
    values = wish.does == .change && !isMaking ? picture?.entry?.values ?? [:] : [:]
    // An optional state is nil already, and a plain assignment here would be lost.
    _made = State(initialValue: isMaking && wish.does == .change ? picture?.proposed : nil)
    _chosen = State(
      initialValue: (all.first { $0.id == picture?.entry?.notebook } ?? all.first)?.id)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        RoundButton(.actionBack, "xmark") { dismiss() }.padding(.horizontal, 4)
          .padding(.bottom, 4)
        if let picture = handing.picture(wish.picture) { content(picture) }
      }.padding(.horizontal, 14).padding(.vertical, 16)
    }
    .scrollDismissesKeyboard(.immediately)
    .safeAreaInset(edge: .bottom) {
      Button(done) { keep() }.buttonStyle(Pill(isFilled: true)).disabled(answer == nil).opacity(
        answer == nil ? 0.3 : 1
      ).padding(.horizontal, 18).padding(.vertical, 10).background(.page)
    }
    .foregroundStyle(.ink).tint(.ink).presentationBackground(.page)
  }

  private var question: HandedPicture.Question? {
    if case .asking(let question)? = handing.picture(wish.picture)?.state { question } else { nil }
  }
  private var field: Field? {
    guard let entry = handing.picture(wish.picture)?.entry, let book = books.book(entry.notebook)
    else { return nil }
    switch question {
    case .isAmount(let id), .amount(let id), .isDay(let id):
      return book.fields.first { $0.id == id }
    case .isSame, .makeNotebook, .isSeen, .what, nil: return nil
    }
  }

  @ViewBuilder private func content(_ picture: HandedPicture) -> some View {
    switch wish.does {
    case .change:
      if let field, let question {
        title(field.type == .money ? .handedAmount : .handedDay)
        HandedSpot(picture: picture.id, question: question)
        ValueLines(fields: [field], values: $values)
      } else if question == .isSeen, let book {
        title(.handedKeepThis)
        ValueLines(fields: book.shown, values: $values)
        SeenBy(thing: picture.id, whole: book.id, isOnlyMine: $isOnlyMine)
      } else if let made {
        FieldsEditor(
          book: Binding {
            self.made ?? made
          } set: {
            self.made = $0
          })
      }
    case .write:
      if let image = handing.image(picture.id, size: 1400) {
        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260).clipShape(
          .rect(cornerRadius: 16)
        ).accessibilityLabel(.handedPicture)
      }
      if books.books.count > 1 {
        HStack {
          Text(.handedWhichNotebook).font(.subheadline).foregroundStyle(.quiet)
          Spacer()
          Picker(.handedWhichNotebook, selection: $chosen) {
            ForEach(books.books) { Text($0.name).tag(Notebook.ID?.some($0.id)) }
          }.labelsHidden()
        }.modifier(Sheeted()).onChange(of: chosen) { (values, isOnlyMine) = ([:], nil) }
      } else if let book {
        Text(book.name).font(.pageTitle).padding(.horizontal, 4)
      }
      if let book {
        ValueLines(fields: book.shown, values: $values).id(book.id)
        SeenBy(thing: picture.id, whole: book.id, isOnlyMine: $isOnlyMine)
      }
    case .reply:
      Text(picture.title).font(.pageTitle).padding(.horizontal, 4)
      if case .what(let said?) = question {
        Text(said).font(.subheadline).lineSpacing(4).foregroundStyle(.quiet).padding(.horizontal, 4)
      }
      ReplyField(words: $reply, isFirst: true)
    case .retake: EmptyView()
    }
  }
  private func title(_ words: LocalizedStringResource) -> some View {
    Text(words).font(.pageTitle).accessibilityAddTraits(.isHeader).padding(.horizontal, 4)
  }
  private var book: Notebook? { chosen.flatMap(books.book) }

  private var done: String {
    switch wish.does {
    case .change where made != nil: String(localized: .handedMakeIt)
    case .change, .write, .retake: String(localized: .handedKeepIt)
    case .reply: String(localized: .actionSend)
    }
  }
  /// What the person has put together, once it is something to say.
  private var answer: HandedPicture.Answer? {
    switch wish.does {
    case .change:
      if let made { return made.shown.isEmpty ? nil : .make(made) }
      if question == .isSeen { return values.isEmpty ? nil : .fix(values, .isSeen) }
      guard let field, let question, let value = values[field.id] else { return nil }
      return .fix([field.id: value], question)
    case .write:
      return chosen.flatMap { values.isEmpty ? nil : .write(values, in: $0) }
    case .reply:
      let said = reply.trimmingCharacters(in: .whitespacesAndNewlines)
      return said.isEmpty ? nil : .reply(said)
    case .retake: return nil
    }
  }

  private func keep() {
    guard let answer else { return }
    // The entry has the id of its picture.
    SeenBy.keep(isOnlyMine, wish.picture, in: chosen)
    dismiss()
    Task { await handing.answer(answer, about: wish.picture) }
  }
}
