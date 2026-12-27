import { describe, expect, it } from "vitest";
import {
  begin,
  fill,
  inputs,
  parts,
  set,
  shares,
  stepsFor,
  Unreadable,
  work,
  type World,
} from "../src/tool/engine.mjs";

const DATA = {
  items: [
    { id: "milk", name: "牛乳", price: 238 },
    { id: "beer", name: "ビール", price: 1280 },
    { id: "soap", name: "石けん", price: 482 },
  ],
  people: [
    { id: "me", name: "自分" },
    { id: "yuki", name: "ゆき" },
    { id: "mio", name: "ミオ" },
  ],
  total: 1900,
};
const world = (state: unknown = {}, data: Record<string, unknown> = DATA): World => ({
  data,
  state: begin(state, data),
});
const said = (expression: string, state: unknown = {}) => fill(`{${expression}}`, world(state), {});

describe("dividing money", () => {
  it.each([
    [100, [1, 1, 1], [34, 33, 33]],
    [1900, [759, 1241], [721, 1179]],
    [10, [0, 5], [0, 10]],
    [10, [0, 0], [0, 0]],
    [1, [1, 1], [1, 0]],
  ])("shares %i by %j in whole parts that add up", (total, weights, wanted) => {
    expect(shares(total, weights)).toEqual(wanted);
  });
  it("gives each person's part of the total, a discount on the whole included", () => {
    const state = { who: { per: "items", start: ["me", "yuki"], but: { beer: ["me"] } } };
    const part = (id: string) =>
      said(
        `share(total, q in people, sum(i in items, i.price * has($who[i.id], q.id) / len($who[i.id])), '${id}')`,
        state,
      );
    // Of 2,000 the items come to, 1,640 and 360.
    expect([part("me"), part("yuki"), part("mio")]).toEqual(["1,558", "342", "0"]);
  });
});

describe("reading an expression", () => {
  it.each([
    ["1 + 2 * 3", "7"],
    ["min(i in items, -i.price)", "-1,280"],
    ["0.1 + 0.2 == 0.3", "true"],
    ["[1, 2] == [1, 2] and [1] != [2]", "true"],
    ["yen(0 - 0.4) + num(0 - 0.01)", "0円0"],
    ["'x' + null", "x"],
    ["num(1.5, 200)", "1.5"],
    ["up(0.1 + 0.2, 0.1) * 10", "3"],
    ["share(10, p in people, if(p.id == 'me', 0 - 5, 1), 'me')", "0"],
    ["(1 + 2) * 3 - -1", "10"],
    ["7 / 0 + 7 % 0", "0"],
    ["-1 % 3", "2"],
    ["0.1 + 0.2 <= 0.3 and 0.3 >= 0.1 + 0.2", "true"],
    ["0.1 + 0.2 > 0.3 or 0.3 < 0.1 + 0.2", "false"],
    ["[1, 2] == [1]", "false"],
    ["1 < 1 or 1 <= 1 and not 1 > 1", "true"],
    ["1 >= 1 and 1 != 1", "false"],
    ["'a' + 1", "a1"],
    ["if(1 == 2, 'x', 'y')", "y"],
    ["sum(i in items, i.price, i.price > 300)", "1,762"],
    ["count(i in items, i.price > 300)", "2"],
    ["max(i in items, i.price)", "1,280"],
    ["min(i in items, i.price)", "238"],
    ["min(i in items, i.price, i.price > 5000)", "0"],
    ["names(i in items, i.name, i.id != 'beer')", "牛乳、石けん"],
    ["best(i in items, 0 - i.price)", "milk"],
    ["len(items) + count(people)", "6"],
    ["find(people, 'yuki').name", "ゆき"],
    ["scale(i in items, i.price, 'milk') + scale(i in items, i.price, 'beer')", "1"],
    ["scale(p in people, 3, 'me')", "0"],
    ["pos([3, 4], 4)", "2"],
    ["up(7, 5) + down(7, 5)", "15"],
    ["max(1, 3) - min(1, 3) + abs(0 - 4) + round(1.5)", "8"],
    ["yen(1234.4)", "1,234円"],
    ["num(1.25, 2)", "1.25"],
    ["time(570)", "9:30"],
    ["time(0 - 60)", "23:00"],
  ])("%s is %s", (expression, wanted) => {
    expect(said(expression)).toBe(wanted);
  });
  it.each([
    "1 +",
    "(1",
    "1 2",
    "#",
    "nothing",
    "items",
    "constructor",
    "find(people, 'x')",
    "find(items, 'milk').constructor",
    "sum(i in constructor, 1)",
    "toString(1)",
    "if(1 == 1)",
    "find(people).name",
    "yen()",
    "share(10, p in people, 1, 'x')",
    "yen(up(3, 0))",
    "items + 1",
    "'x' + find(items, 'milk')",
    `${"(".repeat(60)}1${")".repeat(60)}`,
    `1${" + 1".repeat(600)}`,
    "$who['milk']",
    "$who",
    "'a' * 2",
    "[1]",
    "share(1, people, 1)",
    "round(i in items, 1)",
  ])("says what is wrong with %s", (expression) => {
    expect(() => said(expression)).toThrow(Unreadable);
  });
});

