import XCTest

extension XCUIElement {
  /// Looks at once, and then often. XCTest's own wait looks for the first time only after a second.
  func comes(within seconds: Double) -> Bool { turns(within: seconds) { exists } }
  /// A tap goes to where the element was when it was looked up, so one still moving is missed.
  func canBeHit(within seconds: Double) -> Bool {
    let end = Date.now.addingTimeInterval(seconds)
    return rests(within: seconds)
      && turns(within: end.timeIntervalSinceNow) { isHittable } && rests(within: seconds)
  }
  /// Whether it has stopped moving. Asking a moving one if it can be hit can fail the test.
  func rests(within seconds: Double) -> Bool {
    var before: CGRect?
    return turns(within: seconds) {
      let now = (try? snapshot())?.frame
      defer { before = now }
      return now?.isEmpty == false && now == before
    }
  }
  /// Typing fails the test until the field has the keyboard.
  func hasKeyboard(within seconds: Double) -> Bool {
    turns(within: seconds) { value(forKey: "hasKeyboardFocus") as? Bool == true }
  }

  private func turns(within seconds: Double, _ done: () -> Bool) -> Bool {
    let end = Date.now.addingTimeInterval(seconds)
    while !done() {
      guard .now < end else { return false }
      Thread.sleep(forTimeInterval: 0.1)
    }
    return true
  }
}
