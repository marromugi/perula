import Foundation
import Testing

@testable import Assistant

struct MomentsTests {
  @Test func readsFractionsAndOffsets() throws {
    let moment = Date(timeIntervalSince1970: 1_797_919_200)
    #expect(try Moments().decode("2026-12-22T15:00:00+09:00") == moment)
    #expect(try Moments().decode("2026-12-22T06:00:00Z") == moment)
    #expect(try Moments().decode("2026-12-22T06:00:00.000Z") == moment)
    #expect(throws: (any Error).self) { try Moments().decode("tomorrow") }
  }

  @Test func writesTheTimeOnThePersonsClock() throws {
    let moment = Date(timeIntervalSince1970: 1_797_919_200)
    let written = Moments().encode(moment)
    #expect(try Moments().decode(written) == moment)
    #expect(written.contains(/T\d\d:\d\d:\d\d(Z|[+-]\d\d:\d\d)$/))
    let hour = Calendar.current.component(.hour, from: moment)
    #expect(written.dropFirst(11).prefix(2) == String(format: "%02d", hour))
  }
}