describe("the state", () => {
  it("starts for each row, pair of rows, field, and list of ids", () => {
    const state = begin(
      {
        a: { per: ["items", "people"], start: false, but: { "milk|me": true } },
        b: { per: "items", from: "price" },
        c: { ids: "people" },
        d: { start: 4 },
      },
      DATA,
    );
    expect(Object.keys(state.a?.all ?? {})).toHaveLength(9);
    expect(state.a?.all).toMatchObject({ "milk|me": true, "milk|yuki": false });
    expect(state.b?.all).toEqual({ milk: 238, beer: 1280, soap: 482 });
    expect([state.c?.all[""], state.d?.all[""]]).toEqual([["me", "yuki", "mio"], 4]);
  });
  it.each([
    { a: { per: Array.from({ length: 8 }, () => "items") } },
    { a: { per: Array.from({ length: 7 }, () => "items"), ids: "items" } },
    { a: { per: "things" } },
    { a: { ids: "things" } },
    { a: { per: "items", from: "size" } },
    { a: { per: "items", start: 1, but: { x: 2 } } },
  ])("refuses %j", (state) => {
    expect(() => begin(state, DATA)).toThrow(Unreadable);
  });
  it("changes one value and leaves the rest and the world before it alone", () => {
    const before = world({ n: { per: "items", start: 1 } });
    const after = set(before, { name: "n", key: "milk" }, 5);
    expect([after.state.n?.all, before.state.n?.all]).toEqual([
      { milk: 5, beer: 1, soap: 1 },
      { milk: 1, beer: 1, soap: 1 },
    ]);
  });
});

