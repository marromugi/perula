import { describe, expect, it } from "vitest";
import * as engine from "../src/tool/engine.mjs";
import { type Drawn, parts } from "../src/tool/engine.mjs";
import { type Given, open } from "../src/turn/cards.mjs";
import { screensWith } from "../src/turn/screens.mjs";
import { toolsFor } from "../src/turn/tools";

const receipt = (id: string, name: string, 額: number, 日: string, 費目: string) => ({
  id,
  kind: "記録",
  name,
  in: "BOOK",
  fields: { 金額: { 額, 通貨: "JPY" }, 日付: `2026-12-${日}`, 費目 },
});
const room = (id: string, name: string, 家賃: number, 駅まで: number) => ({
  id,
  kind: "もの",
  name,
  in: "ROOMS",
  fields: { 家賃, 駅まで },
});
const GIVEN: Given = {
  today: "2026-12-29",
  cards: [
    { id: "BOOK", kind: "ノート", name: "家計簿", fields: {} },
    { id: "ROOMS", kind: "ノート", name: "部屋さがし", fields: {} },
    receipt("R1", "あおば食堂", 1280, "28", "食費"),
    receipt("R2", "電気代", 6420, "26", "光熱費"),
    receipt("R3", "まるや商店", 3150, "24", "食費"),
    receipt("R4", "ひので薬局", 1600, "12", "日用品"),
    room("GREEN", "みどり台", 8.2, 6),
    room("RIVER", "川ぞい", 7.4, 14),
    { id: "TASK", kind: "やること", name: "切符を取る", in: "ROOMS", fields: {} },
  ],
};
type Node = Record<string, unknown>;
type Screen = { tables?: Node; state?: Node; groups: Node[] };
const text = (words: string, more: Node = {}) => ({ t: "text", text: words, ...more });
const row = (...children: Node[]) => ({ t: "row", children });
const equal = (...children: Node[]) => ({ t: "equal", children });
const button = (words: string, more: Node = {}) => ({
  t: "button",
  text: words,
  do: { say: words },
  ...more,
});

const MONEY: Screen = {
  tables: { r: { find: { in: "c1" }, take: { yen: "金額", day: "日付", kind: "費目" } } },
  groups: [
    {
      children: [
        {
          t: "number",
          label: "今月使ったお金",
          value: "{num(sum(i in r, i.yen, month(i.day) == month(today)))}",
          unit: "円",
          huge: true,
        },
        { t: "ratio", of: "r", as: "i", name: "i.kind", value: "i.yen", unit: "円" },
      ],
    },
    {
      title: "週ごと",
      card: true,
      children: [
        {
          t: "bars",
          of: "r",
          as: "i",
          name: "date(week(i.day))",
          value: "i.yen",
          sort: "i.day",
          where: "days(i.day, today) < 28",
        },
      ],
    },
    {
      title: "最近のレシート",
      card: true,
      children: [
        {
          t: "list",
          of: "r",
          as: "i",
          sort: "i.day",
          desc: true,
          child: row(text("{date(i.day)}", { size: "small" }), text("{i.name}", { fill: true }), {
            t: "number",
            value: "{num(i.yen)}",
            unit: "円",
          }),
        },
      ],
    },
  ],
};
const ROOMS: Screen = {
  tables: { h: { find: { kind: "もの", in: "c2" }, take: { rent: "家賃", walk: "駅まで" } } },
  state: { near: { start: 0.7 } },
  groups: [
    {
      children: [
        text(
          "{find(h, best(x in h, $near * (1 - scale(y in h, y.walk, x.id)) + (1 - $near) * (1 - scale(y in h, y.rent, x.id)))).name}が合っていそう",
          { size: "title" },
        ),
      ],
    },
    {
      card: true,
      children: [
        equal({ t: "photo", of: "'c7'" }, { t: "photo", of: "'c8'" }),
        equal(text("{find(h, 'c7').name}"), text("{find(h, 'c8').name}")),
        equal(
          { t: "number", label: "家賃", value: "{find(h, 'c7').rent}", unit: "万円" },
          { t: "number", label: "家賃", value: "{find(h, 'c8').rent}", unit: "万円" },
        ),
        { t: "map", of: "h", as: "x" },
      ],
    },
    {
      title: "何を重く見るか",
      card: true,
      children: [
        { t: "slider", bind: "near", min: 0, max: 1, step: 0.1, left: "安さ", right: "近さ" },
        button("見に行く", { look: "main" }),
      ],
    },
  ],
};
const TASKS: Screen = {
  tables: { d: { find: { kind: "やること" } } },
  state: { ok: { per: "d", start: false } },
  groups: [
    {
      children: [
        {
          t: "list",
          of: "d",
          as: "x",
          child: row({ t: "check", bind: "ok[x.id]" }, text("{x.name}", { fill: true })),
        },
      ],
    },
  ],
};

