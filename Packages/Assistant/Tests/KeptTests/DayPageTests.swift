import Foundation
import Testing

@testable import Kept

struct DayPageTests {
  /// Written down as the first build with days writes it. It must stay readable.
  @Test func readsDaysAsTheyWereWritten() throws {
    let id = "AAAAAAAA-0000-4000-8000-000000000001"
    let file =
      #"{"pages":[{"day":"2026-12-28","title":"題","parts":[{"words":"文","of":[{"kind":"entry","id":"\#(id)"}]},{"heading":"見出し","words":"文","of":[],"sources":[{"title":"頁","link":"https://example.com/a"}]}],"rest":[{"name":"本","subject":{"kind":"deed","id":"\#(id)"}}],"isRead":true}]}"#
    let read = try JSONDecoder().decode(DaysFile.self, from: Data(file.utf8))
    let uuid = try #require(UUID(uuidString: id))
    let page = DayPage(
      day: "2026-12-28", title: "題",
      parts: [
        .init(heading: nil, words: "文", of: [.init(.entry, uuid)]),
        .init(
          heading: "見出し", words: "文",
          sources: [.init(title: "頁", link: try #require(URL(string: "https://example.com/a")))]),
      ],
      rest: [.init(name: "本", subject: .init(.deed, uuid))], isRead: true)
    #expect(read.pages == [page])
    #expect(try JSONDecoder().decode(DaysFile.self, from: JSONEncoder().encode(read)) == read)
  }
}
