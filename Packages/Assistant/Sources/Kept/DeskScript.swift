import Foundation

/// The scripts of the server that this iPhone runs too, each apart, since they name things of their own alike.
public nonisolated struct DeskScript: Sendable {
  /// Leaves `openDesk`, which takes the cards and what tells how far two are apart.
  let source: String

  public init(cards: String, engine: String, screens: String) {
    let bare = { (script: String) in script.replacing(/(?m)^export[ ]/, with: "") }
    // JavaScriptCore has no structuredClone.
    source = """
      const openDesk = (() => {
      const screens = (() => {
      const engine = (() => {
      const structuredClone = (x) => JSON.parse(JSON.stringify(x));
      \(bare(engine))
      return { begin, work, set, inputs, parts, pressed, stepsFor, traced, Unreadable };
      })();
      \(bare(screens))
      return screensWith(engine);
      })();
      \(bare(cards))
      return (given, distanceOf) => open(given, distanceOf, screens);
      })();

      """
  }

  /// Draws a screen that was kept, again at every press: `open` takes the cards, the design, and what `left` told last.
  public var drawing: String {
    source + """
      let desk, design, now;
      const told = (drawn) => {
        if (drawn.failed !== undefined) return JSON.stringify({ failed: drawn.failed });
        now = drawn.state;
        return JSON.stringify({ view: drawn.view });
      };
      var open = (given, kept, was) => {
        desk = openDesk(JSON.parse(given), () => undefined);
        design = kept;
        return told(desk.draw(design, was ? JSON.parse(was) : undefined));
      };
      var press = (name, key, to) => told(desk.draw(design, now, { bind: { name, key }, now: to }));
      var left = () => JSON.stringify(now);
      """
  }

  /// Works out the number at the head of a pocket: `count` takes the cards, the number as it is kept, and the day it is
  /// worked out for.
  public var counting: String {
    source + """
      var count = (given, kept, on) =>
        JSON.stringify(openDesk(JSON.parse(given), () => undefined).count(kept, on));
      """
  }
}