const desk = (given = GIVEN) => open(given, () => undefined, screensWith(engine));
const show = (screen: unknown, given?: Given) =>
  desk(given).show({ blocks: [{ type: "screen", ...(screen as object) }] });
function kept(screen: Screen): string {
  const shown = show(screen);
  if ("failed" in shown) throw new Error(shown.failed);
  return shown.blocks[0]?.design as string;
}
function drawn(design: string, given = GIVEN, ...pressed: [never?, never?]): Drawn[] {
  const now = desk(given).draw(design, ...pressed);
  if ("failed" in now) throw new Error(now.failed);
  return parts(now.view);
}
const only = (all: Drawn[], t: string) => all.filter((one) => one.t === t);
const alone = (...children: Node[]): Screen => ({ groups: [{ children }] });

describe("a screen Claude wrote", () => {
  it("adds up the cards", () => {
    const all = drawn(kept(MONEY));
    expect(only(all, "number")[0]).toMatchObject({ text: "12,450", unit: "円", huge: true });
    expect(only(all, "ratio")[0]).toMatchObject({
      items: [
        { label: "光熱費", value: 6420 },
        { label: "食費", value: 4430 },
        { label: "日用品", value: 1600 },
      ],
    });
    expect(only(all, "bars")[0]).toMatchObject({
      items: [
        { label: "12/7", value: 1600 },
        { label: "12/21", value: 9570 },
        { label: "12/28", value: 1280 },
      ],
    });
    expect(only(all, "list")[0]?.children?.map(({ children }) => children?.[1]?.text)).toEqual([
      "あおば食堂",
      "電気代",
      "まるや商店",
      "ひので薬局",
    ]);
  });

  it("is drawn anew over what was added since, wherever that stands among the cards", () => {
    const more = { ...GIVEN, cards: [receipt("R5", "本屋", 550, "29", "本"), ...GIVEN.cards] };
    expect(only(drawn(kept(MONEY), more), "number")[0]).toMatchObject({ text: "13,000" });
    expect(only(drawn(kept(ROOMS), more), "photo").map((one) => one.id)).toEqual([
      "GREEN",
      "RIVER",
    ]);
  });

  it("follows what the person presses, and keeps it", () => {
    const design = kept(ROOMS);
    const titleAfter = (now: number) => {
      const pressed = desk().draw(design, null, { bind: { name: "near", key: "" }, now });
      if ("failed" in pressed) throw new Error(pressed.failed);
      const again = desk().draw(design, pressed.state);
      return "view" in again && parts(again.view).find((one) => one.t === "text")?.text;
    };
    expect(titleAfter(0.9)).toBe("みどり台が合っていそう");
    expect(titleAfter(0.1)).toBe("川ぞいが合っていそう");
  });

  it("keeps what was ticked when something is added", () => {
    const ticked = desk().draw(kept(TASKS), null, { bind: { name: "ok", key: "TASK" }, now: true });
    if ("failed" in ticked) throw new Error(ticked.failed);
    const more: Given = {
      ...GIVEN,
      cards: [...GIVEN.cards, { id: "NEW", kind: "やること", name: "宿", fields: {} }],
    };
    const after = desk(more).draw(kept(TASKS), ticked.state);
    expect("view" in after && only(parts(after.view), "check").map(({ now }) => now)).toEqual([
      true,
      false,
    ]);
  });

  it("says so when what it was made for is gone", () => {
    const less = { ...GIVEN, cards: GIVEN.cards.filter(({ id }) => id !== "RIVER") };
    expect(desk(less).draw(kept(ROOMS))).toHaveProperty("failed");
  });

  it.each<[string, unknown, string]>([
    [
      "two main buttons",
      alone(button("行く", { look: "main" }), button("買う", { look: "main" })),
      "main",
    ],
    [
      "two huge numbers",
      alone({ t: "number", value: "1", huge: true }, { t: "number", value: "2", huge: true }),
      "huge",
    ],
    ["a group in a group", alone({ t: "group", children: [text("宿")] }), "まとまりの中"],
    [
      "five in a row",
      alone(row(text("a", { fill: true }), ...["b", "c", "d", "e"].map((one) => text(one)))),
      "4 つまで",
    ],
    ["a row where nothing takes the rest", alone(row(text("a"), text("b"))), "fill: true"],
    [
      "a row where two take the rest",
      alone(row(text("a", { fill: true }), text("b", { fill: true }))),
      "fill: true",
    ],
    ["one alone in equal parts", alone(equal(text("a"))), "2 つか 3 つ"],
    [
      "a long button in half",
      alone(equal(button("ゆきさんにも見せる"), button("やめる"))),
      "8 文字",
    ],
    [
      "a long button in a third",
      alone(equal(button("道順を見る"), button("予定に入れる"), button("やめる"))),
      "5 文字",
    ],
    ["an icon by itself", alone({ t: "icon", name: "star" }), "row の中"],
    ["a row in a row", alone(row(row(text("a", { fill: true })))), "fill: true"],
    ["a part that isn't there", alone({ t: "video" }), "video"],
    [
      "an icon that isn't there",
      alone(row({ t: "icon", name: "rocket" }, text("a", { fill: true }))),
      "rocket",
    ],
    ["a button that does something else", alone(button("消す", { do: { remove: "c3" } })), "say"],
    ["a button that never tells why", alone(button("行く", { when: "false" })), "why"],
    [
      "a number too wide for its place",
      alone(equal({ t: "number", value: "1,234,567,890,123" }, { t: "number", value: "1" })),
      "equal の幅",
    ],
    [
      "words that push the rest out",
      alone(
        row(text("a", { fill: true }), {
          t: "badge",
          text: "とても長くて入りきらない印の言葉ですよ、本当に",
        }),
      ),
      "入りきりません",
    ],
    ["no groups", { groups: [] }, "1 つ以上"],
    ["something else beside the groups", { ...alone(text("a")), color: "red" }, "color"],
    ["a field no card has", { ...MONEY, tables: { r: { take: { x: "色" } } } }, "色"],
    [
      "a table that isn't there",
      alone({ t: "list", of: "z", as: "i", child: text("a") }),
      "no table called z",
    ],
    ["a state nothing changes", { ...alone(text("a")), state: { idle: { start: 1 } } }, "idle"],
    [
      "a slider that starts outside",
      {
        state: { a: { start: 5 } },
        groups: [{ children: [{ t: "slider", bind: "a", min: 0, max: 1 }] }],
      },
      "外にあります",
    ],
    [
      "nothing to see",
      {
        tables: { r: { find: { 費目: "旅費" } } },
        groups: [{ children: [{ t: "list", of: "r", as: "i", child: text("{i.name}") }] }],
      },
      "1 つも",
    ],
    [
      "what only breaks once there are many",
      {
        tables: { r: { find: { kind: "記録" }, take: { yen: "金額" } } },
        groups: [{ children: [{ t: "bars", of: "r", as: "i", name: "i.id", value: "i.yen" }] }],
      },
      "50 件の時",
    ],
  ])("isn't shown with %s", (_, screen, why) => {
    const shown = show(screen);
    expect(shown).toHaveProperty("failed", expect.stringContaining(why));
  });

  it("names cards by the ids Claude knows when it tells what is wrong", () => {
    const shown = show({
      ...ROOMS,
      state: {},
      groups: [{ children: [text("{find(h, 'c3').name}")] }],
    });
    expect(shown).toHaveProperty("failed", expect.stringContaining("no c3 in h"));
  });

  it("takes the one shown to Claude as it stands", () => {
    const told = toolsFor().find(({ name }) => name === "show")?.description ?? "";
    const example = told.split("\n").find((line) => line.startsWith('{"type":"screen"'));
    expect(desk().show({ blocks: [JSON.parse(example ?? "")] })).toHaveProperty("blocks");
  });

  it("adds up no yen with euros", () => {
    const euro = { ...receipt("R9", "カフェ", 8, "20", "食費") };
    euro.fields.金額 = { 額: 8, 通貨: "EUR" };
    expect(show(MONEY, { ...GIVEN, cards: [...GIVEN.cards, euro] })).toHaveProperty(
      "failed",
      expect.stringContaining("混ざっています"),
    );
  });

  it("puts whatever is wrong in words, and never breaks on it", () => {
    const junk: unknown[] = [null, 3, "x", [], {}, { t: 5 }, [null], { children: 3 }];
    const spoil = (it: unknown, bad: unknown): unknown[] =>
      typeof it !== "object" || it === null
        ? [bad]
        : Object.keys(it).flatMap((key) => {
            const held = (it as Node)[key];
            const put = (value: unknown) =>
              Array.isArray(it)
                ? it.map((one: unknown, at) => (String(at) === key ? value : one))
                : { ...it, [key]: value };
            return [put(bad), ...spoil(held, bad).map(put)];
          });
    for (const bad of junk)
      for (const screen of [ROOMS, TASKS].flatMap((one) => spoil(one, bad)))
        expect(() => show(screen)).not.toThrow();
  });
});
