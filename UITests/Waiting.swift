import XCTest

extension XCUIElement {
  /// Looks at once, and then often. XCTest's own wait looks for the first time only after a second.
  func comes(within seconds: Double) -> Bool { turns(\.exists, within: seconds) }
  func canBeHit(within seconds: Double) -> Bool { turns(\.isHittable, within: seconds) }

  private func turns(_ what: KeyPath<XCUIElement, Bool>, within seconds: Double) -> Bool {
    let end = Date.now.addingTimeInterval(seconds)
    while !self[keyPath: what] {
      guard .now < end else { return false }
      Thread.sleep(forTimeInterval: 0.1)
    }
    return true
  }
}
