import Foundation
import Testing

@testable import Kept

struct SiteTests {
  private func site(_ link: String) throws -> Site? { Site(try #require(URL(string: link))) }

  @Test(arguments: [
    ("https://example.com/a", "example.com"), ("https://www.example.com", "example.com"),
    ("http://M.Example.com/b?c", "example.com"), ("https://shop.example.com", "shop.example.com"),
    ("https://wwwexample.com", "wwwexample.com"),
  ])
  func isCalledAsThePersonKnowsIt(link: String, name: String) throws {
    #expect(try site(link)?.name == name)
  }
  @Test(arguments: ["mailto:a@example.com", "file:///a/b", "example.com/a"])
  func isNowhereWithoutAPage(link: String) throws { #expect(try site(link) == nil) }

  @Test func showsItsFirstLetter() throws {
    #expect(try site("https://www.example.com")?.initial == "E")
  }
  @Test func isInstagramOnlyAtItsOwnAddress() throws {
    #expect(try site("https://www.instagram.com/p/a")?.isInstagram == true)
    #expect(try site("https://notinstagram.com/p/a")?.isInstagram == false)
  }

  @Test func keepsItsIconUnderItsName() throws {
    #expect(try site("https://www.example.com/a")?.file == "example.com.icon")
  }
  @Test func neverLeadsToAnotherFolder() throws {
    let link = try #require(URL(string: "https://a%2F..%2Fb/c"))
    #expect(Site(link)?.file.contains("/") != true)
  }

  @Test(arguments: [
    ("https://example.com", "https://www.example.com/a", true),
    ("https://example.com", "https://ja.example.com", true),
    ("https://ja.example.com", "https://example.com", true),
    ("https://short.example", "https://example.com", false),
    ("https://example.com", "https://notexample.com", false),
  ])
  func staysTheSameSiteOnlyUnderItsName(from: String, to: String, isSame: Bool) throws {
    let from = try #require(try site(from)), to = try #require(try site(to))
    #expect(from.isSame(as: to) == isSame)
  }

  @Test func isTooCoarseBelow32() {
    #expect(Site.isFine(width: 32, height: 32))
    #expect(!Site.isFine(width: 31, height: 64))
    #expect(!Site.isFine(width: 64, height: 16))
  }
  @Test func isNotSeenWhenWhiteOnWhite() {
    let white: [UInt8] = [255, 255, 255, 255], yellow: [UInt8] = [255, 230, 0, 255]
    let all = Array(repeating: white, count: 99).flatMap(\.self)
    #expect(!Site.isSeen(onWhite: []))
    #expect(!Site.isSeen(onWhite: all + white))
    #expect(!Site.isSeen(onWhite: all + yellow))
    #expect(Site.isSeen(onWhite: all + yellow + yellow + yellow))
  }
}
