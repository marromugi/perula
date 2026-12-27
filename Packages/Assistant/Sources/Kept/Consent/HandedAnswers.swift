import Assistant
import Foundation

extension HandedPicture {
  /// What the person says about a picture. One that does not fit what was asked changes nothing.
  public enum Answer: Equatable {
    /// It is right, it is another one, the notebook is to be made, or others may see it. The question is the one the person saw, which
    /// may be an older one on a notification.
    case yes(Question)
    /// It is not to be kept. It can be said at any time, also before the picture is read.
    case no
    /// These are the right values, and all there are where the question is `isSeen`.
    case fix([Field.ID: Value], Question)
    /// The notebook is to be made like this.
    case make(Notebook)
    case keepWords
    case put(in: Notebook.ID)
    case reply(String)
    /// Written by hand instead of read. It can be said at any time.
    case write([Field.ID: Value], in: Notebook.ID)
  }

  /// What an answer leaves to be kept outside the notebooks.
  public enum Rest: Equatable {
    case words(KeptItem)
    /// The name of a notebook not to be proposed again.
    case declined(String)
    /// The name of a notebook that is there now, to be proposed again if it is ever gone.
    case wanted(String)
  }
}

extension HandedPictures {
  /// Those with something to ask, the first handed over first.
  public var asking: [HandedPicture] {
    all.filter {
      switch $0.state {
      case .asking, .unread: true
      case .waiting, .done: false
      }
    }
  }

  /// Takes what Claude read: into a notebook when nothing is in doubt and nobody else sees it, or else as a question.
  /// `seen` are the notebooks that others see.
  public mutating func take(
    _ reading: HandedReading, for id: HandedPicture.ID, round: Int, into books: inout NotebooksFile,
    seen: Set<Notebook.ID>, now: Date = .now
  ) {
    // A reading may come twice, or after the person said no.
    guard let index = index(id), all[index].state == .waiting, all[index].round == round else {
      return
    }
    let read: (shape: NotebookShape, values: [HandedReading.Value], items: [HandedReading.Item])?
    switch reading {
    case .write(let shape, let values, let items), .propose(let shape, let values, let items):
      read = (shape, values, items)
    case .open, .answer, .ask: read = nil
    }
    if case .write = reading, read?.values.isEmpty == true { all[index].become(.unread); return }
    if let book = books.books.first(where: { $0.id == all[index].notebook }) {
      all[index].hold(read?.values ?? [], read?.items ?? [], in: book)
      settle(index, in: book, &books, seen: seen, now: now)
      return
    }
    guard let read else { all[index].become(.asking(.what(reading.said))); return }
    let theirs = books.books.first { $0.name == read.shape.name }
    let book = theirs ?? Notebook(read.shape)
    all[index].hold(read.values, read.items, in: book)
    if theirs != nil {
      settle(index, in: book, &books, seen: seen, now: now)
    } else {
      all[index].proposed = book
      all[index].become(.asking(.makeNotebook))
    }
  }

