import { describe, expect, it } from "vitest";
import { type Given, open } from "../src/turn/cards.mjs";

const yen = (額: number) => ({ 額, 通貨: "JPY" });
const WORLD: Given = {
  cards: [
    { id: "TRIP", kind: "ノート", name: "金沢", fields: { 日付: "2027-01-16" } },
    { id: "FOOD", kind: "ノート", name: "食べる所", in: "TRIP", fields: {} },
    {
      id: "BOOK",
      kind: "ノート",
      name: "家計簿",
      fields: {},
      columns: [{ name: "金額", type: "money" }],
    },
    {
      id: "SOBA",
      kind: "もの",
      name: "そば処いろは",
      in: "FOOD",
      at: [36.5613, 136.6562],
      fields: { 分類: "店" },
    },
    {
      id: "SHOW",
      kind: "もの",
      name: "ガラス展",
      in: "TRIP",
      at: [36.5608, 136.6582],
      fields: { 始まり: "2027-01-10T10:00", 終わり: "2027-01-31" },
    },
    { id: "BUS", kind: "予定", name: "バス", in: "TRIP", fields: { 始まる時: "2027-01-09T08:00" } },
    { id: "R1", kind: "記録", in: "BOOK", shown: ["TRIP"], fields: { 金額: yen(1200) } },
    {
      id: "R2",
      kind: "記録",
      in: "BOOK",
      fields: { 金額: { 額: 8, 通貨: "EUR" }, について: { カード: "SOBA" } },
    },
    { id: "R3", kind: "記録", in: "BOOK", fields: { 金額: yen(300) } },
  ],
  memories: [
    { id: "m1", about: "me", text: "辛いものは苦手" },
    { id: "m2", about: "TRIP", text: "歩くのは少なめ" },
  ],
  visits: [
    { place: "駅", from: "2026-12-27T09:00", to: "2026-12-27T09:20" },
    { place: "そば", card: "SOBA", from: "2026-12-28T12:00" },
  ],
};
const run = async (code: string, desk = open(WORLD)) => {
  const { failed, output } = await desk.run(code);
  return failed ? output : (JSON.parse(output) as unknown);
};
const names = (find: string) => run(`return perula.find(${find}).map((c) => c.name ?? c.id)`);

