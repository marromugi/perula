import { describe, expect, it } from "vitest";
import * as engine from "../src/tool/engine.mjs";
import { type Given, open as openWith } from "../src/turn/cards.mjs";
import { screensWith } from "../src/turn/screens.mjs";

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
    { id: "SOBA", kind: "もの", name: "そば処いろは", in: "FOOD", fields: { 分類: "店" } },
    {
      id: "SHOW",
      kind: "もの",
      name: "ガラス展",
      in: "TRIP",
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
    {
      id: "PAIR",
      kind: "展示",
      name: "二人展",
      in: "GONE",
      fields: { 人: ["ケン", "ミオ"], 席: 4, 行った: true, メモ: "ABC", 相手: { カード: "GONE" } },
    },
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
const open = (given: Given) =>
  openWith(
    given,
    (one, other) => (one === "SOBA" && other === "SHOW" ? 187 : undefined),
    screensWith(engine),
  );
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
    ["by a month a time is in", `{始まり: "2027-01"}`, ["ガラス展"]],
    ["by a year a day is in", `{終わり: "2027"}`, ["ガラス展"]],
    ["not by a month that only begins alike", `{終わり: "2027-0"}`, []],
    ["up to the end of a month", `{終わり: {from: "2027-01", to: "2027-01"}}`, ["ガラス展"]],
    ["from an amount on", `{金額: {from: 300, to: null}}`, ["c7", "c9"]],
    ["by an amount in its currency", `{金額: {額: 8, 通貨: "JPY"}}`, []],
    ["by that very amount", `{金額: {額: 8, 通貨: "EUR"}}`, ["c8"]],
    ["between amounts in a currency", `{金額: {from: {額: 1, 通貨: "EUR"}}}`, ["c8"]],
    ["by a kind among some that are not there", `{kind: ["予定", "本"]}`, ["バス"]],
    ["none of a kind the app has and no card is yet", `{kind: "やること"}`, []],
    ["by the name of a card it is about", `{text: "いろは"}`, ["そば処いろは", "c8"]],
    ["by none of the words the values are kept with", `{text: "通貨"}`, []],
    ["by one of a list", `{人: "ミオ"}`, ["二人展"]],
    ["whatever the case of its letters", `{text: "abc"}`, ["二人展"]],
    ["by a card in the form it is told in", `{について: {カード: "c4"}}`, ["c8"]],
    ["by another month than it is in", `{始まる時: "2027-02"}`, []],
    ["up to a number, whatever the currency", `{金額: {to: 500}}`, ["c8", "c9"]],
    ["by a number, not by the same in letters", `{席: "4"}`, []],
    ["up to a number, not to one in letters", `{席: {to: "5"}}`, []],
    ["by a lack left undefined", `{kind: "もの", 分類: undefined}`, ["ガラス展"]],
    ["by a range without ends, only those that have it", `{席: {}}`, ["二人展"]],
    ["from no day on, up to one", `{始まり: {from: null, to: "2027-02"}}`, ["ガラス展"]],
    ["by words in capitals", `{text: "Abc"}`, ["二人展"]],
    ["by a number as words", `{text: 1200}`, ["c7"]],
    ["by words of one value, not of two in a row", `{text: "ケンミオ"}`, []],
    ["by no word for what points nowhere", `{text: "null"}`, []],
    ["by a day only where it is a day", `{メモ: "AB"}`, []],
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
    expect(await run(`return perula.distance("c4", "c5")`)).toBe(187);
  });

  it("tells where the person was, and never the long ids", async () => {
    expect(await run(`return perula.visits({from: "2026-12-28"})`)).toEqual([
      { place: "そば", card: "c4", from: "2026-12-28T12:00" },
    ]);
    const { output } = await open(WORLD).run("return [perula.find(), perula.visits()]");
    expect(output).not.toMatch(/SOBA|TRIP/);
  });

  it("says so when the person has not let their visits go", async () => {
    const { failed, output } = await open({ cards: [] }).run("return perula.visits()");
    expect([failed, output]).toEqual([true, expect.stringContaining("許していません")]);
  });

  it("sums plain numbers too, and only cards that have the field", async () => {
    expect(await run(`return perula.total(perula.find(), "席")`)).toEqual({ "": 4 });
    for (const code of [`perula.total("c1", "席")`, `perula.total([], "値段")`])
      expect((await open(WORLD).run(code)).failed).toBe(true);
    expect(await run(`return perula.visits({to: "2026-12-27"}).map((v) => v.place)`)).toEqual([
      "駅",
    ]);
    expect(await run(`return perula.get("c10")`)).toMatchObject({
      in: null,
      fields: { 相手: { カード: null } },
    });
  });

  it("comes to an end where notes are in each other", async () => {
    const cards: Given["cards"] = [
      { id: "A", kind: "ノート", name: "あ", in: "B", fields: {} },
      { id: "B", kind: "ノート", in: "A", shown: ["A"], fields: {} },
      { id: "C", kind: "ノート", name: "う", fields: {} },
      { id: "D", kind: "もの", fields: {} },
    ];
    const desk = open({ cards, memories: [{ id: "m", about: "D", text: "早い" }] });
    expect(await run(`return perula.find({in: "c3"})`, desk)).toEqual([]);
    expect(desk.overview()).toContain("- c1「あ」 0 枚\n  - c2 0 枚");
    expect(desk.overview()).toContain("- c4 覚えていること: 早い");
  });

  it("finds what is in a note by being shown there, though it is at home nowhere or elsewhere", async () => {
    const cards: Given["cards"] = [
      { id: "A", kind: "ノート", name: "あ", fields: {} },
      { id: "B", kind: "ノート", name: "い", in: "A", fields: {} },
      { id: "C", kind: "もの", shown: ["B"], fields: { 友: [{ カード: "D" }] } },
      {
        id: "D",
        kind: "もの",
        in: "GONE",
        shown: ["GONE", "A"],
        fields: { 相手: { カード: "C" } },
      },
      { id: "E", kind: "ノート", fields: {} },
      { id: "F", kind: "もの", in: "B", shown: ["E"], fields: { メモ: "ABC-1" } },
      { id: "G", kind: "もの", in: "E", fields: { メモ: "2027年の本" } },
    ];
    const desk = open({ cards });
    expect(await run(`return perula.find({in: "c1"}).map((c) => c.id)`, desk)).toEqual([
      "c2",
      "c3",
      "c4",
      "c6",
    ]);
    expect(await run(`return perula.find({メモ: ["ABC", "2027"]})`, desk)).toEqual([]);
    expect(await run(`return perula.total([1], "メモ")`, desk)).toEqual({});
    expect(await run(`return perula.get("c3").fields`, desk)).toEqual({ 友: [{ カード: "c4" }] });
    expect(await run(`return perula.find({text: "x"})`, desk)).toEqual([]);
    const drawn = desk.show({ blocks: [{ type: "cards", ids: ["c3"], fields: ["友"] }] });
    expect(drawn).toEqual({
      blocks: [
        { type: "cards", cards: [{ id: "C", name: "", facts: [{ name: "友", value: [null] }] }] },
      ],
    });
  });

  it("tells no distance as well as a long one", async () => {
    const desk = openWith(WORLD, () => 0, screensWith(engine));
    expect(await run(`return perula.distance("c4", "c5")`, desk)).toBe(0);
  });

  it("lists a note in the one it is in, whichever comes first", () => {
    const cards: Given["cards"] = [
      { id: "B", kind: "ノート", name: "中", in: "A", fields: {} },
      { id: "A", kind: "ノート", name: "外", fields: {} },
    ];
    expect(open({ cards }).overview()).toContain("ノート:\n- c2「外」 0 枚\n  - c1「中」 0 枚\n");
  });

  it("lets a script spoil only its own copy", async () => {
    const desk = open(WORLD);
    await run(
      `perula.get("c4").name = "x"; perula.find().forEach((c) => { c.fields = {}; })`,
      desk,
    );
    expect(await run(`return perula.get("c4")`, desk)).toMatchObject({
      name: "そば処いろは",
      fields: { 分類: "店" },
    });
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

  it("takes one script after another, each with changes of its own", async () => {
    const desk = open({ ...WORLD, memories: [{ id: "new1", about: "TRIP", text: "前の" }] });
    const [first, second] = await Promise.all([
      desk.run(`await null; return perula.remember({about: "c4", text: "a"}).id`),
      desk.run(`return perula.remember({id: "new1", text: "b"})`),
    ]);
    expect(first).toMatchObject({ output: '"new2"', changes: [{ id: "new2", text: "a" }] });
    expect(second.changes).toEqual([{ does: "remember", id: "new1", about: "TRIP", text: "b" }]);
    expect(JSON.parse(second.output)).toEqual({ id: "new1", about: "c1", text: "b" });
  });

  it("does not let one that fails take back what the next one did", async () => {
    const desk = open(WORLD);
    const remember = `perula.remember({about: "c4", text: "a"})`;
    await Promise.all([
      desk.run(`for (let i = 0; i < 9; i += 1) await null; throw 1`),
      desk.run(remember),
    ]);
    expect(await run("return perula.memories().length", desk)).toBe(3);
    await Promise.all([
      desk.run(remember.replace('"a"', '"b"')),
      desk.run(`for (let i = 0; i < 9; i += 1) await null; throw 1`),
      desk.run(remember.replace('"a"', '"c"')),
    ]);
    expect(await run("return perula.memories().length", desk)).toBe(5);
  });

  it.each([`perula.forget("m1")`, `perula.remember({about: "me", text: "後"})`])(
    "takes nothing from a script that is over: %s",
    async (late) => {
      const desk = open(WORLD);
      const { changes } = await desk.run(
        `(async () => { for (let i = 0; i < 9; i += 1) await null; try { ${late} } catch {} })()`,
      );
      await desk.run("for (let i = 0; i < 50; i += 1) await null");
      expect(changes).toEqual([]);
      expect(await run("return perula.memories().length", desk)).toBe(2);
    },
  );

  it("tells what went wrong together with what was logged, cut like all else", async () => {
    const { output } = await open(WORLD).run(`console.log(undefined); throw "x"`);
    expect(output).toBe("誤り: x\nlog:\nundefined");
    const long = await open(WORLD).run(`throw "あ".repeat(50000)`);
    expect(long.output.length).toBeLessThan(12_100);
  });

  it("holds as many letters as it says", async () => {
    const remember = (letters: number) =>
      open(WORLD).run(`perula.remember({about: "me", text: "あ".repeat(${letters})})`);
    expect([(await remember(200)).failed, (await remember(201)).failed]).toEqual([false, true]);
  });

  it("keeps the same words about another card, and tells of any failure", async () => {
    const { changes } = await open(WORLD).run(
      `perula.remember({about: "c4", text: "辛いものは苦手"})`,
    );
    expect(changes).toHaveLength(1);
    for (const code of [`perula.forget("m9")`, `throw Symbol("x")`, "throw null"])
      expect(await open(WORLD).run(code)).toMatchObject({ failed: true, changes: [] });
    const desk = open(WORLD);
    expect(await desk.run("throw Object.create(null)")).toMatchObject({ failed: true });
    expect(await run("return 1", desk)).toBe(1);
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

describe("changing cards", () => {
  const all = ["もの", "やること", "予定"];
  const HOME: Given = {
    cards: [
      { id: "TRIP", kind: "ノート", name: "金沢", fields: {}, takes: all },
      { id: "WED", kind: "ノート", name: "結婚式", fields: {}, takes: all },
      {
        id: "BOOK",
        kind: "ノート",
        name: "家計簿",
        fields: { お金: true },
        takes: ["記録"],
        columns: [
          { name: "店", type: "place" },
          { name: "合計", type: "money" },
          { name: "日時", type: "moment" },
          { name: "人数", type: "number" },
        ],
      },
      { id: "SOBA", kind: "もの", name: "そば処", in: "TRIP", fields: { 費用: yen(900) } },
      { id: "LAMP", kind: "もの", name: "灯り", fields: { 棚: "欲しいもの" } },
      { id: "R1", kind: "記録", in: "BOOK", fields: {} },
    ],
  };

  it("hands the iPhone what is changed, and goes on from it", async () => {
    const desk = open(HOME);
    const { changes, failed } = await desk.run(`
      perula.change("c4", {in: "c2", name: " そば ", fields: {費用: {額: 1200, 通貨: "JPY"}, 席: 4, メモ: null}});
      perula.change("c5", {fields: {棚: "部屋", メモ: "高い"}})`);
    expect(failed).toBe(false);
    expect(changes).toEqual([
      {
        does: "change",
        id: "SOBA",
        name: "そば",
        in: "WED",
        fields: { 費用: yen(1200), 席: 4, メモ: null },
      },
      { does: "change", id: "LAMP", fields: { 棚: "部屋", メモ: "高い" } },
    ]);
    expect(await run(`return [perula.get("c4"), perula.find({席: 4}).length]`, desk)).toEqual([
      {
        id: "c4",
        kind: "もの",
        name: "そば",
        in: "c2",
        also: [],
        fields: { 費用: yen(1200), 席: 4 },
      },
      1,
    ]);
    const out = await desk.run(`perula.change("c4", {in: null, fields: {棚: "x"}})`);
    expect(out.changes).toEqual([{ does: "change", id: "SOBA", in: null, fields: { 棚: "x" } }]);
  });

  it("adds what is to be done and plans, which can be found and shown", async () => {
    const desk = open(HOME);
    const { changes } = await desk.run(`
      perula.add({kind: "やること", name: " 電話する ", about: "c4", in: "c1"});
      perula.add({kind: "予定", name: "そば", at: "2027-01-16T12:00"})`);
    expect(changes).toEqual([
      { does: "add", id: "added 7", kind: "やること", name: "電話する", in: "TRIP", about: "SOBA" },
      { does: "add", id: "added 8", kind: "予定", name: "そば", at: "2027-01-16T12:00" },
    ]);
    expect(await run(`return perula.find({kind: ["やること", "予定"]})`, desk)).toEqual([
      {
        id: "c7",
        kind: "やること",
        name: "電話する",
        in: "c1",
        also: [],
        fields: { について: { カード: "c4" } },
      },
      {
        id: "c8",
        kind: "予定",
        name: "そば",
        in: null,
        also: [],
        fields: { 始まる時: "2027-01-16T12:00" },
      },
    ]);
    const { failed } = desk.show({ blocks: [{ type: "cards", ids: ["c1", "c8"] }] }) as {
      failed: string;
    };
    expect(failed).toContain("c8 は足したばかり");
    const kept = await desk.run(`perula.remember({about: "c7", text: "x"})`);
    expect([kept.failed, kept.changes]).toEqual([true, []]);
  });

  it("changes notes and records, and goes on from it", async () => {
    const desk = open(HOME);
    const { changes, output, failed } = await desk.run(`
      perula.change("c1", {name: " 能登 ", date: "2027-01-05"});
      perula.change("c2", {away: true, date: null});
      perula.change("c6", {fields: {合計: {額: 80, 通貨: "JPY"}, 日時: "2027-01-05T12:30", 店: null}});
      return [perula.get("c1").fields.日付, perula.get("c6").fields.合計.額]`);
    expect([failed, output]).toEqual([false, `["2027-01-05",80]`]);
    expect(changes).toEqual([
      { does: "change", kind: "ノート", id: "TRIP", name: "能登", date: "2027-01-05" },
      { does: "change", kind: "ノート", id: "WED", date: null, away: true },
      {
        does: "change",
        kind: "記録",
        id: "R1",
        fields: { 合計: yen(80), 日時: "2027-01-05T12:30", 店: null },
      },
    ]);
  });

  it("dresses a pocket as it is added, or later", async () => {
    const desk = open(HOME);
    const { changes, failed } = await desk.run(`
      perula.add({kind: "ノート", name: "泊まりたい宿", icon: "inn", color: "blue"});
      perula.dress("c1", {icon: "flight"});
      perula.dress("c5", {color: "sky"})`);
    expect(failed).toBe(false);
    expect(changes).toEqual([
      { does: "add", id: "added 7", kind: "ノート", name: "泊まりたい宿" },
      { does: "dress", id: "added 7", icon: "inn", color: "blue" },
      { does: "dress", id: "TRIP", icon: "flight" },
      { does: "dress", id: "LAMP", color: "sky" },
    ]);
    for (const [code, why] of [
      [`perula.dress("c1", {icon: "toString"})`, "というアイコンはありません"],
      [`perula.add({kind: "ノート", name: "x", icon: "rocket"})`, "というアイコンはありません"],
      [`perula.dress("c1", {color: "red"})`, "color は"],
      [`perula.dress("c1", {})`, "dress には"],
      [`perula.add({kind: "もの", name: "x", icon: "inn"})`, "渡せるのは"],
      [`perula.dress(perula.add({kind: "もの", name: "x"}).id, {icon: "inn"})`, "足したばかり"],
    ])
      expect(await desk.run(code as string)).toMatchObject({
        failed: true,
        output: expect.stringContaining(why as string),
        changes: [],
      });
  });

  it("adds a note with things in it, and a record", async () => {
    const desk = open(HOME);
    const { changes, failed } = await desk.run(`
      const note = perula.add({kind: "ノート", name: "引っ越し", date: "2027-03-01"});
      perula.add({kind: "もの", name: "灯り", in: note.id, fields: {費用: 4, メモ: null}});
      perula.add({kind: "もの", link: "https://example.com/a"});
      perula.add({kind: "記録", in: "c3", fields: {店: "見本", 合計: {額: 80, 通貨: "JPY"}}})`);
    expect(failed).toBe(false);
    expect(changes).toEqual([
      { does: "add", id: "added 7", kind: "ノート", name: "引っ越し", date: "2027-03-01" },
      {
        does: "add",
        id: "added 8",
        kind: "もの",
        name: "灯り",
        in: "added 7",
        fields: { 費用: 4 },
      },
      { does: "add", id: "added 9", kind: "もの", link: "https://example.com/a" },
      {
        does: "add",
        id: "added 10",
        kind: "記録",
        in: "BOOK",
        fields: { 店: "見本", 合計: yen(80) },
      },
    ]);
    expect((await desk.run(`perula.change("c8", {name: "x"})`)).output).toContain("足したばかり");
  });

  it("takes away things and records, and has a thing to do done", async () => {
    const desk = open(HOME);
    await desk.run(`perula.add({kind: "やること", name: "電話"})`);
    const { changes } = await desk.run(`perula.remove("c4"); perula.remove("c6")`);
    expect(changes).toEqual([
      { does: "remove", kind: "もの", id: "SOBA" },
      { does: "remove", kind: "記録", id: "R1" },
    ]);
    const todo = open({ cards: [{ id: "CALL", kind: "やること", name: "電話", fields: {} }] });
    const done = await todo.run(`return perula.change("c1", {done: true}).fields.答え`);
    expect([done.output, done.changes]).toEqual([
      `"yes"`,
      [{ does: "change", kind: "やること", id: "CALL", done: true }],
    ]);
    expect((await todo.run(`perula.change("c1", {name: "x"})`)).output).toContain("済んで");
  });

  describe("the memos on a thing", () => {
    const WRITTEN: Given = {
      cards: [
        { id: "TRIP", kind: "ノート", name: "金沢", fields: {}, takes: all },
        {
          id: "DAY",
          kind: "もの",
          name: "一日目",
          in: "TRIP",
          isNoteTheirs: true,
          fields: {
            記事: [
              { id: "a", 見出し: "朝" },
              { id: "b", 写真: true },
              { id: "e", 文章: "遠い" },
              { id: "c", 見せるもの: { カード: "TRIP" } },
              { id: "d", 文章: "静か", 書いた時: "2026-12-01T10:00", 相手が書いた: true },
            ],
          },
        },
      ],
    };

    it("are added, put right and taken away one by one", async () => {
      const desk = open(WRITTEN);
      const { changes, failed } = await desk.run(`
        const it = perula.add({kind: "もの", name: "二日目", in: "c1"});
        perula.addMemo(it.id, "昼");
        perula.addMemo("c2", "晴れ");
        perula.addMemo("c2", "https://example.com");
        perula.changeMemo("c2", "a", "早朝");
        perula.changeMemo("c2", "e", null)`);
      expect(failed).toBe(false);
      expect(changes[1]).toEqual({
        does: "write",
        id: "added 3",
        memos: [{ text: "昼" }],
        gone: [],
      });
      const memos = [{ id: "a", text: "早朝" }, { text: "晴れ" }, { text: "https://example.com" }];
      expect(changes.at(-1)).toEqual({ does: "write", id: "DAY", memos, gone: ["e"] });
      expect(await run(`return perula.get("c2").fields.記事[0]`, desk)).toEqual({
        id: "a",
        文章: "早朝",
      });
      expect(await run(`return perula.find({text: "早朝"}).length`, desk)).toBe(1);
    });

    it("are found as cards only when they are asked for", async () => {
      const desk = open(WRITTEN);
      const found = (asked: string) =>
        run(`return perula.find(${asked}).map((one) => one.memo ?? one.id)`, desk);
      expect(await found(`{in: "c1"}`)).toEqual(["c2"]);
      expect(await found(`{text: "静か"}`)).toEqual(["c2"]);
      expect(await found(`{kind: "メモ", in: "c1"}`)).toEqual(["a", "e", "d"]);
      expect(await found(`{kind: "メモ", in: "c2", text: "静か"}`)).toEqual(["d"]);
      expect(
        await found(`{kind: "メモ", 書いた時: {from: "2026-12-01", to: "2026-12-01"}}`),
      ).toEqual(["d"]);
      expect(await found(`{kind: "メモ", 書いた時: {from: "2026-12-02"}}`)).toEqual([]);
      expect(await found(`{kind: ["もの", "メモ"]}`)).toEqual(["c2", "a", "e", "d"]);
      expect(await run(`return perula.find({kind: "メモ", text: "静か"})`, desk)).toEqual([
        {
          kind: "メモ",
          in: "c2",
          also: [],
          memo: "d",
          fields: { 文章: "静か", 書いた時: "2026-12-01T10:00", 相手が書いた: true },
        },
      ]);
      // As the same script left them.
      expect(
        await run(
          `perula.addMemo("c2", "晴れ"); return perula.find({kind: "メモ", text: "晴れ"}).length`,
          desk,
        ),
      ).toBe(1);
    });

    it("are told as they were after a script that failed", async () => {
      const desk = open(WRITTEN);
      await desk.run(
        `perula.changeMemo("c2", "a", "早朝"); perula.changeMemo("c2", "e", null); no()`,
      );
      const { changes } = await desk.run(`perula.addMemo("c2", "晴れ")`);
      expect(changes).toEqual([{ does: "write", id: "DAY", memos: [{ text: "晴れ" }], gone: [] }]);
    });

    it.each([
      ["a pocket", `addMemo("c1", "x")`, "「もの」"],
      ["no words", `addMemo("c2")`, "2000"],
      ["words that are too long", `addMemo("c2", "x".repeat(2001))`, "2000"],
      ["a memo that is not there", `changeMemo("c2", "z", "x")`, "id ではありません"],
      ["a memo without an id", `changeMemo("c2", undefined, "x")`, "id ではありません"],
      ["a memo of someone else", `changeMemo("c2", "d", null)`, "相手が書いた"],
      ["words for a picture", `changeMemo("c2", "b", "x")`, "言葉のない"],
      ["to take off a picture", `changeMemo("c2", "b", null)`, "言葉のない"],
      ["other words for a note of someone else", `change("c2", {fields: {メモ: "x"}})`, "相手が"],
      ["to take off a note of someone else", `change("c2", {fields: {メモ: null}})`, "相手が"],
      ["them as a field", `change("c2", {fields: {記事: "x"}})`, "変えられません"],
    ])("refuses %s", async (_, call, why) => {
      const { changes, failed, output } = await open(WRITTEN).run(`perula.${call}`);
      expect([changes, failed]).toEqual([[], true]);
      expect(output).toContain(why);
    });
  });

  describe("the page of a pocket", () => {
    const SCREEN = "11111111-1111-4111-8111-111111111111";
    const LAID: Given = {
      ...HOME,
      layouts: [
        {
          ids: ["TRIP"],
          parts: [
            { id: SCREEN, part: "screen", size: "medium" },
            { id: "date", part: "date", size: "medium" },
            { id: "album", part: "album", size: "small" },
          ],
          more: ["map"],
        },
        { ids: ["LAMP"], parts: [{ id: "album", part: "album", size: "medium" }], more: [] },
      ],
    };

    it("is told and laid anew, by the note or by what is in it", async () => {
      const desk = open(LAID);
      const { changes, failed } = await desk.run(`
        const { parts } = perula.layout("c4");
        perula.lay("c1", [{part: "album", size: "large"}, {part: "value", card: "c4", label: "費用"}, parts[0], {part: "map"}]);
        perula.lay("c5", [{id: "album", size: "small"}])`);
      expect(failed).toBe(false);
      expect(changes).toEqual([
        {
          does: "lay",
          id: "TRIP",
          parts: [
            { id: "album", part: "album", size: "large" },
            { part: "value", card: "SOBA", label: "費用", size: "medium" },
            { id: SCREEN, part: "screen", size: "medium" },
            { id: "map", part: "map", size: "medium" },
          ],
        },
        { does: "lay", id: "LAMP", parts: [{ id: "album", part: "album", size: "small" }] },
      ]);
      const now = JSON.parse((await desk.run(`return perula.layout("c1")`)).output);
      expect(now.parts.map(({ part }: { part: string }) => part)).toEqual([
        "album",
        "value",
        "screen",
        "map",
      ]);
      expect([now.parts[1].card, now.more]).toEqual(["c4", ["date"]]);
      const again = await desk.run(`return perula.lay("c1", perula.layout("c1").parts).length`);
      expect(again.output).toBe("4");
    });

    it("stays as it was when the script fails on the way", async () => {
      const desk = open(LAID);
      const { changes } = await desk.run(`perula.lay("c1", [{part: "map"}]); throw new Error("x")`);
      expect(changes).toEqual([]);
      expect((await desk.run(`return perula.layout("c1").more`)).output).toBe(`["map"]`);
    });

    it.each([
      ["no parts", `lay("c1", [])`, "1 つ以上"],
      ["a part there is nothing for", `lay("c1", [{part: "check"}])`, "やること"],
      ["a part that is none", `lay("c1", [{part: "wall"}])`, "part は"],
      ["one that is not there", `lay("c1", [{id: "x"}])`, "ありません"],
      ["one twice", `lay("c1", [{part: "album"}, {id: "album"}])`, "2 つ"],
      ["a size that is none", `lay("c1", [{part: "album", size: "huge"}])`, "size"],
      ["a value there is none of", `lay("c1", [{part: "value", card: "c4", label: "色"}])`, "項目"],
      ["what it does not know", `lay("c1", [{part: "album", color: "red"}])`, "形です"],
      ["a pocket that has no page here", `layout("c2")`, "ここでは"],
    ])("refuses %s", async (_, call, why) => {
      const { changes, failed, output } = await open(LAID).run(`perula.${call}`);
      expect([changes, failed]).toEqual([[], true]);
      expect(output).toContain(why);
    });
  });

  describe("the number at the head of a pocket", () => {
    const paid = (id: string, 日時?: string, 合計?: number, 費目?: string) => ({
      id,
      kind: "記録",
      in: "BOOK",
      fields: {
        ...(日時 && { 日時 }),
        ...(合計 !== undefined && { 合計: yen(合計) }),
        ...(費目 && { 費目 }),
      },
    });
    const SPENT: Given = {
      today: "2027-01-20",
      cards: [
        { id: "BOOK", kind: "ノート", name: "会計", fields: {} },
        paid("A", "2027-01-05T12:30", 1200, "食費"),
        paid("B", "2027-01-06", 800, "食費"),
        paid("C", "2027-01-07", 500),
        paid("D", "2026-12-31", 300),
        paid("E", "2027-01-08", undefined, "食費"),
        paid("F", "2026-12-30", 90, "食費"),
      ],
      layouts: [{ ids: ["BOOK"], parts: [], more: [] }],
    };
    const FOOD = `{label: "今月の食費", tables: {r: {find: {in: "c1"}, take: {yen: "合計", day: "日時", kind: "費目"}}}, value: "sum(i in r, i.yen, month(i.day) == month(today) and i.kind == '食費')", unit: "円", how: "費目が食費の記録を足す"}`;

    it("is worked out from the cards, and tells what it is made of and what was lacking", async () => {
      const desk = open(SPENT);
      const { changes, output } = await desk.run(`return perula.tally("c1", ${FOOD})`);
      // C has no kind and E no amount. D has no kind either, but is of another month.
      expect(JSON.parse(output)).toEqual({ shows: "2,000円", counted: 2, lacking: ["c4", "c6"] });
      const [change] = changes as { does: string; id: string; tally: string }[];
      expect(change).toMatchObject({ does: "tally", id: "BOOK" });
      const kept = change?.tally ?? "";
      expect(JSON.parse(kept).tables.r.find).toEqual({ in: "BOOK" });
      const later = open({
        ...SPENT,
        layouts: [{ ids: ["BOOK"], parts: [], more: [], tally: kept }],
      });
      expect(later.count(kept)).toEqual({
        label: "今月の食費",
        unit: "円",
        how: "費目が食費の記録を足す",
        text: "2,000",
        counted: ["A", "B"],
        lacking: ["C", "E"],
      });
      expect(later.count(kept, "2026-12-31")).toMatchObject({ text: "90", lacking: ["D"] });
      expect(
        JSON.parse((await later.run(`return perula.layout("c1").tally`)).output),
      ).toMatchObject({ tables: { r: { find: { in: "c1" } } } });
      expect((await later.run(`perula.tally("c1", null)`)).changes).toEqual([
        { does: "tally", id: "BOOK", tally: null },
      ]);
    });

    it("goes over more records than a screen shows", async () => {
      const many = Array.from({ length: 2000 }, (_, at) => paid(`M${at}`, "2027-01-02", 1, "食費"));
      const desk = open({ ...SPENT, cards: [...SPENT.cards.slice(0, 1), ...many] });
      const { output } = await desk.run(`return perula.tally("c1", ${FOOD}).shows`);
      expect(output).toBe(`"2,000円"`);
    });

    it("counts memos only where they are asked for", async () => {
      const 記事 = ["2027-01-05T12:30", "2027-01-06T12:30", "2026-12-31T12:30"].map((at, id) => ({
        id: `m${id}`,
        文章: "良い",
        書いた時: at,
      }));
      const desk = open({
        cards: [
          { id: "TRIP", kind: "ノート", name: "本", fields: {} },
          { id: "ONE", kind: "もの", name: "甲", in: "TRIP", fields: { 記事 } },
          { id: "TWO", kind: "もの", name: "乙", in: "TRIP", fields: {} },
        ],
        layouts: [{ ids: ["TRIP"], parts: [], more: [] }],
      });
      const shows = async (find: string, take = "{}") =>
        (
          await desk.run(
            `return perula.tally("c1", {label: "数", tables: {r: {find: ${find}, take: ${take}}}, value: "count(i in r)", how: "数える"}).shows`,
          )
        ).output;
      expect(await shows(`{in: "c1"}`)).toBe(`"2"`);
      expect(
        await shows(
          `{in: "c1", kind: "メモ", 書いた時: {from: "2027-01"}}`,
          `{at: "書いた時", words: "文章"}`,
        ),
      ).toBe(`"2"`);
      expect(await shows(`{in: "c1", kind: "メモ"}`)).toBe(`"3"`);
    });

    it("says so when what it is drawn from is gone", () => {
      const desk = open({ cards: [], layouts: [] });
      const kept = `{"label":"a","tables":{"r":{"take":{"yen":"合計"}}},"value":"sum(i in r, i.yen)","how":"b"}`;
      expect(desk.count(kept)).toHaveProperty("failed");
    });

    it.each([
      ["a number written by hand", FOOD.replace(/value: "[^"]*"/, `value: "2000"`), "value の式で"],
      ["no cards at all", `{label: "a", tables: {}, value: "1", how: "b"}`, "tables が要ります"],
      ["no word of how", FOOD.replace(/, how: "[^"]*"/, ""), "how は"],
      [
        "words for a number",
        FOOD.replace(/value: "[^"]*"/, `value: "names(i in r, i.name)"`),
        "no number",
      ],
      ["a field no card has", FOOD.replace("合計", "値段"), "値段"],
      ["what it does not know", FOOD.replace("label:", "color: 1, label:"), "渡せるのは"],
    ])("refuses %s", async (_, tally, why) => {
      const { changes, failed, output } = await open(SPENT).run(`perula.tally("c1", ${tally})`);
      expect([changes, failed]).toEqual([[], true]);
      expect(output).toContain(why);
    });
  });

  it("leaves everything as it was when the script fails on the way", async () => {
    const desk = open(HOME);
    await desk.run(`perula.change("c4", {name: "一"})`);
    const { changes, failed } = await desk.run(`
      perula.change("c4", {name: "二", in: null});
      perula.add({kind: "やること", name: "x"});
      throw new Error("x")`);
    expect([changes, failed]).toEqual([[], true]);
    expect(await run(`return [perula.get("c4").name, perula.get("c4").in]`, desk)).toEqual([
      "一",
      "c1",
    ]);
    expect(await run(`return perula.get("c7")`, desk)).toContain("ありません");
    const next = await desk.run(`return perula.add({kind: "やること", name: "y"}).id`);
    expect([next.output, next.changes]).toEqual([
      `"c7"`,
      [{ does: "add", id: "added 7", kind: "やること", name: "y" }],
    ]);
  });

  it.each([
    ["a card that isn't there", `change("c9", {name: "x"})`, "ありません"],
    ["a name for a record", `change("c6", {name: "x"})`, "記録の change"],
    ["a column there is none of", `change("c6", {fields: {色: "x"}})`, "欄は 店、合計"],
    ["an amount in no currency", `change("c6", {fields: {合計: 5}})`, "{額, 通貨}"],
    ["words for a number", `change("c6", {fields: {人数: "二人"}})`, "数"],
    ["a day that is none", `change("c6", {fields: {日時: "2027-02-30"}})`, "2026-07-15"],
    ["no fields of a record", `change("c6", {fields: {}})`, "記録の change"],
    ["fields for a note", `change("c1", {fields: {日付: "x"}})`, "ノートの change"],
    ["a note's day that is none", `change("c1", {date: "来週"})`, "date"],
    ["nothing of a note", `change("c1", {})`, "1 つもありません"],
    ["a day for a note of records", `change("c3", {date: "2027-01-05"})`, "name だけ"],
    ["taking away a note", `remove("c1")`, "片付け"],
    ["a record in no note", `add({kind: "記録", fields: {店: "x"}})`, "in"],
    [
      "a record in a note of things",
      `add({kind: "記録", in: "c1", fields: {店: "x"}})`,
      "入れられません",
    ],
    ["a record without a word", `add({kind: "記録", in: "c3"})`, "fields"],
    ["a thing without a name or a link", `add({kind: "もの"})`, "name"],
    ["a time for a thing", `add({kind: "もの", name: "x", at: "2027-01-16T12:00"})`, "渡せるのは"],
    ["nothing to change", `change("c4", {})`, "1 つもありません"],
    ["what it does not know", `change("c4", {note: "x"})`, "渡してください"],
    ["fields that are none", `change("c4", {fields: null})`, "渡してください"],
    ["a name that says nothing", `change("c4", {name: " "})`, "name"],
    ["a name that is too long", `change("c4", {name: "x".repeat(101)})`, "name"],
    ["a home that is no note", `change("c4", {in: "c5"})`, "ノートではありません"],
    ["a note that doesn't take it", `change("c4", {in: "c3"})`, "入れられません"],
    ["what the iPhone fills in", `change("c4", {fields: {行った: true}})`, "変えられません"],
    ["a field outside any note", `change("c5", {fields: {費用: 1}})`, "メモ"],
    ["a field as it leaves the note", `change("c4", {in: null, fields: {席: 1}})`, "メモ"],
    ["a shelf inside a note", `change("c4", {fields: {棚: "x"}})`, "棚"],
    ["a field without a name", `change("c4", {fields: {" ": 1}})`, "名前"],
    ["a field with a long name", `change("c4", {fields: {["x".repeat(31)]: 1}})`, "名前"],
    ["a value of another form", `change("c4", {fields: {席: [1]}})`, "入れられるのは"],
    [
      "an amount in no currency",
      `change("c4", {fields: {席: {額: 1, 通貨: "円"}}})`,
      "入れられるのは",
    ],
    [
      "an amount of more parts",
      `change("c4", {fields: {席: {額: 1, 通貨: "JPY", 税: 1}}})`,
      "入れられるのは",
    ],
    ["a longer currency", `change("c4", {fields: {席: {額: 1, 通貨: "JPYX"}}})`, "入れられるのは"],
    [
      "a currency after more",
      `change("c4", {fields: {席: {額: 1, 通貨: "xJPY"}}})`,
      "入れられるのは",
    ],
    ["a number past counting", `change("c4", {fields: {席: 1e15}})`, "入れられるのは"],
    ["nothing at all for a value", `change("c4", {fields: {席: undefined}})`, "入れられるのは"],
    ["fields in a list", `change("c4", {fields: ["x"]})`, "渡してください"],
    [
      "a plan at a list",
      `add({kind: "予定", name: "x", at: ["2027-01-16T12:00"]})`,
      "at が要ります",
    ],
    ["a plan at no words", `add({kind: "予定", name: "x", at: 20270116})`, "at が要ります"],
    ["words that say nothing", `change("c4", {fields: {席: ""}})`, "入れられるのは"],
    ["words that are too long", `change("c4", {fields: {席: "x".repeat(1001)}})`, "入れられるのは"],
    ["a kind that can't be added", `add({kind: "店", name: "x"})`, "足せるのは"],
    ["an addition without a name", `add({kind: "やること"})`, "name"],
    ["an addition with more", `add({kind: "やること", name: "x", fields: {席: 4}})`, "渡せるのは"],
    ["one where it isn't taken", `add({kind: "やること", name: "x", in: "c3"})`, "入れられません"],
    ["one about a note", `add({kind: "やること", name: "x", about: "c1"})`, "about"],
    [
      "something to do at a time",
      `add({kind: "やること", name: "x", at: "2027-01-16T12:00"})`,
      "「予定」です",
    ],
    ["a plan without a time", `add({kind: "予定", name: "x"})`, "at が要ります"],
    ["a plan of only a day", `add({kind: "予定", name: "x", at: "2027-01-16"})`, "at が要ります"],
    [
      "a plan on a day there isn't",
      `add({kind: "予定", name: "x", at: "2027-02-30T12:00"})`,
      "at が要ります",
    ],
  ])("refuses %s", async (_, call, why) => {
    const { changes, failed, output } = await open(HOME).run(`perula.${call}`);
    expect([changes, failed]).toEqual([[], true]);
    expect(output).toContain(why);
  });

  it("takes what is just as long or as large as it may be", async () => {
    const { failed, changes } = await open(HOME).run(`
      perula.change("c4", {name: " " + "x".repeat(100) + " ", fields: {["y".repeat(30)]: "z".repeat(1000), 席: 999999999999999}})`);
    expect([failed, changes.length]).toEqual([false, 1]);
  });

  it("leaves behind what was known in the project it goes out of", async () => {
    const desk = open(HOME);
    await desk.run(`perula.change("c4", {fields: {メモ: "m"}})`);
    const fields = { 費用: yen(900), メモ: "m" };
    expect(await run(`return perula.get("c4").fields`, desk)).toEqual(fields);
    await desk.run(`perula.change("c4", {in: null, fields: {棚: "s"}})`);
    await desk.run(`perula.change("c4", {in: null})`);
    expect(await run(`return perula.get("c4").fields`, desk)).toEqual({ メモ: "m", 棚: "s" });
  });

  it("takes a field away, and leaves what the iPhone filled in", async () => {
    const cards = HOME.cards.map((card, index) =>
      index === 3 ? { ...card, fields: { ...card.fields, 要約: "手打ち" } } : card,
    );
    const desk = open({ ...HOME, cards });
    await desk.run(`perula.change("c4", {fields: {費用: null}})`);
    expect(await run(`return perula.get("c4").fields`, desk)).toEqual({ 要約: "手打ち" });
    await desk.run(`perula.change("c4", {in: null})`);
    expect(await run(`return perula.get("c4").fields`, desk)).toEqual({ 要約: "手打ち" });
  });

  it.each(
    "名前 ノート 予定 やること 作った時 日付 しまった お金 リンク 本文 要約 始まり 終わり 営業時間 行った 行った時 地域 住所 駅 位置 確か 写真 写真の文字 頼んだ言葉 明細 分担 始まる時 について 答え 答えた時".split(
      " ",
    ),
  )("changes no %s", async (field) => {
    const { changes, output } = await open(HOME).run(
      `perula.change("c4", {fields: {${field}: 1}})`,
    );
    expect([changes, output]).toEqual([[], expect.stringContaining("変えられません")]);
  });

  it("forgets the names a failed script gave", async () => {
    const desk = open(HOME);
    await desk.run(`perula.change("c4", {fields: {席: 1}}); throw new Error("x")`);
    expect(await run(`return perula.find({席: 1})`, desk)).toContain("持つカードはありません");
    expect(await run(`return perula.find({棚: "欲しいもの"}).length`, desk)).toBe(1);
  });

  it("changes as many as it says at a time, whatever is remembered beside", async () => {
    const many = (count: number) =>
      open(HOME).run(`perula.remember({about: "me", text: "x"});
        for (let i = 0; i < ${count}; i++) perula.change("c4", {name: "x" + i})`);
    expect((await many(50)).changes).toHaveLength(51);
    expect((await many(51)).output).toContain("50 枚");
    const added = await open(HOME).run(
      `for (let i = 0; i < 51; i++) perula.add({kind: "やること", name: "x"})`,
    );
    expect(added.output).toContain("50 枚");
  });

  it("changes nothing once the script is over", async () => {
    const desk = open(HOME);
    for (const call of [`change("c4", {name: "x"})`, `add({kind: "やること", name: "x"})`]) {
      await desk.run(`globalThis.later = () => perula.${call}`);
      expect(() => (globalThis as unknown as { later: () => void }).later()).toThrow("await");
    }
    expect(await run(`return perula.get("c4").name`, desk)).toBe("そば処");
  });
});

describe("telling what there is", () => {
  it("lists the notes in each other, the columns, the fields in use, and what is remembered", () => {
    expect(open(WORLD).overview()).toBe(
      [
        "本人(me) 覚えていること: 辛いものは苦手",
        "ノート:",
        "- c1「金沢」 2 枚 日付 2027-01-16 覚えていること: 歩くのは少なめ",
        "  - c2「食べる所」 1 枚",
        "- c3「家計簿」 3 枚 欄: 金額(money)",
        "種類と、使われている項目:",
        "- ノート 3 枚: 日付(日付)",
        "- もの 2 枚: 分類(文字)、始まり(日時)、終わり(日付)",
        "- 予定 1 枚: 始まる時(日時)",
        "- 記録 3 枚: 金額(金額)、について(カード)",
        "- 展示 1 枚: 人(一覧)、席(数)、行った(オンオフ)、メモ(文字)、相手(カード)",
      ].join("\n"),
    );
  });

  it("leaves room for the notes beside much that is remembered", () => {
    const memories = Array.from({ length: 200 }, (_, id) => ({
      id: `m${id}`,
      about: "me",
      text: `${id}`.padEnd(190, "あ"),
    }));
    const told = open({ ...WORLD, memories }).overview();
    expect(told).toContain("「金沢」");
    expect(told).toContain("終わり(日付)");
    expect(told.length).toBeLessThan(20_000);
  });

  it("is never more than the server takes", () => {
    const cards = Array.from({ length: 2000 }, (_, id) => ({
      id: `${id}`,
      kind: id % 2 ? "ノート" : `種類${id}`,
      name: "名前",
      fields: { [`項目${id}`]: 1 },
    }));
    const memories = Array.from({ length: 2000 }, (_, id) => ({
      id: `m${id}`,
      about: id % 2 ? "me" : `${id}`,
      text: "あ".repeat(200),
    }));
    const told = open({ cards, memories }).overview();
    expect(told.length).toBeLessThan(19_200);
    expect(told.match(/長いので切りました/g)).toHaveLength(4);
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

  it("shows the pocket that each card is in, once", () => {
    expect(show({ type: "pockets", ids: ["c4", "c2", "c7"] })).toEqual({
      blocks: [
        {
          type: "pockets",
          pockets: [
            { id: "TRIP", name: "金沢", facts: [] },
            { id: "BOOK", name: "家計簿", facts: [] },
          ],
        },
      ],
    });
  });
  it("leaves it to the iPhone what all the pockets are, and what a loose thing is in", () => {
    expect(show({ type: "pockets" })).toEqual({ blocks: [{ type: "pockets" }] });
    const cards = [{ id: "LAMP", kind: "もの", name: "灯り", fields: {} }];
    expect(open({ cards }).show({ blocks: [{ type: "pockets", ids: ["c1"] }] })).toEqual({
      blocks: [{ type: "pockets", pockets: [{ id: "LAMP", name: "灯り", facts: [] }] }],
    });
  });
  it("comes to an end with notes that are in each other", () => {
    const cards = ["A", "B"].map((id, index) => ({
      id,
      kind: "ノート",
      in: "BA"[index] ?? "",
      fields: {},
    }));
    expect(open({ cards }).show({ blocks: [{ type: "pockets", ids: ["c1"] }] })).toMatchObject({
      blocks: [{ type: "pockets", pockets: [{ facts: [] }] }],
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
    ["a field every object has", [{ type: "cards", ids: ["c4"], fields: ["toString"] }]],
    ["no cards at all", [{ type: "cards" }]],
    ["fields that are no list", [{ type: "cards", ids: ["c4"], fields: null }]],
    ["a pocket that isn't there", [{ type: "pockets", ids: ["c99"] }]],
    ["the pocket of what is in none", [{ type: "pockets", ids: ["c10"] }]],
    ["pockets of nothing", [{ type: "pockets", ids: [] }]],
    ["no memories at all", [{ type: "memories" }]],
    ["a memory that isn't there", [{ type: "memories", ids: ["m9"] }]],
    ["an empty list", [{ type: "check", items: [] }]],
    ["a label of nothing", [{ type: "bars", items: [{ label: " ", value: 1 }] }]],
    ["a value in words", [{ type: "bars", items: [{ label: "x", value: "3" }] }]],
    ["a time with more behind it", [{ type: "times", items: [{ at: "9:055", label: "x" }] }]],
    ["a time without a label", [{ type: "times", items: [{ at: "9:05" }] }]],
    ["nothing to choose", [{ type: "choice", options: ["x", " "] }]],
    ["seven to choose from", [{ type: "choice", options: "1234567".split("") }]],
    ["a time of no day", [{ type: "times", items: [{ at: "25:00", label: "x" }] }]],
    ["less than nothing", [{ type: "bars", items: [{ label: "x", value: -1 }] }]],
    ["a choice of one", [{ type: "choice", options: ["はい"] }]],
    ["too much", Array.from({ length: 13 }, () => ({ type: "check", items: ["x"] }))],
  ])("says why it can't show %s", (_, blocks) => {
    expect(show(...blocks)).toEqual({ failed: expect.any(String) });
  });
  it("draws as much as there may be, nothing included", () => {
    const most = Array.from({ length: 12 }, () => ({
      type: "choice",
      options: "123456".split(""),
    }));
    expect(show(...most)).toEqual({ blocks: most });
    const bars = { type: "bars", items: [{ label: "x", value: 0 }] };
    expect(show({ ...bars, unit: " " })).toEqual({ blocks: [bars] });
  });

  it("puts cards in the order of when they begin, and leaves those of one time as given", () => {
    const at = (id: string, fields: Given["cards"][number]["fields"]) => ({
      id,
      kind: "予定",
      fields,
    });
    const desk = open({
      cards: [
        at("late", { 日付: "2027-01-03" }),
        at("b", { 始まり: "2027-01-02", 日付: "2027-01-09" }),
        at("a", { 始まり: "2027-01-02" }),
        at("first", { 始まる時: "2027-01-01T09:00", 始まり: "2027-01-08" }),
      ],
    });
    const drawn = desk.show({ blocks: [{ type: "cards", ids: ["c1", "c3", "c2", "c4"] }] });
    expect(drawn).toMatchObject({
      blocks: [{ cards: [{ id: "first" }, { id: "a" }, { id: "b" }, { id: "late" }] }],
    });
  });

  it("keeps the order given where a card has no time", () => {
    const drawn = show({ type: "cards", ids: ["c5", "c4", "c6", "c10"], fields: ["人"] });
    expect(drawn).toMatchObject({
      blocks: [
        {
          cards: [
            { id: "SHOW" },
            { id: "SOBA" },
            { id: "BUS" },
            { id: "PAIR", facts: [{ value: ["ケン", "ミオ"] }] },
          ],
        },
      ],
    });
  });

  describe("the look of a screen that is kept", () => {
    const rows = [
      { name: "みなと食堂", score: 4, why: "席が多い" },
      { name: "灯台グリル", score: 5, why: "海が見える" },
    ];
    const look = {
      type: "screen",
      tables: { p: { rows } },
      groups: [
        {
          title: "点で比べる",
          children: [
            { t: "bars", of: "p", as: "i", name: "i.name", value: "i.score" },
            { t: "list", of: "p", as: "i", child: { t: "text", text: "{i.name}: {i.why}" } },
          ],
        },
      ],
    };
    const keep = { name: "点で比べる", when: "候補を点で比べる時" };
    type Kept = { does: string; id: string; name: string; when: string; design: string };
    const keeping = (desk = open(WORLD), more = {}) =>
      desk.show({ blocks: [{ ...look, keep, ...more }] }) as unknown as {
        blocks: unknown[];
        changes: Kept[];
        failed?: string;
      };
    const again = () => {
      const [form] = keeping().changes;
      return open({
        ...WORLD,
        forms: [{ id: "LONG", name: keep.name, when: keep.when, design: form?.design ?? "" }],
      });
    };

    it("holds nothing of what it was filled with", () => {
      const { blocks, changes } = keeping();
      expect(changes).toMatchObject([{ does: "keepForm", ...keep }]);
      expect(changes[0]?.design).not.toMatch(/みなと|灯台|席|海/);
      expect(JSON.parse(changes[0]?.design ?? "")).toMatchObject({
        tables: { p: ["name", "score", "why"] },
      });
      expect(blocks).toMatchObject([
        { type: "screen" },
        { type: "forms", forms: [{ id: changes[0]?.id, ...keep }] },
      ]);
      expect(JSON.stringify(blocks[0])).not.toContain("keep");
    });
    it("is not kept with words of this time in it", () => {
      const titled = (title: string) => ({ groups: [{ ...look.groups[0], title }] });
      for (const held of ["みなと食堂の点", "2027-01-09 の店", "https://example.com/a"])
        expect(keeping(undefined, titled(held)).failed).toContain("今回の中身");
      const named = { keep: { ...keep, name: "灯台グリルなど" } };
      expect(keeping(undefined, named).failed).toContain("灯台グリル");
    });
    it("is filled anew", () => {
      const desk = again();
      expect(desk.overview()).toContain(
        "f1「点で比べる」 候補を点で比べる時。tables: p{name, score, why}",
      );
      const filled = (given: unknown[]) =>
        desk.show({ blocks: [{ type: "form", id: "f1", tables: { p: { rows: given } } }] });
      const shown = filled([{ name: "白い皿", score: 3, why: "軽い" }]);
      expect(shown).toMatchObject({ blocks: [{ type: "screen" }] });
      expect(JSON.stringify(shown)).toContain("白い皿");
      expect(filled([{ name: "白い皿", score: 3 }])).toEqual({
        failed: expect.stringContaining("why"),
      });
      expect(desk.show({ blocks: [{ type: "form", id: "f1" }] })).toEqual({
        failed: expect.stringContaining("tables の p"),
      });
    });
    it("is mended, listed and dropped under the id it is kept by", async () => {
      const desk = again();
      expect(await run(`return perula.form("f1").name`, desk)).toBe(keep.name);
      expect(keeping(desk).failed).toContain("もう f1 に");
      const mended = keeping(desk, { keep: { id: "f1", ...keep, when: "皿を比べる時" } });
      expect(mended.changes).toMatchObject([{ does: "keepForm", id: "LONG" }]);
      expect(desk.show({ blocks: [{ type: "forms" }] })).toEqual({
        blocks: [{ type: "forms", forms: [{ id: "LONG", ...keep, when: "皿を比べる時" }] }],
      });
      const thrown = await desk.run(`perula.dropForm("f1"); throw new Error("x")`);
      expect(thrown.changes).toEqual([]);
      const { changes } = await desk.run(`perula.dropForm("f1")`);
      expect(changes).toEqual([{ does: "dropForm", id: "LONG" }]);
      expect(desk.show({ blocks: [{ type: "forms" }] })).toHaveProperty("failed");
    });
  });

  describe("on a map", () => {
    const placed = (...blocks: unknown[]) =>
      openWith(
        {
          cards: [
            ...WORLD.cards,
            {
              id: "DINNER",
              kind: "予定",
              name: "夕飯",
              fields: { 始まる時: "2027-01-16T18:30", について: { カード: "SOBA" } },
            },
          ],
        },
        (one, other) => (one === other && ["SOBA", "SHOW"].includes(one) ? 0 : undefined),
        screensWith(engine),
      ).show({ blocks });
    it("puts the cards in the order given, and a plan where what it is about is", () => {
      expect(
        placed({ type: "map", ids: ["c5", "c11"], by: "walk" }, { type: "map", ids: ["c4"] }),
      ).toEqual({
        blocks: [
          {
            type: "map",
            stops: [
              { id: "SHOW", name: "ガラス展" },
              { id: "SOBA", name: "そば処いろは", at: "18:30" },
            ],
            by: "walk",
          },
          { type: "map", stops: [{ id: "SOBA", name: "そば処いろは" }] },
        ],
      });
    });
    it("says when, and leaves out what is not known", () => {
      const at = (...times: string[]) =>
        placed({ type: "map", ids: ["c5", "c11"], at: times }) as unknown as {
          blocks: { stops: { at?: string }[] }[];
        };
      expect(at("9:05", "").blocks[0]?.stops.map((stop) => stop.at)).toEqual(["9:05", "18:30"]);
      expect(at("", "19:00").blocks[0]?.stops.map((stop) => stop.at)).toEqual([undefined, "19:00"]);
    });
    it.each([
      ["a time of no day", { ids: ["c4"], at: ["25:00"] }, "形が違います"],
      ["fewer times than places", { ids: ["c4", "c5"], at: ["9:00"] }, "同じ数"],
      ["a card without a place", { ids: ["c4", "c6"] }, "c6 は場所の分からない"],
      ["a card that isn't there", { ids: ["c99"] }, "c99"],
      ["no cards", { ids: [] }, "形が違います"],
      ["eleven", { ids: Array.from({ length: 11 }, () => "c4") }, "形が違います"],
      ["a way it does not know", { ids: ["c4"], by: "boat" }, "形が違います"],
    ])("says why it can't show %s", (_, map, why) => {
      expect(placed({ type: "map", ...map })).toEqual({ failed: expect.stringContaining(why) });
    });
  });

  it.each([undefined, null, {}, { blocks: "x" }, { blocks: [null] }])("survives %j", (input) => {
    expect(open(WORLD).show(input)).toEqual({ failed: expect.any(String) });
  });
});

describe("arranging plans and things to do", () => {
  const plan = (id: string, name: string, at: string, more = {}) => ({
    id,
    kind: "予定",
    name,
    fields: { 始まる時: at, ...more },
  });
  const HOME: Given = {
    cards: [
      { id: "SOBA", kind: "もの", name: "そば処", fields: {} },
      plan("LUNCH", "ご飯", "2027-01-16T18:30"),
      { id: "CALL", kind: "やること", name: "電話", fields: {} },
      plan("DONE", "済み", "2027-01-17T12:00", { 答え: "yes" }),
    ],
  };

  it("changes them, and goes on from it", async () => {
    const desk = open(HOME);
    const { changes, failed } = await desk.run(`
      perula.change("c2", {name: " 夕飯 ", at: "2027-01-16T19:00", about: "c1", link: "https://example.com/a"});
      perula.change("c3", {link: "http://example.com"})`);
    expect(failed).toBe(false);
    expect(changes).toEqual([
      {
        does: "change",
        kind: "予定",
        id: "LUNCH",
        name: "夕飯",
        at: "2027-01-16T19:00",
        about: "SOBA",
        link: "https://example.com/a",
      },
      { does: "change", kind: "やること", id: "CALL", link: "http://example.com" },
    ]);
    const now = {
      始まる時: "2027-01-16T19:00",
      について: { カード: "c1" },
      リンク: "https://example.com/a",
    };
    expect(await run(`return perula.get("c2")`, desk)).toMatchObject({ name: "夕飯", fields: now });
    const next = await desk.run(`return perula.change("c2", {about: null, link: null}).fields`);
    expect(JSON.parse(next.output)).toEqual({ 始まる時: "2027-01-16T19:00" });
    expect(next.changes).toEqual([
      { does: "change", kind: "予定", id: "LUNCH", about: null, link: null },
    ]);
  });

  it("takes them away, and gives their names to no other", async () => {
    const desk = open(HOME);
    const { changes } = await desk.run(`perula.remove("c2"); perula.remove("c3")`);
    expect(changes).toEqual([
      { does: "remove", kind: "予定", id: "LUNCH" },
      { does: "remove", kind: "やること", id: "CALL" },
    ]);
    expect(await run(`return perula.get("c2")`, desk)).toContain("ありません");
    // Its time is free again.
    const added = await desk.run(
      `return perula.add({kind: "予定", name: "x", at: "2027-01-16T18:30", link: "https://example.com"})`,
    );
    expect(JSON.parse(added.output)).toMatchObject({
      id: "c5",
      fields: { 始まる時: "2027-01-16T18:30", リンク: "https://example.com" },
    });
    expect(added.changes).toEqual([
      {
        does: "add",
        id: "added 5",
        kind: "予定",
        name: "x",
        at: "2027-01-16T18:30",
        link: "https://example.com",
      },
    ]);
  });

  it("puts back what a script that fails took away", async () => {
    const desk = open(HOME);
    await desk.run(
      `perula.remove("c2"); perula.add({kind: "やること", name: "x"}); throw new Error("x")`,
    );
    expect(await run(`return perula.get("c2").name`, desk)).toBe("ご飯");
    expect(await run(`return perula.add({kind: "やること", name: "y"}).id`, desk)).toBe("c5");
  });

  it.each([
    ["2027-01-16T18:30", true],
    ["2027-01-16T17:31", true],
    ["2027-01-16T19:29", true],
    ["2027-01-16T17:30", false],
    ["2027-01-16T19:30", false],
    ["2027-01-17T18:30", false],
    // What is done is in no one's way.
    ["2027-01-17T12:00", false],
  ])("does not put a plan at %s over another: %s", async (at, isRefused) => {
    const add = (more: string) =>
      open(HOME).run(`return perula.add({kind: "予定", name: "x", at: "${at}"${more}})`);
    const { failed, output, changes } = await add("");
    expect([failed, changes.length]).toEqual([isRefused, isRefused ? 0 : 1]);
    if (isRefused) expect(output).toContain("c2「ご飯」2027-01-16T18:30");
    expect((await add(", overlap: true")).failed).toBe(false);
  });

  it("moves a plan past itself, but not onto another", async () => {
    const desk = open({ cards: [...HOME.cards, plan("LATE", "映画", "2027-01-16T21:00")] });
    expect((await desk.run(`perula.change("c2", {at: "2027-01-16T19:00"})`)).failed).toBe(false);
    const onto = await desk.run(`perula.change("c2", {at: "2027-01-16T20:30"})`);
    expect([onto.failed, onto.changes]).toEqual([true, []]);
    expect(onto.output).toContain("c5「映画」");
    const over = await desk.run(`perula.change("c2", {at: "2027-01-16T20:30", overlap: true})`);
    expect(over.changes).toEqual([
      { does: "change", kind: "予定", id: "LUNCH", at: "2027-01-16T20:30" },
    ]);
    // One added just before counts as well.
    await desk.run(`perula.add({kind: "予定", name: "朝", at: "2027-01-18T08:00"})`);
    const twice = await desk.run(`perula.add({kind: "予定", name: "朝", at: "2027-01-18T08:00"})`);
    expect(twice.output).toContain("c6「朝」");
  });

  it.each([
    ["nothing", `change("c2", {})`, "1 つもありません"],
    ["what it does not know", `change("c2", {fields: {メモ: "x"}})`, "渡してください"],
    ["a name that says nothing", `change("c2", {name: " "})`, "name"],
    ["a day without a time", `change("c2", {at: "2027-01-20"})`, "at は"],
    ["no time at all", `change("c2", {at: null})`, "at は"],
    ["a time for a thing to do", `change("c3", {at: "2027-01-20T10:00"})`, "時刻は付けられません"],
    ["what it is about, when that is no thing", `change("c2", {about: "c3"})`, "「もの」の id"],
    ["a link that is none", `change("c2", {link: "example.com"})`, "link は"],
    ["a link to something else", `change("c2", {link: "tel:110"})`, "link は"],
    ["a link with a space", `change("c2", {link: "https://a.jp/ b"})`, "link は"],
    [
      "a link that is too long",
      `change("c2", {link: "https://a.jp/" + "x".repeat(2000)})`,
      "link は",
    ],
    [
      "a link that is none, on a new one",
      `add({kind: "やること", name: "x", link: "x"})`,
      "link は",
    ],
    ["one that is done", `change("c4", {name: "x"})`, "済んでいる"],
    ["taking away one that is done", `remove("c4")`, "済んでいる"],
    ["taking away what is not there", `remove("c9")`, "ありません"],
    [
      "one that was just added",
      `change(perula.add({kind: "やること", name: "x"}).id, {name: "y"})`,
      "足したばかり",
    ],
  ])("refuses %s", async (_, code, why) => {
    const { failed, output, changes } = await open(HOME).run(`perula.${code}`);
    expect([failed, changes]).toEqual([true, []]);
    expect(output).toContain(why);
  });
});

describe("a plan of the calendar outside the app", () => {
  const CALENDAR: Given = {
    cards: [
      {
        id: "calendar a",
        kind: "カレンダーの予定",
        name: "歯医者",
        fields: { 始まる時: "2027-01-16T15:00", 終わる時: "2027-01-16T15:30" },
      },
    ],
  };
  it("is found, and is in the way of a new plan", async () => {
    const desk = open(CALENDAR);
    expect(
      await run(`return perula.find({始まる時: "2027-01-16"}).map((c) => c.name)`, desk),
    ).toEqual(["歯医者"]);
    const add = `perula.add({kind: "予定", name: "ご飯", at: "2027-01-16T15:30"})`;
    expect(await desk.run(add)).toMatchObject({
      failed: true,
      output: expect.stringContaining("歯医者"),
    });
  });
  it.each([`perula.change("c1", {name: "x"})`, `perula.remove("c1")`])(
    "can't be touched by %s",
    async (code) => {
      expect(await open(CALENDAR).run(code)).toMatchObject({ failed: true, changes: [] });
    },
  );
});