  /// Does what the person said.
  public mutating func answer(
    _ answer: HandedPicture.Answer, about id: HandedPicture.ID, in books: inout NotebooksFile,
    seen: Set<Notebook.ID>, now: Date = .now
  ) -> HandedPicture.Rest? {
    guard let index = index(id), !all[index].isDone else { return nil }
    let picture = all[index]
    switch (answer, picture.state) {
    case (.no, _):
      all[index].finish(.dropped, news: .seen)
      // As in `keep`, one may be there already.
      books.entries.removeAll { $0.id == id }
      guard let name = picture.proposed?.name,
        !books.books.contains(where: { $0.name == name })
      else { return nil }
      return .declined(name)
    case (.write(let values, let notebook), _):
      guard let book = books.books.first(where: { $0.id == notebook }), book.canHold(values) else {
        return nil
      }
      var entry = Entry(picture, in: book)
      entry.values = values
      keep(entry, index, &books, news: .seen)
    case (.yes(.makeNotebook), .asking(.makeNotebook)):
      guard let book = picture.proposed else { return nil }
      return .wanted(make(book, index, &books, seen: seen, now: now))
    case (.make(let book), .asking(.makeNotebook)):
      return .wanted(make(book, index, &books, seen: seen, now: now))
    case (.yes(let asked), .asking(let question)) where asked == question:
      switch question {
      case .isAmount, .isDay, .isSame, .isSeen:
        all[index].answered.append(question)
        settleAgain(index, &books, seen: seen, now: now)
      case .amount, .makeNotebook, .what: break
      }
    case (.fix(let values, let asked), .asking(let question)) where asked == question:
      switch question {
      case .isAmount, .amount, .isDay, .isSame, .isSeen:
        let book = books.books.first { $0.id == picture.entry?.notebook }
        guard book?.canHold(values) != false else { return nil }
        if question == .isSeen {
          // All of them were shown, so one that is not there was taken out.
          guard !values.isEmpty else { return nil }
          all[index].entry?.values = values
        } else {
          all[index].entry?.values.merge(values) { $1 }
        }
        if let book { all[index].dropOtherLines(book) }
        // What the person typed is not asked about again.
        all[index].answered += [question] + values.keys.flatMap { [.isAmount($0), .isDay($0)] }
        settleAgain(index, &books, seen: seen, now: now)
      case .makeNotebook, .what: break
      }
    case (.keepWords, .asking(.what)):
      guard let words = picture.words, !words.isEmpty else { return nil }
      all[index].finish(.words, news: .seen)
      return .words(KeptItem(id: id, at: picture.at, text: words, state: .settled))
    case (.put(let notebook), .asking(.what)):
      guard books.books.contains(where: { $0.id == notebook }) else { return nil }
      all[index].notebook = notebook
      all[index].readAgain()
    case (.reply(let words), .asking(.what)):
      // What is too long is cut at its end, and the reply is what is needed most.
      let before =
        picture.request.map {
          $0.cut(toUTF16: HandedThing.mostOfRequest - 1 - words.utf16.count) + "\n"
        } ?? ""
      all[index].request = before + words
      all[index].readAgain()
    case (.yes, _), (.fix, _), (.make, _), (.keepWords, _), (.put, _), (.reply, _): break
    }
    return nil
  }

  /// Makes the notebook, unless there is one of that name by now. Gives the name of the one that is there.
  private mutating func make(
    _ wanted: Notebook, _ index: Int, _ books: inout NotebooksFile, seen: Set<Notebook.ID>,
    now: Date
  ) -> String {
    // One with its id was made just before the app stopped, maybe under a name the person chose.
    let theirs = books.books.first { $0.id == wanted.id || $0.name == wanted.name }
    if theirs == nil { books.books.append(wanted) }
    let book = theirs ?? wanted
    if all[index].move(to: book) {
      settle(index, in: book, &books, seen: seen, now: now, isAnswered: true)
    } else {
      all[index].notebook = book.id
      all[index].readAgain()
    }
    return book.name
  }

  private mutating func settleAgain(
    _ index: Int, _ books: inout NotebooksFile, seen: Set<Notebook.ID>, now: Date
  ) {
    // The notebook may have been deleted since.
    if let book = books.books.first(where: { $0.id == all[index].entry?.notebook }) {
      settle(index, in: book, &books, seen: seen, now: now, isAnswered: true)
    } else {
      all[index].become(.asking(.what(nil)))
    }
  }

  /// Asks what is still in doubt, or keeps it when nothing is.
  private mutating func settle(
    _ index: Int, in book: Notebook, _ books: inout NotebooksFile, seen: Set<Notebook.ID>,
    now: Date,
    isAnswered: Bool = false
  ) {
    guard let entry = all[index].entry else {
      preconditionFailure("a picture is settled only after what was read is in its entry")
    }
    guard !entry.values.isEmpty else { all[index].become(.unread); return }
    let questions =
      books.questions(about: entry, in: book, now: now) + (seen.contains(book.id) ? [.isSeen] : [])
    // An amount that is still missing is asked for again.
    let open = questions.first {
      if case .amount = $0 { true } else { !all[index].answered.contains($0) }
    }
    if let open {
      all[index].become(.asking(open))
    } else {
      keep(entry, index, &books, news: isAnswered ? .seen : .fresh)
    }
  }

