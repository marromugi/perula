import { describe, expect, it } from "vitest";
import { env } from "cloudflare:workers";
import { z } from "zod";
import { stepsFor } from "../src/tool/engine.mjs";
import { Composed, faultsIn, joined } from "../src/tool/faults";
import { claudeSaw, Phone } from "./phone";

const DATA = {
  items: [
    { id: "i1", name: "牛乳", price: 238 },
    { id: "i2", name: "ビール", price: 1280 },
  ],
  people: [{ id: "me", name: "自分" }],
  total: 1500,
};
const each = "sum(i in items, i.price * has($who[i.id], q.id) / len($who[i.id]))";
const split = (
  parts = `{names(p in people, p.id + '=' + share(total, q in people, ${each}, p.id))}`,
) => ({
  say: "ビールは自分でどう？",
  people: [{ id: "yuki", name: "ゆき" }],
  state: { who: { per: "items", start: ["me", "yuki"], but: { i2: ["me"] } } },
  view: {
    t: "column",
    children: [
      {
        t: "each",
        of: "items",
        as: "i",
        child: {
          t: "row",
          children: [
            { t: "text", text: "{i.name}" },
            { t: "pick", bind: "who[i.id]", from: "people", many: true, look: "circles" },
          ],
        },
      },
      {
        t: "button",
        text: "決める",
        look: "main",
        when: "count(i in items, len($who[i.id]) == 0) == 0",
        why: "まだの品がある",
        do: { save: "split", what: "x", parts },
      },
    ],
  },
});
const sent = (request?: { body: string }): unknown => JSON.parse(request?.body ?? "null");
/** What the iPhone gets, and how many times Claude was asked. */
async function made(first: unknown, mended?: unknown, given: Record<string, unknown> = {}) {
  const mark = crypto.randomUUID();
  const said = `${mark} 返事:${JSON.stringify(first)}${mended === undefined ? "" : `直し:${JSON.stringify(mended)}`}`;
  const response = await new Phone().call("POST", "/v1/tools", {
    timeZone: "Asia/Tokyo",
    language: "ja",
    about: "レシート",
    data: JSON.stringify(DATA),
    earlier: [],
    said,
    ...given,
  });
  const tool: unknown =
    response.status === 200
      ? JSON.parse(z.object({ tool: z.string() }).parse(await response.json()).tool)
      : response.status;
  return { tool, saw: await claudeSaw(mark) };
}

