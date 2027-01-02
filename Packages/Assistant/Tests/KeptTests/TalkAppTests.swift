import Foundation
import Testing

@testable import Kept

struct TalkAppTests {
  private let wedding = UUID(), hall = UUID()

  private func file(
    _ name: String = "Claude", isAgent: Bool = true, hidden: Set<UUID> = []
  ) -> TogetherFile {
    TogetherFile(
      companions: [
        Companion(id: "one", name: name, agent: isAgent ? .init(canWrite: true) : nil)
      ],
      spaces: [
        SharedProject(
          id: "space", companion: "one", project: wedding, hidden: hidden, isMade: true,
          isHosted: true)
      ])
  }

  @Test func whatIsWrittenArrivesWholeWithTheNextLineFree() throws {
    let opening = "perula「春の結婚式」の「A+B & C=D #1?」100%"
    let link = try #require(TalkApp.claude.link(opening: opening))
    #expect(link.absoluteString.hasPrefix("https://claude.ai/new?q=perula%E3%80%8C"))
    #expect(link.absoluteString.contains("A%2BB%20%26%20C%3DD%20%231%3F"))
    let query = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(query == [URLQueryItem(name: "q", value: opening + "\n")])
  }

  @Test func onlyAnAppWhoseAgentSeesTheThingIsThere() {
    #expect(file().talkApps(seeing: hall, in: wedding) == [.claude])
    #expect(file().talkApps(seeing: hall, in: UUID()).isEmpty)
    #expect(file(hidden: [hall]).talkApps(seeing: hall, in: wedding).isEmpty)
    // A tool on a computer, and a person who goes by the same name.
    #expect(file("Claude Code").talkApps(seeing: hall, in: wedding).isEmpty)
    #expect(file(isAgent: false).talkApps(seeing: hall, in: wedding).isEmpty)
  }

  @Test func anAgentThatWasPartedFromHasNoApp() {
    var gone = file(), ended = file()
    gone.companions[0].isGone = true
    ended.spaces[0].isEnded = true
    #expect(gone.talkApps(seeing: hall, in: wedding).isEmpty)
    #expect(ended.talkApps(seeing: hall, in: wedding).isEmpty)
  }
}