describe("looking through the cards", () => {
  it.each([
    ["by kind", `{kind: "予定"}`, ["バス"]],
    ["by kinds", `{kind: ["予定", "もの"]}`, ["そば処いろは", "ガラス展", "バス"]],
    [
      "in a note, those in its notes and those only shown there too",
      `{in: "c1"}`,
      ["食べる所", "そば処いろは", "ガラス展", "バス", "c7"],
    ],
    ["by words anywhere on it", `{text: "店"}`, ["そば処いろは"]],
    ["by a value", `{分類: "店"}`, ["そば処いろは"]],
    ["by one of several values", `{name: ["バス", "金沢"]}`, ["金沢", "バス"]],
    ["by the lack of a value", `{kind: "もの", 分類: null}`, ["ガラス展"]],
    ["by a day a time is on", `{始まり: "2027-01-10"}`, ["ガラス展"]],
    ["up to the end of a day", `{始まり: {to: "2027-01-10"}}`, ["ガラス展"]],
    ["from a day on", `{始まる時: {from: "2027-01-10"}}`, []],
    ["by an amount", `{金額: {from: 300, to: 1200}}`, ["c7", "c9"]],
    ["by the card it is about", `{について: "c4"}`, ["c8"]],
  ])("finds %s", async (_, find, found) => expect(await names(find)).toEqual(found));

  it.each([
    ["a field no card has", `perula.find({色: "赤"})`, "「色」"],
    ["a kind no card has", `perula.find({kind: "本"})`, "「本」"],
    ["a note that isn't there", `perula.find({in: "c99"})`, "c99"],
    ["another way to compare", `perula.find({金額: {over: 3}})`, "from, to"],
    ["a card without a place", `perula.distance("c4", "c6")`, "場所の分からない"],
  ])("says what is wrong with %s", async (_, code, why) => {
    const { failed, output } = await open(WORLD).run(`return ${code}`);
    expect([failed, output]).toEqual([true, expect.stringContaining(why)]);
  });

  it("sums each currency by itself, and tells how far", async () => {
    expect(await run(`return perula.total(perula.find({kind: "記録"}), "金額")`)).toEqual({
      JPY: 1500,
      EUR: 8,
    });
    expect(await run(`return perula.distance("c4", "c5")`)).toBeCloseTo(187, -1);
  });

  it("tells where the person was, and never the position", async () => {
    expect(await run(`return perula.visits({from: "2026-12-28"})`)).toEqual([
      { place: "そば", card: "c4", from: "2026-12-28T12:00" },
    ]);
    const { output } = await open(WORLD).run("return [perula.find(), perula.visits()]");
    expect(output).not.toMatch(/36\.56|136\.6|SOBA/);
  });

  it("says so when the person has not let their visits go", async () => {
    const { failed, output } = await open({ cards: [] }).run("return perula.visits()");
    expect([failed, output]).toEqual([true, expect.stringContaining("許していません")]);
  });

  it("lets a script spoil only its own copy", async () => {
    const desk = open(WORLD);
    await run(
      `perula.get("c4").name = "x"; perula.find().forEach((c) => { c.fields = {}; })`,
      desk,
    );
    expect(await run(`return perula.get("c4").fields`, desk)).toEqual({ 分類: "店" });
  });

  it("gives back what was logged, waits for what takes time, and cuts what is too long", async () => {
    const { output } = await open(WORLD).run(
      `console.log("a", {b: 1}); return await Promise.resolve(2)`,
    );
    expect(output).toBe('2\nlog:\na {"b":1}');
    const long = await open(WORLD).run(`return "あ".repeat(50000)`);
    expect(long.output.length).toBeLessThan(12_100);
    expect(await open(WORLD).run("")).toEqual({ failed: false, output: "null", changes: [] });
  });
});

describe("remembering", () => {
  it("hands the iPhone what is new, with the ids it knows", async () => {
    const desk = open(WORLD);
    const { changes } = await desk.run(`
      perula.remember({about: "c4", text: " 予約が早い "});
      perula.remember({id: "m1", text: "辛いものは少しなら平気"});
      perula.forget("m2")`);
    expect(changes).toEqual([
      { does: "remember", id: "new1", about: "SOBA", text: "予約が早い" },
      { does: "remember", id: "m1", about: "me", text: "辛いものは少しなら平気" },
      { does: "forget", id: "m2" },
    ]);
    expect(await run("return perula.memories()", desk)).toEqual([
      { id: "m1", about: "me", text: "辛いものは少しなら平気" },
      { id: "new1", about: "c4", text: "予約が早い" },
    ]);
  });

  it("does nothing for what is remembered already", async () => {
    const { changes, output } = await open(WORLD).run(
      `return perula.remember({about: "me", text: "辛いものは苦手"}).id`,
    );
    expect([changes, output]).toEqual([[], '"m1"']);
  });

  it("changes nothing when the script fails on the way", async () => {
    const desk = open(WORLD);
    const failed = await desk.run(
      `perula.forget("m1"); perula.remember({id: "m2", text: "x"}); perula.get("c99")`,
    );
    expect([failed.failed, failed.changes]).toEqual([true, []]);
    expect(await run("return perula.memories().map((m) => m.text)", desk)).toEqual([
      "辛いものは苦手",
      "歩くのは少なめ",
    ]);
  });

  it.each([
    `{about: "me", text: " "}`,
    `{about: "c99", text: "x"}`,
    `{text: "x"}`,
    `{id: "m9", text: "x"}`,
    `{about: "me", text: "x", note: "y"}`,
    `{about: "me", text: "あ".repeat(201)}`,
  ])("refuses %s", async (given) => {
    expect((await open(WORLD).run(`perula.remember(${given})`)).failed).toBe(true);
  });
});