describe("making a tool", () => {
  it("gives back what Claude made, with those the person named", async () => {
    const { tool, saw } = await made(split());
    expect(tool).toEqual(split());
    expect(saw).toHaveLength(1);
  });
  it("answers in words alone, with an empty view left out", async () => {
    expect((await made({ say: "誰と分ける？", view: null })).tool).toEqual({ say: "誰と分ける？" });
  });
  it.each<[string, unknown]>([
    ["parts that don't add up to the total", split("{names(p in people, p.id + '=' + 1)}")],
    ["parts of nobody", split("{names(p in people, 'x' + '=' + 1500)}")],
    [
      "a table that isn't there",
      { say: "x", view: { t: "each", of: "things", as: "i", child: { t: "line" } } },
    ],
    ["someone picked who is not among the people", { ...split(), people: [] }],
    [
      "something saved that the app has no place for",
      { say: "x", view: { t: "button", text: "x", do: { save: "note", what: "x" } } },
    ],
    ["no words", { say: " " }],
    ["one person's part given twice", split("me=100、me=1400")],
    [
      "parts that can't be read while they can't be saved yet",
      {
        say: "x",
        view: {
          t: "button",
          text: "x",
          when: "false",
          why: "まだ",
          do: { save: "split", parts: "junk" },
        },
      },
    ],
    ["a button that does nothing", { say: "x", view: { t: "button", text: "x", do: {} } }],
    [
      "a button that can't be pressed and doesn't say why",
      { say: "x", view: { t: "button", text: "x", when: "false", do: { say: "x" } } },
    ],
    [
      "two main buttons",
      {
        say: "x",
        view: {
          t: "row",
          children: ["a", "b"].map((text) => ({
            t: "button",
            text,
            look: "main",
            do: { say: "x" },
          })),
        },
      },
    ],
    ["a state nothing changes", { ...split(), state: { ...split().state, idle: { start: 1 } } }],
    ["a screen with nothing on it", { say: "x", view: { t: "line", if: "false" } }],
    ["parts of more than the total", split("me=1000、yuki=1000")],
    ["parts of someone unknown that add up", split("me=1000、x=500")],
    ["one person's part given twice beside the others", split("me=500、yuki=500、me=500")],
    ["someone left out of the parts", split("me=1500")],
    ["less than nothing for one", split("me=1600、yuki=-100")],
    [
      "an item that is nobody's",
      {
        ...split(),
        view: {
          ...split().view,
          children: split().view.children.map((part) => ({ ...part, when: undefined })),
        },
      },
    ],
    [
      "a split that doesn't say what it is",
      {
        say: "x",
        people: split().people,
        view: { t: "button", text: "x", do: { save: "split", parts: "me=1000、yuki=500" } },
      },
    ],
    ["words that can't be worked out", { say: "{nothing}" }],
    [
      "what only breaks once it is pressed",
      {
        say: "x",
        state: { a: { start: false } },
        view: {
          t: "row",
          children: [
            { t: "check", bind: "a", text: "x" },
            { t: "text", text: "{if($a, nothing, 'x')}" },
          ],
        },
      },
    ],
    [
      "too much to work out",
      {
        say: "x",
        view: { t: "text", text: `{${"sum(i in items, ".repeat(18)}1${")".repeat(18)}}` },
      },
    ],
    [
      "too many values",
      {
        say: "x",
        state: { a: { per: Array.from({ length: 13 }, () => "items"), start: 1 } },
        view: { t: "line" },
      },
    ],
    [
      "nothing to pick from",
      { say: "x", state: { a: { start: "x" } }, view: { t: "pick", bind: "a", options: [] } },
    ],
    ["a state without a shape", { say: "x", state: { a: 1 }, view: { t: "line" } }],
  ])("has %s mended once, and gives up after that", async (_, broken) => {
    const mended = await made(broken, split());
    expect(mended.tool).toEqual(split());
    expect(mended.saw).toHaveLength(2);
    expect(sent(mended.saw[1])).toMatchObject({
      max_tokens: 8000,
      messages: [{}, {}, { role: "assistant", content: JSON.stringify(broken) }, { role: "user" }],
    });
    const gaveUp = await made(broken, broken);
    expect([gaveUp.tool, gaveUp.saw.length]).toEqual([500, 2]);
  });
  it.each([
    "",
    "[]",
    "null",
    "{",
    "1",
    '{"total":12.5}',
    '{"total":-1}',
    '{"people":[{"name":"x"}]}',
    '{"items":[1]}',
    '{"items":{}}',
    '{"items":[{"id":"a"},{"id":"a"}]}',
  ])("takes only an object of tables: %s", async (data) => {
    expect((await made(split(), undefined, { data })).tool).toBe(400);
  });
  it("counts as one of the day's messages", async () => {
    const phone = new Phone();
    const make = async () =>
      (
        await phone.call("POST", "/v1/tools", {
          timeZone: "Asia/Tokyo",
          language: "ja",
          about: "x",
          data: "{}",
          earlier: [],
          said: '返事:{"say":"うん"}',
        })
      ).status;
    for (let used = 0; used < Number(env.DAILY_LIMIT); used++) expect(await make()).toBe(200);
    expect(await make()).toBe(429);
  });
  it("tells Claude what is wrong", async () => {
    const { saw } = await made(split("me=1000、yuki=1000"), split());
    expect(JSON.stringify(saw[1])).toContain("parts add up to 2000, not to the total");
  });
  it.each(["{", "うーん"])("has an answer that is no JSON mended: %s", async (first) => {
    const mark = crypto.randomUUID();
    const said = `${mark} 返事:${first}直し:はい！${JSON.stringify(split())} どう？`;
    const response = await new Phone().call("POST", "/v1/tools", {
      timeZone: "Asia/Tokyo",
      language: "ja",
      about: "x",
      data: JSON.stringify(DATA),
      earlier: [],
      said,
    });
    expect(JSON.parse(z.object({ tool: z.string() }).parse(await response.json()).tool)).toEqual(
      split(),
    );
  });
  it("takes no tables that are no JSON", async () => {
    const response = await new Phone().call("POST", "/v1/tools", {
      timeZone: "Asia/Tokyo",
      language: "ja",
      about: "x",
      data: "{",
      earlier: [],
      said: "x",
    });
    expect(response.status).toBe(400);
  });
  it("tells Claude where the presses left the last one", async () => {
    const { saw } = await made(split(), undefined, {
      earlier: [{ said: "分けたい", tool: "{}" }],
      pressed: '{"who":{"i1":["yuki"]}}',
    });
    expect(JSON.stringify(saw[0])).toContain("After their presses the state stands at");
    expect(sent(saw[0])).toMatchObject({
      messages: [
        {},
        { role: "user", content: "The person says: 分けたい" },
        { role: "assistant", content: "{}" },
        {},
      ],
    });
  });
});

