import Foundation
import ServerAPI

/// What leaves the iPhone of something the person has collected. Never its picture, nor where it is.
public struct CollectedThing: Sendable {
  public var id: Int
  public var name: String
  public var kind: String?
  public var group: String?
  public var facts: [(name: String, text: String)]
  public var hasPicture: Bool, hasPlace: Bool, hasPage: Bool
  public init(
    id: Int, name: String, kind: String?, group: String?, facts: [(name: String, text: String)],
    hasPicture: Bool, hasPlace: Bool, hasPage: Bool
  ) {
    (self.id, self.name, self.kind, self.group, self.facts) = (id, name, kind, group, facts)
    (self.hasPicture, self.hasPlace, self.hasPage) = (hasPicture, hasPlace, hasPage)
  }
}

/// What a piece of UI in an answer is made of. Things are told by the numbers they were sent with.
public enum ComposedScreen: Sendable {
  public enum Tone: String, Sendable { case normal, quiet, accent, warn }
  public enum Size: String, Sendable { case huge, title, body, small }
  public enum Gap: String, Sendable { case none, small, medium, large }
  public enum Shape: String, Sendable { case hero, wide, square, tiny }
  public enum Align: String, Sendable { case top, middle, bottom }
  public enum Look: String, Sendable { case plain, picked, quiet }
  public enum State: String, Sendable { case set, tentative, done }
  public enum Deed: Sendable {
    case say(String), open(Int), page(Int), route([Int]), move([(to: String, things: [Int])]),
      remove([Int])
    /// The day is like 2026-12-24 or 2026-12-24T18:00.
    case plan(String, at: String, thing: Int?), todo(String, thing: Int?)
  }
  public indirect enum Part: Sendable {
    case text(String, Size, Tone), photo(Int, Shape), icon(String, Tone), badge(String, Tone),
      meter(Double, Tone), map([Int]), line
    case button(String, Deed), choices([String])
    case column(Gap, [Part]), row(Gap, Align, [Double], [Part]), grid(Int, Gap, [Part]), scroll(
      [Part])
    case card(id: String, Look, State, Deed?, [Part])
  }
  public struct Button: Sendable {
    public var text: String
    public var deed: Deed
    public init(_ text: String, _ deed: Deed) { (self.text, self.deed) = (text, deed) }
  }
}

/// A piece of UI among the words of an answer.
public struct TalkPiece: Sendable, Codable {
  let sent: Components.Schemas.ToldPiece
  public let view: ComposedScreen.Part?
  public let buttons: [ComposedScreen.Button]
  init(_ sent: Components.Schemas.ToldPiece) {
    self.sent = sent
    view = sent.view.map(ComposedScreen.Part.init)
    buttons = sent.buttons.map { .init($0.text, .init($0.deed)) }
  }
  public init(from decoder: any Decoder) throws {
    self.init(try Components.Schemas.ToldPiece(from: decoder))
  }
  public func encode(to encoder: any Encoder) throws { try sent.encode(to: encoder) }
}

public enum TalkStep: Sendable {
  case words(String), drawing, piece(TalkPiece), lost
  /// A small screen to press, as JSON: how it is made, and the tables it goes over.
  case tool(made: String, data: String)
  /// The whole answer as it was written, to go along with what is said next.
  case end(String)
}

extension SharedReader {
  /// Answers in words, with pieces of UI among them, step by step. The server keeps none of it, so what was said before
  /// goes along, and `pressed`: where the last tool stands after the person's presses.
  /// Only one who shows a tool says that it can be pressed.
  public func talk(
    _ said: String, about: String, things: [CollectedThing],
    earlier: [(said: String, answer: String)], pressed: String? = nil, voice: TalkVoice = .usual,
    canPress: Bool = true,
    each: (TalkStep) -> Void
  ) async throws(SharedRefusal) {
    var input = Components.Schemas.TalkInput(
      timeZone: TimeZone.current.identifier,
      language: Locale.current.language.languageCode == .japanese ? .ja : .en,
      about: about.cut(toUTF16: 600), things: things.prefix(100).compactMap(\.sent),
      earlier: earlier.suffix(12).map {
        .init(said: $0.said.cut(toUTF16: 2000), answer: $0.answer.cut(toUTF16: 20_000))
      },
      // Cut, it could not be read. The server refuses more than this.
      canPress: canPress, pressed: pressed.flatMap { $0.utf16.count <= 20_000 ? $0 : nil },
      said: said.cut(toUTF16: 2000), voice: voice.sent)
    input.shorten(toBytes: 1_000_000)
    var isWhole = false
    do {
      try await server.talk(input) { told in
        switch told {
        case .words(let it): each(.words(it.words))
        case .drawing: each(.drawing)
        case .piece(let it): each(.piece(TalkPiece(it)))
        case .tool(let it): each(.tool(made: it.made, data: it.data))
        case .lost: each(.lost)
        case .end(let it):
          isWhole = true
          each(.end(it.answer))
        }
      }
    } catch Refusal.signedOut {
      onSignedOut()
      throw .signedOut
    } catch Refusal.dailyLimit {
      throw .dailyLimit
    } catch {
      throw .failed
    }
    if !isWhole { throw .failed }
  }
}