describe("working out what to draw", () => {
  it("draws the rows that are wanted, in order, with what is hidden left out", () => {
    const row = {
      t: "column",
      children: [
        { t: "text", text: "{i.name}" },
        { t: "line", if: "i.price > 1000" },
      ],
    };
    const texts = (more: object) =>
      parts(work({ t: "each", of: "items", as: "i", child: row, ...more }, world()))
        .map(({ t, text }) => text ?? t)
        .filter((t) => t !== "each" && t !== "column");
    expect(texts({ sort: "i.price" })).toEqual(["牛乳", "石けん", "ビール", "line"]);
    expect(texts({ sort: "i.price", desc: true, where: "i.price > 300" })).toEqual([
      "ビール",
      "line",
      "石けん",
    ]);
  });
  it("keeps a button from being pressed until it may be, and says why", () => {
    const button = {
      t: "button",
      text: "決める",
      when: "$n > 0",
      why: "{$n} 個",
      do: { say: "{$n}" },
    };
    const state = world({ n: { start: 0 } });
    expect(work(button, state)).toMatchObject({ ready: false, why: "0 個" });
    expect(work(button, set(state, { name: "n", key: "" }, 2))).toMatchObject({
      ready: true,
      does: { say: "2" },
    });
  });
  it("lets a button without a condition be pressed, and keeps a meter within its ends", () => {
    expect(work({ t: "button", text: "x", do: { say: "x" } }, world())).toMatchObject({
      ready: true,
    });
    expect(["-1", "0.5", "7"].map((value) => work({ t: "meter", value }, world()))).toMatchObject([
      { value: 0 },
      { value: 0.5 },
      { value: 1 },
    ]);
  });
  it("gives up on words that grow without end", () => {
    const big = { ...DATA, big: "x".repeat(8000) };
    expect(() => fill("{names(i in items, big)}", world({}, big), {})).toThrow("too many words");
    expect(() => fill("{big + big + big}", world({}, big), {})).toThrow("too many words");
    expect(() => fill("{big}{big}{big}", world({}, big), {})).toThrow("too many words");
  });
  it("starts counting the work anew each time it draws", () => {
    const many = { t: "text", text: `{${"sum(i in items, ".repeat(9)}1${")".repeat(9)}}` };
    const same = world();
    for (let turn = 0; turn < 12; turn++) work(many, same);
    expect(stepsFor(same.data)).toBeGreaterThan(500_000);
  });
  it("ties what can be changed to where it is kept", () => {
    const view = {
      t: "each",
      of: "items",
      as: "i",
      child: { t: "stepper", bind: "n[i.id]", max: "len(items)" },
    };
    expect(
      inputs(work(view, world({ n: { per: "items", start: 1 } }))).map(({ bind }) => bind.key),
    ).toEqual(["milk", "beer", "soap"]);
  });
  it.each([
    ["a list where one is picked", { t: "pick", bind: "l", from: "people" }],
    ["one where many are picked", { t: "pick", bind: "n", from: "people", many: true }],
    ["someone who is not there", { t: "pick", bind: "l", from: "items", many: true }],
    ["a number that is none", { t: "slider", bind: "l" }],
    ["a step of nothing", { t: "slider", bind: "n", step: 0 }],
    ["children that are one part", { t: "row", children: { t: "line" } }],
    ["a value to pick from", { t: "pick", bind: "n", from: "total" }],
    ["options that are no list", { t: "pick", bind: "n", options: { id: "a", name: "a" } }],
    ["an option that is nothing", { t: "pick", bind: "n", options: [null] }],
    ["limits the wrong way round", { t: "stepper", bind: "n", min: 9, max: 1 }],
    [
      "parts without end",
      Array.from({ length: 8 }).reduce<object>(
        (child) => ({ t: "each", of: "items", as: "i", child }),
        { t: "line" },
      ),
    ],
    ["options without a name", { t: "pick", bind: "n", options: [{ id: "a" }] }],
    ["a mover of what is not in the list", { t: "mover", bind: "l", id: "'x'" }],
    ["a tone that is no word", { t: "line", tone: { a: 1 } }],
    ["a unit that is no word", { t: "stepper", bind: "n", unit: {} }],
    ["a hint that is no word", { t: "field", bind: "n", hint: { a: 1 } }],
    ["a width that is no number", { t: "line", grow: "1" }],
    ["text without text", { t: "text" }],
    ["an icon without a name", { t: "icon" }],
    [
      "what is too deep",
      Array.from({ length: 16 }).reduce<object>((child) => ({ t: "row", children: [child] }), {
        t: "line",
      }),
    ],
    ["a check that is none", { t: "check", bind: "n" }],
    ["a mover without a list", { t: "mover", bind: "n", id: "1" }],
    ["what is bound to nothing", { t: "check" }],
    ["what is no state", { t: "check", bind: "gone" }],
    ["a part it doesn't know", { t: "video" }],
    ["a holder of nothing", { t: "row" }],
    ["a button that does nothing", { t: "button", text: "x" }],
    ["rows without a name", { t: "each", of: "items", child: { t: "line" } }],
    ["no part", "x"],
  ])("refuses %s", (_, view) => {
    expect(() => work(view, world({ l: { start: ["me"] }, n: { start: 1 } }))).toThrow(Unreadable);
  });
});