describe("finding what is wrong", () => {
  const composed = (tool: unknown) => Composed.parse(tool);
  const nine = ["me", "a", "b", "c", "d", "e", "f", "g", "h"].map((id) => ({ id, name: id }));
  const items = Array.from({ length: 60 }, (_, index) => ({
    id: `i${index}`,
    name: "x",
    price: 100,
  }));
  const large = { items, people: nine, total: 6000 };
  const amount = {
    t: "each",
    of: "people",
    as: "p",
    child: { t: "text", text: `{yen(share(total, q in people, ${each}, p.id))}` },
  };
  const honest = {
    ...split(),
    people: undefined,
    state: { who: { per: "items", start: ["me", "a"] } },
    view: { t: "column", children: [amount, ...split().view.children] },
  };

  it("lets the longest receipt be split between the most people", () => {
    expect(faultsIn(composed(honest), large)).toEqual([]);
  });
  it("presses the mended one as much as the first", () => {
    const junk = split("junk");
    const wrong = { ...honest, view: { t: "column", children: [amount, ...junk.view.children] } };
    expect(faultsIn(composed(honest), large)).toEqual([]);
    expect(faultsIn(composed(wrong), large)).not.toEqual([]);
    expect(faultsIn(composed(honest), large)).toEqual([]);
  });
  const four = {
    items: ["i1", "i2", "i3", "i4"].map((id) => ({ id, name: id, price: 100 })),
    people: [
      { id: "me", name: "x" },
      { id: "a", name: "a" },
    ],
    total: 400,
  };
  const NOBODY = "an item is nobody's, while the button can be pressed";
  const paying = (state: object, input: object, weight: string, when = "true") => ({
    say: "x",
    state,
    view: {
      t: "column",
      children: [
        { t: "each", of: "items", as: "i", child: input },
        {
          t: "button",
          text: "x",
          when,
          why: "x",
          do: {
            save: "split",
            what: "x",
            parts: `{names(p in people, p.id + '=' + share(total, q in people, ${weight}, p.id))}`,
          },
        },
      ],
    },
  });
  const many = { t: "pick", bind: "who[i.id]", from: "people", many: true };
  it.each([
    ["a list for each", paying({ who: { per: "items", start: ["me", "a"] } }, many, each)],
    [
      "one for each",
      paying(
        { who: { per: "items", start: null, but: { i1: "me" } } },
        { ...many, many: false },
        "sum(i in items, i.price, $who[i.id] == q.id)",
        "count(i in items, $who[i.id] != null) > 0",
      ),
    ],
    [
      "a check for each and everyone",
      paying(
        { who: { per: ["items", "people"], start: true } },
        { t: "each", of: "people", as: "p", child: { t: "check", bind: "who[i.id, p.id]" } },
        "sum(i in items, i.price * $who[i.id, q.id])",
        "count(i in items, count(p in people, $who[i.id, p.id]) > 0) > 0",
      ),
    ],
  ])("sees that an item is nobody's: %s", (_, tool) => {
    expect(faultsIn(composed(tool), four)).toContain(NOBODY);
  });
  it("lets an item be nobody's where that changes nothing", () => {
    const tool = paying(
      { who: { per: "items", start: ["me"] }, even: { start: true } },
      many,
      `if($even, 1, ${each})`,
      "$even or count(i in items, len($who[i.id]) == 0) == 0",
    );
    const withSwitch = {
      ...tool,
      view: { ...tool.view, children: [{ t: "check", bind: "even" }, ...tool.view.children] },
    };
    expect(faultsIn(composed(withSwitch), four)).toEqual([]);
  });
  it.each([
    [
      "its kind",
      null,
      { t: "pick", bind: "more[i.id]", options: [{ id: "food", name: "x" }] },
      each,
    ],
    [
      "its price put right",
      null,
      { t: "field", bind: "more[i.id]", kind: "number" },
      "sum(i in items, (i.price + $more[i.id]) * has($who[i.id], q.id) / len($who[i.id]))",
    ],
  ])("lets something else about an item be empty: %s", (_, start, input, weight) => {
    const tool = paying(
      { who: { per: "items", start: ["me", "a"] }, more: { per: "items", start } },
      { t: "row", children: [many, input] },
      weight,
      "count(i in items, len($who[i.id]) == 0) == 0",
    );
    expect(faultsIn(composed(tool), four)).toEqual([]);
  });
  it("reads a yes or no about an item as nothing about whose it is", () => {
    const tool = paying(
      { who: { per: "items", start: ["me", "a"] }, off: { per: "items", start: false } },
      { t: "row", children: [many, { t: "check", bind: "off[i.id]" }] },
      `if($off['i1'], 1, ${each})`,
      "count(i in items, len($who[i.id]) == 0) == 0",
    );
    expect(faultsIn(composed(tool), four)).toEqual([]);
  });
  it("lets a slider stand beyond an end that another one moved", () => {
    const tool = {
      say: "x",
      state: { a: { start: 0 }, b: { start: 1500 } },
      view: {
        t: "column",
        children: [
          { t: "slider", bind: "a", max: "total", step: 100 },
          { t: "slider", bind: "b", max: "total - $a", step: 100 },
        ],
      },
    };
    expect(faultsIn(composed(tool), DATA)).toEqual([]);
  });
  it("refuses a slider that starts beyond its end", () => {
    expect(
      faultsIn(
        composed({
          say: "x",
          state: { a: { start: 5 } },
          view: { t: "slider", bind: "a", max: 4 },
        }),
        DATA,
      ),
    ).toEqual(["slider a starts at 5, beyond 0 to 4"]);
  });
  it("stops pressing a heavy screen", () => {
    const heavy = {
      items: Array.from({ length: 300 }, (_, index) => ({ id: `i${index}` })),
      people: [],
      total: 0,
    };
    const tool = {
      say: "x",
      state: { a: { start: true } },
      view: {
        t: "column",
        children: [
          { t: "check", bind: "a" },
          { t: "text", text: "{sum(a in items, sum(b in items, 1))}" },
        ],
      },
    };
    expect(faultsIn(composed(tool), heavy)).toEqual([]);
    expect(stepsFor(heavy)).toBeGreaterThan(3_000_000);
    expect(stepsFor(heavy)).toBeLessThan(4_000_000);
  });
  it("doesn't add someone who is there already", () => {
    expect(
      joined(DATA, [
        { id: "me", name: "x" },
        { id: "a", name: "a" },
      ]).people,
    ).toEqual([...DATA.people, { id: "a", name: "a" }]);
  });
  it("lets two sliders take from each other until one has nothing", () => {
    const slider = (own: string, other: string) => ({
      t: "slider",
      bind: own,
      max: `total - $${other}`,
      step: 100,
    });
    const tool = {
      say: "x",
      state: { a: { start: 1500 }, b: { start: 0 } },
      view: { t: "column", children: [slider("a", "b"), slider("b", "a")] },
    };
    expect(faultsIn(composed(tool), DATA)).toEqual([]);
  });
  it("puts whatever Claude got wrong in words, and never breaks on it", () => {
    let seed = 11;
    const below = (many: number) => (seed = (seed * 48271) % 2147483647) % many;
    const junk = [
      null,
      0,
      "",
      "x",
      "items",
      "total",
      [],
      {},
      [null],
      true,
      "{",
      "{i}",
      "$who",
      "1 +",
      -1,
      "has()",
      "sum(i in items)",
    ];
    const spoil = (node: unknown): unknown => {
      if (typeof node !== "object" || node === null || below(12) === 0)
        return junk[below(junk.length)];
      const keys = Object.keys(node),
        at = keys[below(keys.length)];
      if (at === undefined) return junk[below(junk.length)];
      return Array.isArray(node)
        ? node.map((one: unknown, index) => (String(index) === at ? spoil(one) : one))
        : { ...node, [at]: spoil((node as Record<string, unknown>)[at]) };
    };
    for (let turn = 0; turn < 3000; turn++) {
      const parsed = Composed.safeParse(spoil(split()));
      if (parsed.success)
        expect(() => faultsIn(parsed.data, DATA), JSON.stringify(parsed.data)).not.toThrow();
    }
  });
});