  private mutating func keep(
    _ entry: Entry, _ index: Int, _ books: inout NotebooksFile, news: HandedPicture.News
  ) {
    // One is there already when the app stopped before the list was written, and `resume` was not called yet.
    books.entries.removeAll { $0.id == entry.id }
    books.entries.append(entry)
    all[index].finish(.entry, news: news)
  }
}

extension HandedPicture {
  fileprivate mutating func readAgain() {
    round += 1
    (state, tries, next, entry, currency, proposed, answered) = (
      .waiting, 0, nil, nil, nil, nil, []
    )
  }

  /// Puts what was read for the proposed notebook into the one that is there. False when that has a place for none of it.
  fileprivate mutating func move(to book: Notebook) -> Bool {
    guard let proposed, var moved = entry else {
      preconditionFailure("a notebook is proposed only along with an entry for it")
    }
    if book.id != proposed.id {
      moved.values = [:]
      for field in proposed.fields {
        let same = book.shown.first { $0.name == field.name && $0.type == field.type }
        if let same { moved.values[same.id] = entry?.values[field.id] }
      }
      if moved.values.isEmpty, entry?.values.isEmpty == false { return false }
    }
    moved.notebook = book.id
    (entry, self.proposed) = (moved, nil)
    return true
  }
}

extension HandedReading {
  fileprivate var said: String? {
    switch self {
    case .answer(let words): words
    case .ask(let words): words
    case .write, .propose, .open: nil
    }
  }
}

extension Entry {
  /// The entry has the id of its picture, so that it can't be kept twice.
  fileprivate init(_ picture: HandedPicture, in book: Notebook) {
    self.init(
      id: picture.id, at: picture.at, notebook: book.id, picture: picture.file,
      wordsInPicture: picture.words, request: picture.request)
  }
}

extension HandedPicture {
  /// Holds what was read, until it is kept.
  fileprivate mutating func hold(
    _ values: [HandedReading.Value], _ lines: [HandedReading.Item], in book: Notebook
  ) {
    var read = Entry(self, in: book)
    for value in values {
      if let field = book.shown.first(where: { $0.name == value.field }) {
        read.values[field.id] = Value(
          text: value.value, source: .init(rawValue: value.source.rawValue) ?? .guessed)
      }
    }
    // Without a total, the lines are still there once the person has typed it.
    let currencies = lines.compactMap { Money($0.amount)?.currency }
    currency =
      read.money(book)?.currency ?? (Set(currencies).count == 1 ? currencies.first : nil)
    let paid = lines.compactMap { line in
      Money(line.amount).flatMap { $0.currency == currency ? (line.name, $0.amount) : nil }
    }
    if !paid.isEmpty {
      read.items = paid.enumerated().map {
        .init(id: "i\($0.offset + 1)", name: $0.element.0, price: $0.element.1)
      }
    }
    entry = read
  }

  /// Lines in another currency than the total can't be told from ones in its own.
  fileprivate mutating func dropOtherLines(_ book: Notebook) {
    if let total = entry?.money(book), total.currency != currency { entry?.items = nil }
  }
}

extension Notebook {
  /// Whether an amount can be counted and a day be found again.
  fileprivate func canHold(_ values: [Field.ID: Value]) -> Bool {
    fields.allSatisfy { field in
      guard let text = values[field.id]?.text else { return true }
      return switch field.type {
      case .money: Money(text) != nil
      case .moment: KeptItem.day(text) != nil
      case .text, .number, .place, .person: true
      }
    }
  }
}

extension NotebooksFile {
  /// What has to be asked before the entry is kept, in the order it is asked.
  fileprivate func questions(about entry: Entry, in book: Notebook, now: Date)
    -> [HandedPicture.Question]
  {
    let doubts = doubts(entry, in: book, now: now)
    let ofFields = book.shown.compactMap { field -> HandedPicture.Question? in
      switch doubts[field.id] {
      case .notInWords: .isAmount(field.id)
      case .unread: .amount(field.id)
      case .notYet: .isDay(field.id)
      // Looked for below: a day still to come hides it here.
      case .twin, nil: nil
      }
    }
    return ofFields + (twin(of: entry, in: book).map { [.isSame($0.id)] } ?? [])
  }
}
