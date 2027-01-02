import Foundation
import ServerAPI

/// What the iPhone does for Claude while it answers, without anything but the outcome leaving it.
public protocol CardWork {
  /// Runs a script over the cards, and tells what came of it.
  func run(_ code: String) async -> (output: String, isFailed: Bool)
  /// Lays the pieces out for the person. Nothing when they are shown, or else why they can't be.
  func show(_ pieces: String) async -> String?
}

/// A question, with all that goes along with each step of its answer.
public struct Question: Sendable {
  public var id: UUID
  public var said: String
  /// Where the person stands as they ask.
  public var about: String
  /// What there is, as the cards tell it.
  public var overview: String
  public var earlier: [(said: String, answer: String)]
  public var voice: TalkVoice
  /// What the person calls the agent.
  public var name: String?
  public var company: Company?
  /// Whether the person lets staging keep this for a week, to find out why Claude answered as it did.
  public var mayKeep: Bool

  /// Those the person talks with, who all read the answer.
  public struct Company: Equatable, Sendable {
    public struct Heard: Equatable, Sendable {
      /// Nothing for the agent itself.
      public var who: String?
      public var words: String
      public init(who: String?, words: String) { (self.who, self.words) = (who, words) }
    }
    public var me: String
    public var others: [String]
    /// What was said since the person came to talk with them, oldest first.
    public var heard: [Heard]
    public init(me: String, others: [String], heard: [Heard]) {
      (self.me, self.others, self.heard) = (me, others, heard)
    }
  }
  public init(
    id: UUID = UUID(), said: String, about: String, overview: String,
    earlier: [(said: String, answer: String)] = [], voice: TalkVoice = .usual,
    name: String? = nil, company: Company? = nil, mayKeep: Bool = false
  ) {
    (self.id, self.said, self.about, self.overview) = (id, said, about, overview)
    (self.earlier, self.voice, self.name, self.company) = (earlier, voice, name, company)
    self.mayKeep = mayKeep
  }
}

extension SharedReader {
  /// Answers step by step: Claude writes scripts, `work` carries them out here, and what came of it goes back. The
  /// server keeps none of it to go on from, so all the steps so far go along each time, just as they were.
  ///
  /// `doing` hears what goes on until there are words. Without it, the server is not asked to tell.
  public func answer(
    _ question: Question, with work: some CardWork, doing: ((Doing) -> Void)? = nil,
    words: (String) -> Void
  ) async throws(SharedRefusal) {
    var input = Components.Schemas.TurnInput(
      id: .init(value1: question.id.uuidString.lowercased(), value2: nil),
      timeZone: TimeZone.current.identifier,
      language: Locale.current.language.languageCode == .japanese ? .ja : .en,
      askedAt: .now, about: question.about.cut(toUTF16: 600),
      overview: question.overview.cut(toUTF16: 20_000),
      earlier: (question.company == nil ? question.earlier : []).suffix(12).map {
        .init(said: $0.said.cut(toUTF16: 2000), answer: $0.answer.cut(toUTF16: 20_000))
      },
      said: question.said.cut(toUTF16: 2000), voice: question.voice.sent,
      name: question.name?.sent(toUTF16: 60), company: question.company?.sent,
      hearsDoing: doing == nil ? nil : true, hasMemos: true, hasTallies: true,
      drawsFound: question.company == nil ? true : nil,
      keepsForms: question.company == nil ? true : nil,
      drawsStyles: true,
      // Nobody can let it for the others.
      mayKeep: question.mayKeep && question.company == nil ? true : nil, steps: [])
    var hasBrokenOff = false, hasSpoken = false
    while true {
      // What is said after a look is a paragraph of its own.
      var isFirst = true
      var hasTold = false
      let step = try await turn(input) { more in
        words(isFirst && hasSpoken ? "\n\(more)" : more)
        isFirst = false
      } doing: {
        hasTold = true
        doing?($0)
      }
      if step.hasWords { hasSpoken = true }
      guard !Task.isCancelled else { throw .failed }
      guard let made = step.made else {
        // Once more, unless part of it was already read out.
        guard !hasBrokenOff, !step.hasWords else { throw .failed }
        hasBrokenOff = true
        continue
      }
      if step.calls.isEmpty { return }
      var results: [(id: String, output: String, isFailed: Bool)] = []
      for call in step.calls {
        switch call.name {
        case .run:
          if !hasTold { doing?(Doing(.look)) }
          let ran = await work.run(call.code)
          results.append((call.id, ran.output, ran.isFailed))
        case .show:
          guard let why = await work.show(call.input) else { return }
          results.append((call.id, why, true))
        }
        guard !Task.isCancelled else { throw .failed }
      }
      input.steps.append(
        .init(
          made: made,
          results: results.map {
            .init(id: $0.id, output: $0.output.cut(toUTF16: 20_000), failed: $0.isFailed)
          }))
    }
  }

  private struct Step {
    var calls: [Components.Schemas.TurnedCall] = []
    /// Nothing when it broke off.
    var made: String?
    var hasWords = false
  }
  private func turn(
    _ input: Components.Schemas.TurnInput, _ words: (String) -> Void, doing: (Doing) -> Void
  ) async throws(SharedRefusal) -> Step {
    var step = Step()
    do {
      try await server.turn(input) { turned in
        guard !Task.isCancelled else { return }
        switch turned {
        case .words(let it):
          step.hasWords = true
          words(it.words)
        case .doing(let it): doing(Doing(it))
        case .call(let it): step.calls.append(it)
        case .end(let it): step.made = it.made
        }
      }
      return step
    } catch Refusal.signedOut {
      onSignedOut()
      throw .signedOut
    } catch Refusal.dailyLimit {
      throw .dailyLimit
    } catch Refusal.failed {
      throw .failed
    } catch {
      // The connection broke. A step that had come to its end is still whole.
      return step
    }
  }
}

extension Question.Company {
  fileprivate var sent: Components.Schemas.Company {
    let name = { (words: String) in words.sent(toUTF16: 60) ?? "?" }
    return .init(
      me: name(me), others: others.prefix(20).map(name),
      heard: heard.suffix(40).compactMap { one in
        one.words.sent(toUTF16: 2000).map { .init(who: one.who.map(name), words: $0) }
      })
  }
}

extension Components.Schemas.TurnedCall {
  fileprivate var code: String {
    struct Input: Decodable { var code: String }
    return (try? JSONDecoder().decode(Input.self, from: Data(input.utf8)))?.code ?? ""
  }
}
