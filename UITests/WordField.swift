import XCTest

extension XCUIApplication {
  /// Where the person writes. It grows with its lines, so it is no text field to the test.
  var wordField: XCUIElement {
    descendants(matching: .any).matching(identifier: "wordField").firstMatch
  }
  /// Brings what is in the open pocket to rest above the field at its foot, where there is one. What lies behind the
  /// field counts as one that can be hit, and yet the field takes the tap.
  func raise(_ element: XCUIElement, _ words: String) {
    XCTAssertTrue(element.comes(within: 15), words)
    // The name of what is asked about stands above the field, on the same glass.
    let foot = wordField.exists ? wordField.frame.minY - 60 : frame.maxY
    for _ in 0..<5 {
      XCTAssertTrue(element.rests(within: 5), words)
      if element.frame.maxY < foot { break }
      swipeUp(velocity: .slow)
    }
  }
}
