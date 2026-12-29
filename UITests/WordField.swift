import XCTest

extension XCUIApplication {
  /// Where the person writes. It grows with its lines, so it is no text field to the test.
  var wordField: XCUIElement {
    descendants(matching: .any).matching(identifier: "wordField").firstMatch
  }
}