describe("telling what there is", () => {
  it("lists the notes in each other, the columns, the fields in use, and what is remembered", () => {
    expect(open(WORLD).overview()).toBe(
      [
        "本人(me) 覚えていること: 辛いものは苦手",
        "ノート:",
        "- c1「金沢」2 枚 日付 2027-01-16 覚えていること: 歩くのは少なめ",
        "  - c2「食べる所」1 枚",
        "- c3「家計簿」3 枚 欄: 金額(money)",
        "種類と、使われている項目:",
        "- ノート 3 枚: 日付(日付)",
        "- もの 2 枚: 分類(文字)、始まり(日時)、終わり(日付)",
        "- 予定 1 枚: 始まる時(日時)",
        "- 記録 3 枚: 金額(金額)、について(カード)",
      ].join("\n"),
    );
  });

  it("has room for what the server takes", () => {
    const cards = Array.from({ length: 3000 }, (_, id) => ({
      id: `n${id}`,
      kind: "ノート",
      name: "長い名前のノート",
      fields: {},
    }));
    expect(open({ cards }).overview().length).toBeLessThan(20_000);
    expect(open({ cards: [] }).overview()).toContain("ノート:");
  });
});

describe("showing", () => {
  const show = (...blocks: unknown[]) => open(WORLD).show({ blocks });
  it("looks up the names and values, and puts what has a time in order", () => {
    expect(
      show(
        { type: "words", text: "この 2 つ" },
        { type: "cards", ids: ["c5", "c6", "c5"], fields: ["終わり"] },
        { type: "cards", ids: ["c8", "c4"], fields: ["について"] },
      ),
    ).toEqual({
      blocks: [
        { type: "words", text: "この 2 つ" },
        {
          type: "cards",
          cards: [
            { id: "BUS", name: "バス", facts: [] },
            { id: "SHOW", name: "ガラス展", facts: [{ name: "終わり", value: "2027-01-31" }] },
          ],
        },
        {
          type: "cards",
          cards: [
            { id: "R2", name: "", facts: [{ name: "について", value: "そば処いろは" }] },
            { id: "SOBA", name: "そば処いろは", facts: [] },
          ],
        },
      ],
    });
  });

  it("draws the others as they are, with what is remembered about whom", () => {
    const parts = [
      { type: "times", items: [{ at: "9:05", label: "駅", note: "東口" }] },
      { type: "bars", items: [{ label: "食費", value: 3 }], unit: "円" },
      { type: "check", items: ["水着"] },
      { type: "choice", options: ["今回だけ", "これからも"] },
    ];
    expect(show(...parts, { type: "memories", ids: ["m2", "m1"] })).toEqual({
      blocks: [
        ...parts,
        {
          type: "memories",
          memories: [
            { id: "m2", text: "歩くのは少なめ", of: "金沢" },
            { id: "m1", text: "辛いものは苦手", of: null },
          ],
        },
      ],
    });
  });

  it.each([
    ["nothing", []],
    ["words alone", [{ type: "words", text: "うん" }]],
    ["an unknown part", [{ type: "constructor" }]],
    ["a card that isn't there", [{ type: "cards", ids: ["c99"] }]],
    ["a field none of them has", [{ type: "cards", ids: ["c4"], fields: ["色"] }]],
    ["a time of no day", [{ type: "times", items: [{ at: "25:00", label: "x" }] }]],
    ["less than nothing", [{ type: "bars", items: [{ label: "x", value: -1 }] }]],
    ["a choice of one", [{ type: "choice", options: ["はい"] }]],
    ["too much", Array.from({ length: 13 }, () => ({ type: "check", items: ["x"] }))],
  ])("says why it can't show %s", (_, blocks) => {
    expect(show(...blocks)).toEqual({ failed: expect.any(String) });
  });
  it.each([undefined, null, {}, { blocks: "x" }, { blocks: [null] }])("survives %j", (input) => {
    expect(open(WORLD).show(input)).toEqual({ failed: expect.any(String) });
  });
});
