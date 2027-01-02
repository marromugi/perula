import CryptoKit
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest

/// Sora shows things to Yuki and Ao. The three take turns on one simulator, with one server between them.
@MainActor final class AudienceTests: XCTestCase {
  private let app = XCUIApplication()
  private var server: StubServer!
  private var folder: URL!
  private let run = UUID().uuidString.prefix(8)

  override func setUp() async throws {
    continueAfterFailure = false
    server = try StubServer()
    app.launchEnvironment = ["PERULA_HOME": "1", "PERULA_SERVER": await server.start()]
    folder = URL.temporaryDirectory.appending(path: "\(run)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Samples.copy(to: folder.appending(path: "sora"))
    try know("sora", ["sora-yuki": "ゆき", "sora-ao": "あお"])
    try know("yuki", ["sora-yuki": "ソラ"])
    try know("ao", ["sora-ao": "ソラ"])
    try know("alone", [:])
    server.connect("sora-yuki", ["sora", "yuki"])
    server.connect("sora-ao", ["sora", "ao"])
  }
  override func tearDown() async throws { server.stop() }

  /// The keys are made up, and the same on both sides.
  private func know(_ person: String, _ others: [String: String]) throws {
    let place = folder.appending(path: person)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    let companions = others.sorted { $0.key > $1.key }.enumerated().map { index, other in
      [
        "id": other.key, "name": other.value, "at": 788_000_000 + index, "seen": 0,
        "isGone": false, "outbox": [Any](),
      ] as [String: Any]
    }
    let keys = others.keys.map { name in
      (
        name,
        [
          "bytes": Data((name + String(repeating: "-", count: 32)).utf8.prefix(32))
            .base64EncodedString()
        ]
      )
    }
    for (name, what) in [
      ("together", ["companions": companions, "spaces": [Any](), "leaving": [Any]()]),
      ("keys", ["keys": Dictionary(uniqueKeysWithValues: keys)]),
    ] as [(String, [String: Any])] {
      try JSONSerialization.data(withJSONObject: what).write(
        to: place.appending(path: "\(name).json"))
    }
  }
  private func be(
    _ person: String, _ name: String, _ language: String = "ja", isHanding: Bool = false
  ) {
    app.terminate()
    app.launchArguments = [
      "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ja" ? "ja_JP" : "en_US",
      "-maySend-words", "<true/>", "-maySend-collected-looked-up", "<true/>",
      "-maySend-records", "<true/>", "-maySend-todos", "<true/>",
      "-maySend-plans-in-talk", "<false/>",
      "-maySend-receipts", "<true/>", "-maySend-pictures", isHanding ? "<true/>" : "<false/>",
      "-myName", name,
    ]
    app.launchEnvironment["PERULA_TOKEN"] = person
    app.launchEnvironment["PERULA_AS"] = "\(run)-\(person)"
    app.launchEnvironment["PERULA_FILES"] = folder.appending(path: person).path
    app.launch()
    XCTAssertTrue(app.wordField.comes(within: 20))
    if !isHanding {
      press(language == "ja" ? "メニュー" : "Menu")
      choose(language == "ja" ? "すべてのポケット" : "All Pockets")
    }
  }
  private func any(_ words: String) -> XCUIElement {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
    ).firstMatch
  }
  private func shows(_ words: String, _ time: Double = 15) {
    XCTAssertTrue(any(words).comes(within: time), words)
  }
  /// A row of an open menu. While it opens, its rows are there and yet can't be hit, and a swipe closes it.
  private func choose(_ words: String) {
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    XCTAssertTrue(row.comes(within: 10), words)
    _ = row.canBeHit(within: 5)
    row.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
  }
  private func press(_ words: String) {
    let button = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "(label CONTAINS %@ OR value CONTAINS %@) AND elementType IN %@", words, words,
        [XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.switch.rawValue])
    ).firstMatch
    XCTAssertTrue(button.comes(within: 15), words)
    // A menu still opening closes when swiped.
    _ = button.canBeHit(within: 2)
    for _ in 0..<5 where !button.isHittable || isUnderField(button) {
      app.swipeUp(velocity: .slow)
      _ = button.rests(within: 5)
    }
    button.tap()
  }
  /// The field lies over what is in a pocket, and takes the taps meant for it.
  /// Its frame is that of the words alone, and the glass goes on around them.
  private func isUnderField(_ button: XCUIElement) -> Bool {
    let field = app.wordField
    return field.exists && field.isHittable && button.frame.midY > field.frame.minY - 60
  }
  private func shot(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    (shot.name, shot.lifetime) = (name, .keepAlways)
    add(shot)
  }
  private func waits(for person: String, _ count: Int) {
    let end = Date.now.addingTimeInterval(15)
    while server.waiting(for: person) < count, .now < end { sleep(1) }
    XCTAssertGreaterThanOrEqual(server.waiting(for: person), count, person)
  }
  private func may(_ name: String, _ what: String) {
    app.segmentedControls["access \(name)"].buttons[what].tap()
  }

  /// Shows a project to one person, with what is in it already.
  private func share(
    _ project: String, _ name: String, _ what: String
  ) {
    press(project)
    press("未公開")
    may(name, what)
    decide()
  }
  private func decide() {
    press("これで決める")
    XCTAssertTrue(app.buttons["これで決める"].waitForNonExistence(timeout: 10))
  }
  /// Changes what Sora's iPhone starts from.
  private func rewrite(_ file: String, _ change: (inout [String: Any]) -> Void) throws {
    let url = folder.appending(path: "sora/\(file).json")
    var all = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    change(&all)
    try JSONSerialization.data(withJSONObject: all).write(to: url)
  }
  private func alter(_ person: String, _ file: String, _ old: String, _ new: String) throws {
    let url = folder.appending(path: "\(person)/\(file).json")
    let all = try String(contentsOf: url, encoding: .utf8)
    XCTAssertTrue(all.contains(old), old)
    try all.replacing(old, with: new).write(to: url, atomically: true, encoding: .utf8)
  }

  func testAProjectIsSeenByThoseChosen() throws {
    be("sora", "ソラ")
    press("春の結婚式")
    press("未公開")
    shows("自分だけに見えます。")
    may("あお", "見る")
    shows("件と、これから入れるものが見えます。")
    shot("ja-choose")
    decide()
    shows("一部に公開・あお")
    shot("ja-chosen")
    waits(for: "ao", 3)

    be("ao", "あお")
    shows("ソラが見せてくれています")
    shot("ja-seen-all")
    press("ソラが見せてくれています")
    shows("川辺のホール")
    XCTAssertFalse(app.wordField.exists)
    shot("ja-seen")
    press("川辺のホール")
    shows("ソラのまとまりなので、ここでは見るだけです。")
    XCTAssertFalse(any("直す").exists)
    shot("ja-seen-item")

    be("yuki", "ゆき")
    sleep(5)
    XCTAssertFalse(any("春の結婚式").exists)

    // Together with Yuki, too.
    be("sora", "ソラ")
    press("春の結婚式")
    press("一部に公開・あお")
    may("ゆき", "一緒に")
    shot("ja-both")
    press("これで決める")
    shows("ゆきとは一緒に使っています")
    waits(for: "yuki", 3)
    for (language, seen) in [("ja", "にも見えます"), ("en", "can see it, too")] {
      be("sora", "ソラ", language)
      press("春の結婚式")
      press("川辺のホール")
      shows(seen)
      shot("\(language)-item-two")
    }

    be("yuki", "ゆき")
    press("春の結婚式")
    shows("ソラの知り合いにも公開中")
    shot("ja-together")
    press("川辺のホール")
    shows("ソラと、ソラの知り合いにも見えます")
    shot("ja-item-theirs")

    be("sora", "ソラ")
    press("春の結婚式")
    press("一部に公開")
    may("あお", "見せない")
    may("ゆき", "見せない")
    shows("には見えなくなります。もう見たかもしれません。")
    shot("ja-stop")
    decide()
    shows("未公開")
    sleep(5)

    be("ao", "あお")
    sleep(5)
    XCTAssertFalse(any("春の結婚式").exists)
    for sealed in server.kept {
      XCTAssertFalse(sealed.contains("春の結婚式") || sealed.contains("川辺"))
    }
  }

  /// What can't be read here is brought back from what is shared, rather than told of as deleted.
  func testAFileThatCannotBeReadTakesNothingFromTheOther() throws {
    try alter("sora", "arrivals", "788003600", "988003600")
    be("sora", "ソラ")
    share("春の結婚式", "ゆき", "一緒に")
    waits(for: "yuki", 4)

    be("yuki", "ゆき")
    press("春の結婚式")
    shows("川辺のホール")
    shows("式場の下見")

    for _ in 0..<2 {
      app.launchEnvironment["PERULA_BREAK"] = "cards"
      be("sora", "ソラ")
      app.launchEnvironment["PERULA_BREAK"] = nil
      press("春の結婚式")
      shows("川辺のホール")
      shows("式場の下見")
      shows("ゆきとは一緒に使っています")
      sleep(5)

      be("yuki", "ゆき")
      press("春の結婚式")
      sleep(5)
      shows("川辺のホール")
      shows("式場の下見")
      XCTAssertFalse(any("消しました").exists)
    }
  }

  /// Each changes the same thing while the other has not seen it yet. Both changes stay, on both iPhones.
  func testBothChangeWhatTheyUseTogether() throws {
    be("sora", "ソラ")
    share("春の結婚式", "ゆき", "一緒に")
    waits(for: "yuki", 3)

    be("yuki", "ゆき")
    press("春の結婚式")
    press("川辺のホール")
    let name = app.buttons.matching(
      NSPredicate(format: "identifier == 'name' AND label CONTAINS '川辺のホール'")
    ).firstMatch
    XCTAssertTrue(name.comes(within: 10))
    name.tap()
    write("海辺のホール", over: "川辺のホール")
    waits(for: "sora", 1)

    server.mood = .silent
    be("sora", "ソラ")
    press("春の結婚式")
    // Yuki's comes in while Sora is still writing.
    press("川辺のホール")
    press("費用")
    write("90 名で 500 万円", over: "60 名で 380 万円から") {
      server.mood = .answering
      sleep(10)
    }
    shows("海辺のホール")
    shows("90 名で 500 万円")
    shot("ja-both-sora")
    sleep(5)

    be("yuki", "ゆき")
    press("春の結婚式")
    press("海辺のホール")
    shows("90 名で 500 万円")
    shot("ja-both-yuki")
  }
  /// Writes over what was opened to be changed.
  private func write(_ new: String, over old: String, meanwhile: () -> Void = {}) {
    let fields = app.descendants(matching: .any).matching(
      NSPredicate(
        format: "value == %@ AND elementType IN %@", old,
        [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue]))
    let field = fields.firstMatch
    XCTAssertTrue(field.comes(within: 10), old)
    for _ in 0..<5 where !field.isHittable { app.swipeUp(velocity: .slow) }
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.9)).tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + new)
    meanwhile()
    app.buttons["完了"].firstMatch.tap()
  }

  /// A memo reaches the one it is used with, under the name of who wrote it, and only they can change it.
  func testBothWriteMemosOnWhatTheyUseTogether() throws {
    be("sora", "ソラ")
    share("春の結婚式", "ゆき", "一緒に")
    press("川辺のホール")
    // What was there before the memo goes first.
    waits(for: "yuki", 4)
    let before = server.waiting(for: "yuki")
    writeMemo("駅から歩いて5分")
    shows("ゆきにも見えます")
    shot("ja-memo-sora")
    waits(for: "yuki", before + 1)

    be("yuki", "ゆき")
    press("春の結婚式")
    press("川辺のホール")
    app.buttons["memos"].firstMatch.tap()
    shows("駅から歩いて5分")
    showsWriter("ソラ")
    XCTAssertFalse(app.buttons["memoMenu"].exists)
    writeMemo("坂がある")
    shot("ja-memo-yuki")
    waits(for: "sora", 1)

    be("sora", "ソラ")
    press("春の結婚式")
    press("川辺のホール")
    app.buttons["memos"].firstMatch.tap()
    shows("坂がある")
    showsWriter("ゆき")
    sleep(2)
    shot("ja-memo-both")
    // The words the sample came with are the person's own too.
    let menus = app.buttons.matching(identifier: "memoMenu").allElementsBoundByIndex.map(\.frame)
    XCTAssertEqual(menus.count, 2)
    for (words, isOwn) in [("駅から歩いて5分", true), ("見学したい", true), ("坂がある", false)] {
      let line = app.staticTexts[words].firstMatch.frame
      XCTAssertEqual(menus.contains { $0.minY < line.midY && line.midY < $0.maxY }, isOwn, words)
    }
  }
  /// What was written while only the person could see it is shown to the other once they say so.
  func testWhatWasWrittenBeforeIsHeldBack() throws {
    server.mood = .silent
    be("sora", "ソラ")
    share("春の結婚式", "ゆき", "一緒に")
    shows("ゆきには、まだ届いていません")
    press("川辺のホール")
    writeMemo("前に書いたこと")
    app.terminate()
    // As a version before this one left it.
    try forgetWhatIsHeldBack()
    server.mood = .answering
    be("sora", "ソラ")
    waits(for: "yuki", 3)

    be("yuki", "ゆき")
    press("春の結婚式")
    press("川辺のホール")
    app.buttons["memos"].firstMatch.tap()
    sleep(5)
    XCTAssertFalse(any("前に書いたこと").exists)

    be("sora", "ソラ")
    press("春の結婚式")
    press("川辺のホール")
    app.buttons["memos"].firstMatch.tap()
    shows("ゆきにはまだ見えません")
    app.raise(any("ゆきにも見せる"), "ゆきにも見せる")
    shot("ja-memo-held")
    press("ゆきにも見せる")
    XCTAssertTrue(any("ゆきにはまだ見えません").waitForNonExistence(timeout: 10))
    shows("ゆきにも見えます")
    shot("ja-memo-shown")
    waits(for: "yuki", 1)

    be("yuki", "ゆき")
    press("春の結婚式")
    press("川辺のホール")
    app.buttons["memos"].firstMatch.tap()
    shows("前に書いたこと")
  }
  /// The sheet goes once the memo is kept. Until then the words are on the screen without being written anywhere.
  private func keepMemo() {
    let keep = app.buttons["keepMemo"].firstMatch
    XCTAssertTrue(keep.canBeHit(within: 10))
    keep.tap()
    XCTAssertTrue(app.textViews["memo"].waitForNonExistence(timeout: 10))
  }
  /// On the line of a memo, after the time it was written at.
  private func showsWriter(_ name: String) {
    let line = app.descendants(matching: .any).matching(
      NSPredicate(format: "label LIKE %@", "*:*\(name)"))
    XCTAssertTrue(line.firstMatch.waitForExistence(timeout: 10), name)
  }
  /// On the thing that is open.
  private func writeMemo(_ words: String) {
    app.buttons["memos"].firstMatch.tap()
    let write = app.buttons["writeMemo"].firstMatch
    XCTAssertTrue(write.comes(within: 10))
    write.tap()
    let editor = app.textViews["memo"]
    XCTAssertTrue(editor.comes(within: 10))
    editor.typeText(words)
    keepMemo()
    shows(words)
  }
  /// The app's files lie beside the test's own.
  private func forgetWhatIsHeldBack() throws {
    let apps = URL(filePath: NSHomeDirectory()).deletingLastPathComponent()
    var count = 0
    for app in try FileManager.default.contentsOfDirectory(
      at: apps, includingPropertiesForKeys: nil)
    {
      let support = app.appending(path: "Library/Application Support")
      let name = try? String(contentsOf: support.appending(path: "name"), encoding: .utf8)
      guard name == "\(run)-sora" else { continue }
      let file = support.appending(path: "together.json")
      var all = try XCTUnwrap(
        JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
      let spaces = try XCTUnwrap(all["spaces"] as? [[String: Any]])
      all["spaces"] = spaces.map { $0.filter { !["heldBack", "theirMemos"].contains($0.key) } }
      try JSONSerialization.data(withJSONObject: all).write(to: file)
      count += spaces.count
    }
    XCTAssertEqual(count, 1)
  }

  /// Only the person's where it was, a thing is so where it is moved to from a talk.
  func testWhatIsOnlyMineStaysSoWhenItIsMoved() throws {
    try alter("sora", "projects", "\"isPutAway\":true", "\"isPutAway\":false")
    // Two memos, which reach the others without being read first.
    try alter(
      "sora", "kept", #"{"tries":0,"state":"waiting","#,
      #"{"tries":0,"state":"settled","text":"持ち物を書く","filed":{"kind":"メモ","facts":[],"project":"AAAAAAAA-0000-4000-8000-000000000001"},"#
    )
    // A talk from before the agent, whose button still does what it says.
    try alter(
      "sora", "talks", #""AAAAAAAA-0000-4000-8000-000000000010",3]"#,
      #""AAAAAAAA-0000-4000-8000-000000000010",3,"AAAAAAAA-0000-4000-8000-000000000012",4,"AAAAAAAA-0000-4000-8000-000000000013",5]"#
    )
    try alter(
      "sora", "talks", #"{"id":4,"kind":{"note":{"_0":"元に戻したよ"}}}"#,
      #"{"id":5,"kind":{"answer":{"_0":[{"piece":{"_0":{"type":"piece","view":{"part":"card","id":"a","children":[{"part":"text","text":"メモ"}]},"buttons":[{"text":"旅行に移す","deed":{"does":"move","groups":[{"to":"夏の旅行","things":["4","5"]}]}}]}}}]}}}"#
    )
    be("sora", "ソラ")
    share("夏の旅行", "あお", "見る")
    be("sora", "ソラ")
    share("春の結婚式", "ゆき", "見る")
    press("席順を考える")
    press("自分だけにします")
    XCTAssertTrue(any("自分だけにします").waitForNonExistence(timeout: 10))
    be("sora", "ソラ")
    press("春の結婚式")
    // The field changes its size as the pocket opens, and is missed until it rests.
    XCTAssertTrue(app.buttons["夏の旅行"].waitForNonExistence(timeout: 10))
    XCTAssertTrue(app.wordField.canBeHit(within: 10))
    app.wordField.tap()
    press("前の続きを話す")
    press("旅行に移す")
    // The other one is for them to see.
    shows("にも見えるようになります")
    app.buttons["入れる"].tap()
    shows("→ 夏の旅行")
    shot("ja-moved")
    sleep(8)

    be("ao", "あお")
    press("ソラが見せてくれています")
    shows("持ち物を書く")
    shot("ja-moved-ao")
    XCTAssertFalse(any("席順を考える").exists)
  }

  // MARK: Pictures

  /// A picture of one colour that says where it was taken, as one from the camera does.
  private func put(
    _ color: UIColor, _ name: String, _ size: CGSize = .init(width: 1600, height: 1200)
  )
    throws
  {
    let form = UIGraphicsImageRendererFormat()
    form.scale = 1
    let image = UIGraphicsImageRenderer(size: size, format: form).image {
      color.setFill()
      $0.fill(CGRect(origin: .zero, size: size))
    }
    let data = NSMutableData()
    let to = try XCTUnwrap(
      CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(
      to, try XCTUnwrap(image.cgImage),
      [
        kCGImagePropertyGPSDictionary: [
          kCGImagePropertyGPSLatitude: 35.6, kCGImagePropertyGPSLatitudeRef: "N",
          kCGImagePropertyGPSLongitude: 139.7, kCGImagePropertyGPSLongitudeRef: "E",
        ],
        kCGImagePropertyExifDictionary: [
          kCGImagePropertyExifDateTimeOriginal: "2026:12:20 18:05:00"
        ],
      ] as CFDictionary)
    XCTAssertTrue(CGImageDestinationFinalize(to))
    XCTAssertTrue(says(data as Data).contains("GPS"))
    let url = folder.appending(path: "sora/\(name)")
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try (data as Data).write(to: url)
  }
  /// What a picture tells beyond what is to be seen in it.
  private func says(_ picture: Data) -> String {
    let source = CGImageSourceCreateWithData(picture as CFData, nil)
    return source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) }.map { "\($0)" } ?? ""
  }
  /// What left the iPhone, opened with the key that is among the app's files, which lie beside the test's own.
  private func opened(_ sealed: Data) throws -> Data {
    let apps = URL(filePath: NSHomeDirectory()).deletingLastPathComponent()
    let paths = try FileManager.default.contentsOfDirectory(
      at: apps, includingPropertiesForKeys: nil)
    for app in paths {
      let file = app.appending(path: "Library/Application Support/together.json")
      guard let data = try? Data(contentsOf: file),
        let all = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      else { continue }
      for picture in all["pictures"] as? [[String: Any]] ?? [] {
        let key = picture["key"] as? [String: Any], bytes = key?["key"] as? [String: Any]
        guard let id = key?["id"] as? String, let words = bytes?["bytes"] as? String,
          let bytes = Data(base64Encoded: words),
          let open = try? ChaChaPoly.open(
            .init(combined: sealed), using: .init(data: bytes),
            authenticating: Data("picture \(id)".utf8))
        else { continue }
        return open
      }
    }
    return try XCTUnwrap(nil, "no key opens it")
  }
  /// How much of the screen is of about this colour.
  private func share(of color: (Int, Int, Int)) -> Double {
    guard let image = app.screenshot().image.cgImage else { return 0 }
    let side = 60
    var bytes = [UInt8](repeating: 0, count: side * side * 4)
    bytes.withUnsafeMutableBytes {
      CGContext(
        data: $0.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(
          image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    let near = stride(from: 0, to: bytes.count, by: 4).count {
      abs(Int(bytes[$0]) - color.0) < 60 && abs(Int(bytes[$0 + 1]) - color.1) < 60
        && abs(Int(bytes[$0 + 2]) - color.2) < 60
    }
    return Double(near) / Double(side * side)
  }
  private let red = (230, 20, 20)
  private func isRed(_ isRed: Bool, _ time: Double = 20) {
    let end = Date.now.addingTimeInterval(time)
    while (share(of: red) > 0.01) != isRed, .now < end { sleep(1) }
    XCTAssertEqual(share(of: red) > 0.01, isRed)
  }
  private func lies(_ count: Int) {
    let end = Date.now.addingTimeInterval(20)
    while server.pictures.count != count, .now < end { sleep(1) }
    XCTAssertEqual(server.pictures.count, count)
  }

  func testPicturesComeToThoseWhoSeeThem() throws {
    let color = UIColor(red: 0.9, green: 0.08, blue: 0.08, alpha: 1)
    try put(color, "kept/a.jpg")
    be("sora", "ソラ")
    share("春の結婚式", "あお", "見る")
    lies(1)
    let left = try XCTUnwrap(server.pictures.first?.sealed)
    XCTAssertEqual(says(left), "", "it can be read on the server")
    let told = says(try opened(left))
    XCTAssertTrue(told.contains("PixelWidth = 1400"), told)
    XCTAssertFalse(told.contains("GPS") || told.contains("DateTimeOriginal"), told)

    be("ao", "あお")
    press("ソラが見せてくれています")
    shows("川辺のホール")
    isRed(true)
    shot("ja-picture-seen")
    press("川辺のホール")
    isRed(true)
    shot("ja-picture-seen-item")

    // Kept to themself, it goes from the server and from who saw it.
    be("sora", "ソラ")
    press("春の結婚式")
    press("川辺のホール")
    press("自分だけにします")
    lies(0)
    be("ao", "あお")
    press("ソラが見せてくれています")
    sleep(5)
    XCTAssertFalse(any("川辺のホール").exists)
    isRed(false)

    // Shown again, it goes there again.
    be("sora", "ソラ")
    press("春の結婚式")
    press("川辺のホール")
    press("にも見せる")
    lies(1)
  }

  func testAPictureStaysWithWhoeverUsedItToo() throws {
    try put(UIColor(red: 0.9, green: 0.08, blue: 0.08, alpha: 1), "kept/a.jpg")
    server.isFull = true
    be("sora", "ソラ")
    share("春の結婚式", "ゆき", "一緒に")
    shows("写真の置き場がいっぱいです。新しい写真は、まだ届いていません")
    shot("ja-picture-full")
    be("sora", "ソラ", "en")
    press("春の結婚式")
    shows("There's no room for more photos. New ones haven't been shared yet.")
    shot("en-picture-full")
    press("Some people")
    shows("Photos are shared too.")
    shot("en-picture-note")

    be("yuki", "ゆき")
    press("春の結婚式")
    shows("川辺のホール")
    shows("読み込んでいます")
    shot("ja-picture-coming")
    be("yuki", "ゆき", "en")
    press("春の結婚式")
    shows("Loading…")
    shot("en-picture-coming")

    server.isFull = false
    be("sora", "ソラ")
    lies(1)
    press("春の結婚式")
    press("一部に公開")
    may("ゆき", "見せない")
    press("これで決める")
    sleep(5)
    // Over before Yuki came back, the picture is there for her still, also when the server can't give it at first.
    server.isFailing = true
    be("yuki", "ゆき")
    press("春の結婚式")
    shows("川辺のホール")
    sleep(8)
    lies(1)
    server.isFailing = false
    isRed(true)
    shot("ja-picture-together")
    lies(0)
    be("yuki", "ゆき")
    press("春の結婚式")
    isRed(true)
  }

  /// An earlier version could show only what was put in from then on. All of it is shown now.
  func testWhatAnEarlierVersionKeptBackIsShown() throws {
    let wedding = "AAAAAAAA-0000-4000-8000-000000000001"
    let hall = "AAAAAAAA-0000-4000-8000-000000000010"
    let key = ["bytes": Data(repeating: 7, count: 32).base64EncodedString()]
    try rewrite("keys") { all in
      var keys = all["keys"] as? [String: Any] ?? [:]
      keys["early"] = key
      all["keys"] = keys
    }
    try rewrite("together") { all in
      var companions = all["companions"] as? [[String: Any]] ?? []
      for index in companions.indices where companions[index]["id"] as? String == "sora-ao" {
        companions[index]["outbox"] = [
          [
            "id": "early-offer", "space": "early", "key": key, "project": wedding,
            "name": "春の結婚式", "isViewing": true,
          ] as [String: Any]
        ]
      }
      all["companions"] = companions
      all["spaces"] = [
        [
          "id": "early", "companion": "sora-ao", "project": wedding, "hidden": [hall],
          "isMade": false, "isHosted": true, "isEnded": false, "isViewing": true, "seen": 0,
          "outbox": [Any](), "replica": ["me": "sora", "clock": 0, "items": [String: Any]()],
        ] as [String: Any]
      ]
      all["audiences"] = [
        [
          "id": wedding, "isForAll": false, "leftOut": [Any](), "isAll": false, "before": [hall],
          "onlyMe": [Any](),
        ] as [String: Any]
      ]
    }
    be("sora", "ソラ")
    waits(for: "ao", 3)

    be("ao", "あお")
    press("ソラが見せてくれている")
    shows("川辺のホール")
  }

  func testReceiptsAreSeenOnlyByWhoItIsUsedWith() throws {
    try put(UIColor(red: 0.9, green: 0.08, blue: 0.08, alpha: 1), "notebooks/r.jpg")
    be("sora", "ソラ")
    press("2,480")
    app.buttons["audience"].tap()
    may("あお", "見る")
    press("これで決める")
    shows("一部に公開・あお")
    waits(for: "ao", 2)
    sleep(5)
    XCTAssertTrue(server.pictures.isEmpty)
    app.buttons["audience"].tap()
    may("ゆき", "一緒に")
    shows("レシートの写真は、一緒に使う人にだけ届きます。")
    shot("ja-picture-note-book")
    press("これで決める")
    lies(1)

    be("ao", "あお")
    press("ソラが見せてくれています")
    press("マルヤマ")
    sleep(5)
    isRed(false)
    XCTAssertFalse(any("読み込んでいます").exists)

    be("yuki", "ゆき")
    press("ソラと一緒")
    press("マルヤマ")
    shows("合計")
    // The picture lies below what was read from it.
    app.swipeUp()
    isRed(true)
    shot("ja-picture-receipt")
  }

  func testANotebookIsSeenByThoseChosen() throws {
    be("sora", "ソラ")
    press("2,480")
    app.buttons["audience"].tap()
    may("ゆき", "一緒に")
    press("これで決める")
    shows("一部に公開・ゆき")
    waits(for: "yuki", 2)

    be("ao", "あお")
    sleep(5)
    XCTAssertFalse(any("ソラが見せてくれています").exists)

    be("sora", "ソラ")
    press("2,480")
    app.buttons["audience"].tap()
    may("あお", "見る")
    press("これで決める")
    shows("一部に公開・")
    shot("ja-notebook")
    waits(for: "ao", 2)

    // Yuki stands beside the person from the start, and Ao only once she is added.
    press("マルヤマ")
    press("分け方を変える")
    shows("だれの分か、押して分けてください")
    shows("にも見えます。")
    shot("ja-split")
    press("あおも足す")
    XCTAssertTrue(any("あおも足す").waitForNonExistence(timeout: 5))
    shot("ja-split-added")
    decide()
    shows("元に戻す")
    XCTAssertFalse(server.requests.contains { $0.contains("tools") })

    be("ao", "あお")
    press("ソラが見せてくれています")
    press("マルヤマ")
    shows("ソラのノートなので、ここでは見るだけです。")
    shot("ja-notebook-seen")

    be("yuki", "ゆき")
    press("ソラと一緒")
    press("マルヤマ")
    shows("ソラが入れました")
    shot("ja-notebook-together")
    press("やめる")
    shows("見るだけの人: あお")
    shot("ja-notebook-theirs")

    app.launchEnvironment["PERULA_BREAK"] = "cards"
    be("sora", "ソラ")
    app.launchEnvironment["PERULA_BREAK"] = nil
    shows("2,480")
    sleep(5)
    be("yuki", "ゆき")
    press("ソラと一緒")
    sleep(5)
    shows("マルヤマ")

    // Then to nobody.
    be("sora", "ソラ")
    press("2,480")
    app.buttons["audience"].tap()
    may("あお", "見せない")
    may("ゆき", "見せない")
    sleep(1)
    shot("ja-notebook-stop")
    decide()
    shows("未公開")
    sleep(5)
    be("ao", "あお")
    sleep(5)
    XCTAssertFalse(any("ソラが見せてくれています").exists)
  }

  /// Hands over a receipt that Claude reads without a doubt.
  private func hand(_ shop: String, _ amount: String) {
    read(shop, amount)
    // It lies in the field at the foot, and a swipe there would open the pockets.
    choose("写真を渡す")
    press("写真を選ぶ")
    if !app.buttons["写真を選ぶ"].firstMatch.waitForNonExistence(timeout: 2) { press("写真を選ぶ") }
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(
      boundBy: 1)
    if allow.comes(within: 3), allow.canBeHit(within: 5) { allow.tap() }
  }
  private func read(_ shop: String, _ amount: String) {
    server.give(
      "/v1/notebook-readings",
      #"{"does":"write","notebook":{"name":"会計","template":"money","fields":[{"name":"店","type":"place"},{"name":"日時","type":"moment"},{"name":"合計","type":"money"}]},"values":[{"field":"店","value":"\#(shop)","source":"written"},{"field":"日時","value":"\#(Samples.begun(at: "00:03"))","source":"written"},{"field":"合計","value":"\#(amount)","source":"written"}],"items":[{"name":"ランチ","amount":"\#(amount)"}]}"#
    )
  }
  /// Sora uses the notebook of receipts together with Yuki.
  private func shareReceipts() {
    be("sora", "ソラ")
    press("2,480")
    app.buttons["audience"].tap()
    may("ゆき", "一緒に")
    press("これで決める")
    shows("一部に公開・ゆき")
  }
  func testWordsAreShownBeforeOthersSeeThem() throws {
    shareReceipts()
    be("sora", "ソラ", isHanding: true)
    read("カフェ ソラ", "2000 JPY")
    app.wordField.tap()
    app.typeText("カフェ ソラで2000円\n")
    shows("これで残しますか？")
    shows("ゆきにも見えます")
    shot("ja-words-seen")
  }
  /// It can't be told who sees the notebook, so it is taken for one that others see.
  func testAsksWhileItIsNotKnownWhoSeesIt() throws {
    app.launchEnvironment["PERULA_PICTURE"] = try HandedTests.receipt().path
    try FileManager.default.removeItem(at: folder.appending(path: "sora/handed.json"))
    app.launchEnvironment["PERULA_BREAK"] = "together"
    be("sora", "ソラ", isHanding: true)
    hand("ビストロ ハル", "2480 JPY")
    shows("これで残しますか？")
    XCTAssertFalse(any("会計ノートの新しい記録").exists)
  }
  func testAReceiptIsShownBeforeOthersSeeIt() throws {
    app.launchEnvironment["PERULA_PICTURE"] = try HandedTests.receipt().path
    // The sample files hold pictures that are asked about too.
    try FileManager.default.removeItem(at: folder.appending(path: "sora/handed.json"))
    shareReceipts()
    be("sora", "ソラ", isHanding: true)
    hand("ビストロ ハル", "2480 JPY")
    shows("これで残しますか？")
    shows("ビストロ ハル")
    shows("ランチ ¥2,480")
    shows("ゆきにも見えます")
    shows("写真は、一緒に使う人にだけ届きます。")
    shot("ja-is-seen")
    press("直す")
    shows("ゆきにも見えます")
    press("自分だけ")
    shot("ja-is-seen-only-mine")
    press("これで残す")
    XCTAssertTrue(any("これで残しますか？").waitForNonExistence(timeout: 10))

    be("sora", "ソラ", isHanding: true)
    // This one is answered on its notification.
    server.delay = 20
    hand("カフェ ソラ", "2000 JPY")
    XCUIDevice.shared.press(.home)
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let notice = board.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS 'これで残しますか？'")
    ).firstMatch
    XCTAssertTrue(notice.comes(within: 60))
    XCTAssertTrue(
      server.pictures.isEmpty, "a picture went before a yes, or one that is only the person's")
    let banner = XCTAttachment(screenshot: board.screenshot())
    (banner.name, banner.lifetime) = ("ja-is-seen-banner", .keepAlways)
    add(banner)
    notice.press(forDuration: 1.5)
    let keep = board.buttons["残す"].firstMatch
    XCTAssertTrue(keep.comes(within: 10))
    let shot = XCTAttachment(screenshot: board.screenshot())
    (shot.name, shot.lifetime) = ("ja-is-seen-notice", .keepAlways)
    add(shot)
    // Who will see it, and all of what they will, are read above the button.
    for words in ["ゆきにも見えます", "写真は、一緒に使う人にだけ届きます。", "カフェ ソラ", "ランチ ¥2,000"] {
      let line = board.descendants(matching: .staticText).matching(
        NSPredicate(format: "label CONTAINS %@", words)
      ).firstMatch
      XCTAssertTrue(line.exists && line.frame.maxY <= keep.frame.minY, words)
    }
    keep.tap()
    if !keep.waitForNonExistence(timeout: 3) { keep.tap() }
    server.delay = 0
    app.activate()
    XCTAssertTrue(app.wordField.comes(within: 20))
    XCTAssertFalse(any("これで残しますか？").exists)
    lies(1)

    be("yuki", "ゆき")
    press("ソラと一緒")
    shows("カフェ ソラ")
    XCTAssertFalse(any("ビストロ ハル").exists)
    // The handed picture came along with it.
    press("カフェ ソラ")
    shows("ランチ")
    XCTAssertTrue(any("読み込んでいます").waitForNonExistence(timeout: 20))
    sleep(2)
    self.shot("ja-handed-picture-seen")
  }
  func testSaysWhatHasNotReachedTheOthers() throws {
    for (language, project, view, decide, change, none, yet, still) in [
      (
        "ja", "未公開", "見る", "これで決める", "一部に公開・", "見せない",
        "には、まだ届いていません", "には、まだ見えています"
      ),
      (
        "en", "Private", "Can view", "Done", "Some people ·", "Hidden",
        "This hasn't reached", "can still see this"
      ),
    ] {
      let person = "sora-\(language)"
      try FileManager.default.copyItem(
        at: folder.appending(path: "sora"), to: folder.appending(path: person))
      server.connect("sora-yuki", [person, "yuki"])
      server.connect("sora-ao", [person, "ao"])
      be(person, "ソラ", language)
      press("春の結婚式")
      server.mood = .silent
      press(project)
      may("あお", view)
      shot("\(language)-choose-offline")
      app.buttons[decide].tap()
      shows(yet)
      shot("\(language)-not-reached")
      server.mood = .answering
      XCTAssertTrue(any(yet).waitForNonExistence(timeout: 15))
      sleep(5)
      server.mood = .silent
      press(change)
      may("あお", none)
      app.buttons[decide].tap()
      shows(still)
      shot("\(language)-still-seen")
      server.mood = .answering
      XCTAssertTrue(any(still).waitForNonExistence(timeout: 15))
    }
  }

  /// Taken back before the other opened the app, it never reaches them, though the server lets them read it.
  func testWhatWasTakenBackUnopenedIsNotTheirs() throws {
    be("sora", "ソラ")
    press("春の結婚式")
    press("未公開")
    may("ゆき", "一緒に")
    decide()
    waits(for: "yuki", 3)
    press("一部に公開")
    may("ゆき", "見せない")
    shows("ゆきには、もう届かなくなります。いまあるものは、ゆきの iPhone にも残ります。")
    shot("ja-stop-editor")
    decide()
    shows("未公開")
    sleep(5)

    be("yuki", "ゆき")
    sleep(6)
    XCTAssertFalse(any("春の結婚式").exists)
    XCTAssertFalse(any("川辺のホール").exists)
  }

  /// A talk with the agent alone becomes one with Yuki. The agent answers only when it is called.
  func testTalksWithSomeoneAskedIn() throws {
    let answer = { (words: String) in
      { @Sendable (_: Data) in
        [
          #"{"type":"words","words":"\#(words)"}"#,
          #"{"type":"end","made":"[]"}"#,
        ]
      }
    }
    server.give(
      "/v1/turns", steps: [answer("梅の庭は、朝がすいています。"), answer("土曜は、九時に開きます。")])
    let write = { (words: String) in
      let field = self.app.descendants(matching: .any).matching(
        NSPredicate(
          format: "elementType IN %@ AND placeholderValue CONTAINS 'みんなに話す'",
          [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue])
      ).firstMatch
      XCTAssertTrue(field.comes(within: 10))
      field.tap()
      field.typeText(words)
      self.app.buttons["送る"].firstMatch.tap()
    }
    be("sora", "ソラ", isHanding: true)
    app.wordField.tap()
    app.wordField.typeText("いつすいてる？\n")
    shows("朝がすいています")
    press("人を招く")
    press("ゆき")
    press("最初から見せる")
    shot("ja-room-invite")
    app.buttons["招く"].firstMatch.tap()
    shows("招待中: ゆき")
    write("土曜はどう？")
    shows("土曜はどう？")
    shot("ja-room-alone")
    waits(for: "yuki", 1)

    be("yuki", "ゆき", isHanding: true)
    shows("ソラから、会話に招かれています")
    shot("ja-room-line")
    press("ソラから、会話に招かれています")
    shot("ja-room-invited")
    app.buttons["入る"].firstMatch.tap()
    shows("朝がすいています")
    shows("土曜はどう？")
    write("行けるよ")
    shows("行けるよ")
    XCTAssertEqual(server.sent(to: "/v1/turns").count, 1)
    shot("ja-room-guest")
    sleep(3)

    be("sora", "ソラ", isHanding: true)
    shows("ゆきから、新しい言葉が届いています")
    press("ゆきから、新しい言葉が届いています")
    shows("行けるよ")
    write("@perula 土曜は何時から？")
    shows("九時に開きます")
    shot("ja-room-called")
    let sent = try XCTUnwrap(
      JSONSerialization.jsonObject(with: try XCTUnwrap(server.sent(to: "/v1/turns").last))
        as? [String: Any])
    let company = try XCTUnwrap(sent["company"] as? [String: Any])
    XCTAssertEqual(company["others"] as? [String], ["ゆき"])
    XCTAssertFalse((sent["overview"] as? String ?? "").contains("春の結婚式"))
    sleep(3)

    be("yuki", "ゆき", isHanding: true)
    press("ソラから、新しい言葉が届いています")
    shows("九時に開きます")
    XCTAssertFalse(server.kept.joined().contains("土曜"))
  }

  func testOffersToConnectWhenThereIsNobody() throws {
    try FileManager.default.removeItem(at: folder.appending(path: "alone"))
    try FileManager.default.copyItem(
      at: folder.appending(path: "sora"), to: folder.appending(path: "alone"))
    try know("alone", [:])
    be("alone", "ソラ")
    press("春の結婚式")
    press("未公開")
    shows("まだ、だれともつながっていません")
    shot("ja-nobody")
    press("知り合いとつながる")
    shows("相手に見える、あなたの名前")
  }
}