extension CollectedThing {
  /// Nothing where it has no name, since the server would refuse the others with it.
  fileprivate var sent: Components.Schemas.Thing? {
    guard let name = name.sent(toUTF16: 200) else { return nil }
    return .init(
      id: "\(id)", name: name, kind: kind?.cut(toUTF16: 60),
      group: group?.cut(toUTF16: 60),
      facts: facts.lazy.compactMap { fact in
        guard let name = fact.name.sent(toUTF16: 60), let text = fact.text.sent(toUTF16: 500) else {
          return nil
        }
        return .init(name: name, text: text)
      }.prefix(12).map(\.self),
      hasPicture: hasPicture, hasPlace: hasPlace, hasPage: hasPage)
  }
}

extension Components.Schemas.TalkInput {
  /// The server takes 1 MiB at once, which long facts of many things and long answers go over together. What was said
  /// long ago goes first, as far as the last of it stays, then the ends of long facts.
  fileprivate mutating func shorten(toBytes most: Int) {
    var longest = 500
    while size(self) > most {
      if earlier.count > 1, size(earlier) > most / 3 {
        earlier.removeFirst()
      } else if longest > 40 {
        longest /= 2
        for thing in things.indices {
          things[thing].facts = things[thing].facts.compactMap { fact in
            fact.text.sent(toUTF16: longest).map { .init(name: fact.name, text: $0) }
          }
        }
      } else if !earlier.isEmpty {
        earlier.removeFirst()
      } else {
        return
      }
    }
  }
  /// In the form it is sent in.
  private func size(_ value: some Encodable) -> Int {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    return (try? encoder.encode(value).count) ?? 0
  }
}

private func tone(_ tone: Components.Schemas.Tone?) -> ComposedScreen.Tone {
  tone.flatMap { .init(rawValue: $0.rawValue) } ?? .normal
}
private func gap(_ gap: Components.Schemas.Gap?) -> ComposedScreen.Gap {
  gap.flatMap { .init(rawValue: $0.rawValue) } ?? .medium
}

extension ComposedScreen.Deed {
  fileprivate init(_ deed: Components.Schemas.Deed) {
    switch deed {
    case .say(let it): self = .say(it.words)
    case .open(let it): self = .open(Int(it.thing) ?? 0)
    case .page(let it): self = .page(Int(it.thing) ?? 0)
    case .route(let it): self = .route(it.things.compactMap { Int($0) })
    case .move(let it): self = .move(it.groups.map { ($0.to, $0.things.compactMap { Int($0) }) })
    case .remove(let it): self = .remove(it.things.compactMap { Int($0) })
    case .plan(let it): self = .plan(it.title, at: it.at, thing: it.thing.flatMap { Int($0) })
    case .todo(let it): self = .todo(it.title, thing: it.thing.flatMap { Int($0) })
    }
  }
}

extension ComposedScreen.Part {
  fileprivate init(_ part: Components.Schemas.Part) {
    switch part {
    case .text(let it):
      self = .text(
        it.text, it.size.flatMap { .init(rawValue: $0.rawValue) } ?? .body, tone(it.tone))
    case .photo(let it):
      self = .photo(Int(it.of) ?? 0, it.shape.flatMap { .init(rawValue: $0.rawValue) } ?? .square)
    case .icon(let it): self = .icon(it.name.rawValue, tone(it.tone))
    case .badge(let it): self = .badge(it.text, tone(it.tone))
    case .meter(let it): self = .meter(it.value, tone(it.tone))
    case .map(let it): self = .map(it.of.compactMap { Int($0) })
    case .line: self = .line
    case .button(let it): self = .button(it.text, .init(it.deed))
    case .choices(let it): self = .choices(it.options)
    case .column(let it): self = .column(gap(it.gap), it.children.map(Self.init))
    case .row(let it):
      self = .row(
        gap(it.gap), it.align.flatMap { .init(rawValue: $0.rawValue) } ?? .top,
        it.shares ?? it.children.map { _ in 1 }, it.children.map(Self.init))
    case .grid(let it): self = .grid(it.columns, gap(it.gap), it.children.map(Self.init))
    case .scroll(let it): self = .scroll(it.children.map(Self.init))
    case .card(let it):
      self = .card(
        id: it.id, it.look.flatMap { .init(rawValue: $0.rawValue) } ?? .plain,
        it.state.flatMap { .init(rawValue: $0.rawValue) } ?? .set,
        it.deed.map(ComposedScreen.Deed.init), it.children.map(Self.init))
    }
  }
}
