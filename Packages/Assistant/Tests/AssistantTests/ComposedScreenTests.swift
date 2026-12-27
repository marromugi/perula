import Foundation
import Testing

@testable import Assistant

/// A piece of UI as the server writes it, and as the screens get it.
struct ComposedScreenTests {
  private func piece(_ view: String, buttons: String = "") throws -> TalkPiece {
    try JSONDecoder().decode(
      TalkPiece.self,
      from: Data(#"{"type":"piece","view":\#(view),"buttons":[\#(buttons)]}"#.utf8))
  }

  @Test(
    arguments: [
      (#"{"does":"say","words":"安い順"}"#, ComposedScreen.Deed.say("安い順")),
      (#"{"does":"open","thing":"3"}"#, .open(3)), (#"{"does":"page","thing":"4"}"#, .page(4)),
      (#"{"does":"route","things":["1","2"]}"#, .route([1, 2])),
      (
        #"{"does":"move","groups":[{"to":"宿","things":["5","6"]}]}"#,
        .move([(to: "宿", things: [5, 6])])
      ),
      (#"{"does":"remove","things":["7"]}"#, .remove([7])),
      (
        #"{"does":"plan","title":"見学","at":"2026-12-24T18:00","thing":"8"}"#,
        .plan("見学", at: "2026-12-24T18:00", thing: 8)
      ),
      (#"{"does":"todo","title":"電話"}"#, .todo("電話", thing: nil)),
    ])
  func aButtonDoesWhatWasWritten(_ written: String, _ deed: ComposedScreen.Deed) throws {
    let made = try piece(
      #"{"part":"button","text":"押す","deed":\#(written)}"#,
      buttons: #"{"text":"はい","deed":\#(written)}"#)
    #expect("\(made.buttons)" == "\([ComposedScreen.Button("はい", deed)])")
    let view = try #require(made.view)
    #expect("\(view)" == "\(ComposedScreen.Part.button("押す", deed))")
  }

  @Test(
    arguments: [
      (
        #"{"part":"text","text":"川辺","size":"huge","tone":"accent"}"#,
        ComposedScreen.Part.text("川辺", .huge, .accent)
      ),
      (#"{"part":"text","text":"川辺"}"#, .text("川辺", .body, .normal)),
      (#"{"part":"photo","of":"3","shape":"hero"}"#, .photo(3, .hero)),
      (#"{"part":"photo","of":"3"}"#, .photo(3, .square)),
      (#"{"part":"icon","name":"train","tone":"quiet"}"#, .icon("train", .quiet)),
      (#"{"part":"badge","text":"残り 1","tone":"warn"}"#, .badge("残り 1", .warn)),
      (#"{"part":"meter","value":0.5}"#, .meter(0.5, .normal)),
      (#"{"part":"map","of":["1","2"]}"#, .map([1, 2])),
      (#"{"part":"choices","options":["春","秋"]}"#, .choices(["春", "秋"])),
      (#"{"part":"column","gap":"large","children":[{"part":"line"}]}"#, .column(.large, [.line])),
      (
        #"{"part":"row","align":"bottom","shares":[2,1],"children":[{"part":"line"},{"part":"line"}]}"#,
        .row(.medium, .bottom, [2, 1], [.line, .line])
      ),
      (
        #"{"part":"row","children":[{"part":"line"},{"part":"line"}]}"#,
        .row(.medium, .top, [1, 1], [.line, .line])
      ),
      (
        #"{"part":"grid","columns":3,"gap":"none","children":[{"part":"line"}]}"#,
        .grid(3, .none, [.line])
      ),
      (#"{"part":"scroll","children":[{"part":"line"}]}"#, .scroll([.line])),
      (
        #"{"part":"card","id":"a","look":"picked","state":"tentative","deed":{"does":"open","thing":"2"},"children":[{"part":"line"}]}"#,
        .card(id: "a", .picked, .tentative, .open(2), [.line])
      ),
      (
        #"{"part":"card","id":"b","children":[]}"#, .card(id: "b", .plain, .set, nil, [])
      ),
    ])
  func aPartIsWhatWasWritten(_ written: String, _ part: ComposedScreen.Part) throws {
    let view = try #require(try piece(written).view)
    #expect("\(view)" == "\(part)")
  }

  /// The conversations kept on the iPhone hold pieces as the server wrote them.
  @Test func isKeptAsItCame() throws {
    let made = try piece(
      #"{"part":"text","text":"川辺","size":"title"}"#,
      buttons: #"{"text":"開く","deed":{"does":"open","thing":"3"}}"#)
    let again = try JSONDecoder().decode(TalkPiece.self, from: JSONEncoder().encode(made))
    #expect("\(again.view as Any)" == "\(made.view as Any)" && again.buttons.count == 1)
    #expect("\(again.buttons)" == "\(made.buttons)")
  }
}
