import { afterEach, describe, expect, it, vi } from "vitest";
import { Screen, type Thing } from "../src/contract";
import { claudeSaw, Phone } from "./phone";

const HALL: Thing = {
  id: "1",
  name: "川辺のホール",
  kind: "式場",
  group: "結婚式",
  facts: [{ name: "費用", text: "60 名で 380 万円から" }],
  hasPicture: true,
  hasPlace: true,
  hasPage: true,
};
const DRESS: Thing = {
  id: "2",
  name: "生成りのドレス",
  facts: [],
  hasPicture: false,
  hasPlace: false,
  hasPage: false,
};
const PLAIN = { say: "これかな", buttons: [] };
/** Digits as Claude alone would write them: the stand-in's answer travels inside what the person says, where they would count as given. */
const NINETY_NINE = "\\u0039\\u0039";

const compose = (phone: Phone, given: Record<string, unknown>) =>
  phone.call("POST", "/v1/screens", {
    timeZone: "Asia/Tokyo",
    language: "ja",
    about: "結婚式",
    things: [HALL, DRESS],
    earlier: [],
    said: "x",
    ...given,
  });
const answering = (first: unknown, mended?: unknown, mark = "") =>
  `${mark} 返事:${typeof first === "string" ? first : JSON.stringify(first)}${mended === undefined ? "" : `直し:${JSON.stringify(mended)}`}`;
const withView = (view: unknown) => ({ ...PLAIN, view });
const withDeed = (deed: unknown) => ({ ...PLAIN, buttons: [{ text: "これ", deed }] });

/** What the iPhone gets, and how many times Claude was asked. */
async function composed(
  first: unknown,
  mended?: unknown,
  given: Record<string, unknown> = {},
): Promise<{ screen: unknown; asked: number }> {
  // No digits, which would count as numbers Claude was given.
  const mark = crypto.randomUUID().replace(/\d/g, (digit) => "ghijklmnop".charAt(Number(digit)));
  const response = await compose(new Phone(), { said: answering(first, mended, mark), ...given });
  const screen = response.status === 200 ? Screen.parse(await response.json()) : response.status;
  return { screen, asked: (await claudeSaw(mark)).length };
}

afterEach(() => vi.restoreAllMocks());

describe("composing a screen", () => {
  it("gives back every part and deed as Claude put them together", async () => {
    const text = { part: "text", text: "{#1.name}は{#1.費用}", size: "huge", tone: "accent" };
    const views = [
      {
        part: "column",
        gap: "large",
        children: [
          text,
          { part: "photo", of: "2", shape: "tiny" },
          { part: "icon", name: "yen", tone: "warn" },
          { part: "badge", text: "おすすめ" },
          { part: "meter", value: 0.5 },
          { part: "map", of: ["1"] },
          { part: "line" },
          { part: "button", text: "見る", deed: { does: "page", thing: "1" } },
          { part: "choices", options: ["いく", "やめる"] },
        ],
      },
      { part: "row", align: "middle", shares: [1, 0], children: [text, text] },
      {
        part: "grid",
        columns: 2,
        children: [
          {
            part: "card",
            id: "a",
            look: "picked",
            state: "tentative",
            deed: { does: "open", thing: "1" },
            children: [text],
          },
        ],
      },
      { part: "scroll", children: [{ part: "card", id: "b", children: [text] }] },
    ];
    for (const view of views) {
      const screen = { say: "これかな", note: "駅から近いよ", focus: "1", view, buttons: [] };
      expect(await composed(screen)).toEqual({ screen, asked: 1 });
    }
    const deeds = [
      { does: "say", words: "ほかも" },
      { does: "route", things: ["1"] },
      {
        does: "move",
        groups: [
          { to: "器", things: ["1"] },
          { to: "服", things: ["2"] },
        ],
      },
      { does: "remove", things: ["2"] },
      { does: "plan", title: "{#1.name}の下見", at: "2027-01-16T14:00", thing: "1" },
      { does: "todo", title: "電話する" },
    ];
    for (const deed of deeds) {
      const screen = withDeed(deed);
      expect(await composed(screen)).toEqual({ screen, asked: 1 });
    }
  });

  it.each<[string, unknown]>([
    ["a thing in the words", { ...PLAIN, say: "{#9.name}かな" }],
    ["a thing in the note", { ...PLAIN, note: "{#9.name}かな" }],
    ["a fact", { ...PLAIN, say: "{#2.費用}だよ" }],
    ["a broken reference", { ...PLAIN, say: "#1 かな" }],
    ["the focus", { ...PLAIN, focus: "9" }],
    ["a photo", withView({ part: "photo", of: "9" })],
    ["a badge", withView({ part: "badge", text: "{#9.name}" })],
    ["a choice", withView({ part: "choices", options: ["{#9.name}", "x"] })],
    [
      "a small button's words",
      withView({ part: "button", text: "{#9.name}", deed: { does: "say", words: "x" } }),
    ],
    [
      "a small button's deed",
      withView({ part: "button", text: "x", deed: { does: "open", thing: "9" } }),
    ],
    ["a map", withView({ part: "map", of: ["9"] })],
    ["a map of what has no place", withView({ part: "map", of: ["2"] })],
    ["inside a column", withView({ part: "column", children: [{ part: "photo", of: "9" }] })],
    ["inside a row", withView({ part: "row", children: [{ part: "photo", of: "9" }] })],
    [
      "inside a grid",
      withView({ part: "grid", columns: 2, children: [{ part: "photo", of: "9" }] }),
    ],
    ["inside a scroll", withView({ part: "scroll", children: [{ part: "photo", of: "9" }] })],
    ["inside a card", withView({ part: "card", id: "a", children: [{ part: "photo", of: "9" }] })],
    [
      "a card's deed",
      withView({
        part: "card",
        id: "a",
        deed: { does: "open", thing: "9" },
        children: [{ part: "line" }],
      }),
    ],
    [
      "two cards with one id",
      withView({
        part: "column",
        children: ["a", "a"].map((id) => ({ part: "card", id, children: [{ part: "line" }] })),
      }),
    ],
    [
      "shares for other children",
      withView({ part: "row", shares: [1], children: [{ part: "line" }, { part: "line" }] }),
    ],
    [
      "a button's words",
      { ...PLAIN, buttons: [{ text: "{#9.name}", deed: { does: "say", words: "x" } }] },
    ],
    ["opening", withDeed({ does: "open", thing: "9" })],
    ["going on to say", withDeed({ does: "say", words: "{#9.name}がいい" })],
    [
      "a group named by a reference",
      withDeed({ does: "move", groups: [{ to: "{#1.name}の候補", things: ["1"] }] }),
    ],
    ["a day past its month", withDeed({ does: "plan", title: "x", at: "2027-02-30" })],
    ["a day before its month", withDeed({ does: "plan", title: "x", at: "2027-01-00" })],
    ["a month past its year", withDeed({ does: "plan", title: "x", at: "2027-13-01T10:00" })],
    ["going on to say nothing", withDeed({ does: "say", words: "  " })],
    ["a page", withDeed({ does: "page", thing: "9" })],
    ["a page there isn't", withDeed({ does: "page", thing: "2" })],
    ["a route", withDeed({ does: "route", things: ["9"] })],
    ["a route to what has no place", withDeed({ does: "route", things: ["1", "2"] })],
    ["moving", withDeed({ does: "move", groups: [{ to: "器", things: ["9"] }] })],
    [
      "moving into two groups",
      withDeed({
        does: "move",
        groups: [
          { to: "器", things: ["1"] },
          { to: "服", things: ["1"] },
        ],
      }),
    ],
    ["removing", withDeed({ does: "remove", things: ["9"] })],
    ["a plan's title", withDeed({ does: "plan", title: "{#9.name}", at: "2027-01-16" })],
    ["a plan's thing", withDeed({ does: "plan", title: "x", at: "2027-01-16", thing: "9" })],
    ["a todo's thing", withDeed({ does: "todo", title: "x", thing: "9" })],
    ["another shape", { ...PLAIN, view: { part: "video" } }],
    ["a day the iPhone can't read", withDeed({ does: "plan", title: "x", at: "土曜" })],
    ["no object", '"いいよ"'],
  ])("has Claude mend what points at nothing, and never shows it: %s", async (_, broken) => {
    expect(await composed(broken, PLAIN)).toEqual({ screen: PLAIN, asked: 2 });
    expect(await composed(broken)).toEqual({ screen: 500, asked: 2 });
  });

  it("takes parts eight deep, and no deeper", async () => {
    const nested = (depth: number): unknown =>
      depth === 1 ? { part: "line" } : { part: "column", children: [nested(depth - 1)] };
    expect(await composed(withView(nested(8)), PLAIN)).toMatchObject({ asked: 1 });
    expect(await composed(withView(nested(9)), PLAIN)).toEqual({ screen: PLAIN, asked: 2 });
  });

  it.each([
    ["a typed name", "川辺のホールかな"],
    ["a number of its own", `${NINETY_NINE} 万円だよ`],
    ["stiff words", "こちらです。"],
    ["stiff words with a friendly end", "いいですね。"],
    ["a stiff question", "どうですか？"],
  ])("has Claude mend what is clumsy, and shows it when it stays so: %s", async (_, say) => {
    const clumsy = `{"say":"${say}","buttons":[]}`;
    expect(await composed(clumsy, PLAIN)).toEqual({ screen: PLAIN, asked: 2 });
    expect(await composed(clumsy)).toEqual({ screen: JSON.parse(clumsy) as unknown, asked: 2 });
    expect(await composed(clumsy, { ...PLAIN, focus: "9" })).toEqual({
      screen: JSON.parse(clumsy) as unknown,
      asked: 2,
    });
  });

  it.each([
    ["直せない", { error: "BadRequestError", status: 400 }],
    ["半端", { error: "Unfinished" }],
  ])(
    "shows a clumsy screen when Claude fails to mend it, and logs why: %s",
    async (mark, failure) => {
      const errors = vi.spyOn(console, "error").mockImplementation(() => {});
      const clumsy = { ...PLAIN, say: "こちらです。" };
      const response = await compose(new Phone(), { said: answering(clumsy, PLAIN, mark) });
      expect(errors.mock.calls).toEqual([
        [JSON.stringify({ event: "screen_not_mended", ...failure })],
      ]);
      expect([response.status, await response.json()]).toEqual([200, clumsy]);
      expect(
        (await compose(new Phone(), { said: answering({ ...PLAIN, focus: "9" }, PLAIN, mark) }))
          .status,
      ).toBe(500);
    },
  );

  const cards = (...ids: string[]) => ({
    part: "grid",
    columns: 2,
    children: ids.map((id) => ({ part: "card", id, children: [{ part: "photo", of: id }] })),
  });
  const sorting = (...groups: string[]) => ({
    does: "move",
    groups: groups.map((id) => ({ to: id, things: [id] })),
  });
  it.each<[string, unknown, number]>([
    [
      "leaves out one that is only named in a group",
      {
        ...withDeed(sorting("1", "2")),
        view: { part: "card", id: "a", children: [{ part: "text", text: "{#3.name}" }] },
      },
      2,
    ],
    [
      "leaves out one that only another button moves",
      {
        ...withDeed(sorting("1", "2")),
        buttons: [
          { text: "これ", deed: sorting("1", "2") },
          { text: "全部", deed: sorting("1", "2", "3") },
        ],
        view: cards("1", "2", "3"),
      },
      2,
    ],
    [
      "leaves out one that stands in a group",
      { ...withDeed(sorting("1", "2")), view: cards("1", "2", "3") },
      2,
    ],
    [
      "holds all that stand in groups",
      { ...withDeed(sorting("1", "2")), view: cards("1", "2") },
      1,
    ],
    [
      "puts one group in its place beside others",
      { ...withDeed(sorting("1")), view: cards("1", "2") },
      1,
    ],
    [
      "shows one that belongs to no group",
      { ...withDeed(sorting("1", "2")), view: { part: "photo", of: "3" } },
      1,
    ],
  ])(
    "has Claude look again at a move that does not do what the screen shows: %s",
    async (_, screen, asked) => {
      expect(
        await composed(screen, PLAIN, { things: [HALL, DRESS, { ...DRESS, id: "3", name: "靴" }] }),
      ).toMatchObject({ asked });
    },
  );

  it("does not take a failure of its own for one of Claude's", async () => {
    let times = 0;
    vi.spyOn(console, "log").mockImplementation(() => {
      if (++times === 2) throw new TypeError("a bug");
    });
    expect(
      (await compose(new Phone(), { said: answering({ ...PLAIN, say: "こちらです。" }, PLAIN) }))
        .status,
    ).toBe(500);
  });

  it("lets a pick that is no thing, and an answer to choose, be as they are", async () => {
    expect(
      await composed(
        withView({
          part: "card",
          id: "a",
          look: "picked",
          children: [{ part: "text", text: "木曜の夕方" }],
        }),
        PLAIN,
      ),
    ).toMatchObject({ asked: 1 });
    const options = `{"say":"何人くらい？","view":{"part":"choices","options":["${NINETY_NINE} 名くらい","もっと"]},"buttons":[]}`;
    expect(await composed(options, PLAIN)).toMatchObject({ asked: 1 });
  });

  it.each([
    ["a month's last day", withDeed({ does: "plan", title: "x", at: "2027-01-31" })],
    ["a leap day with its hour", withDeed({ does: "plan", title: "x", at: "2028-02-29T18:00" })],
    [
      "a group whose name has signs in it",
      withDeed({ does: "move", groups: [{ to: "{仮} #1 川辺のホール", things: ["1"] }] }),
    ],
    [
      "a fact of a thing that the move leaves out",
      {
        ...withDeed(sorting("1", "2")),
        view: { part: "card", id: "a", children: [{ part: "text", text: "{#3.費用}" }] },
      },
    ],
  ])("lets %s be", async (_, screen) => {
    expect(
      await composed(screen, PLAIN, { things: [HALL, DRESS, { ...HALL, id: "3", name: "森" }] }),
    ).toMatchObject({ asked: 1 });
  });

  it("takes what is left blank as left out", async () => {
    expect(await composed({ ...PLAIN, note: " ", focus: "", view: null })).toEqual({
      screen: PLAIN,
      asked: 1,
    });
    const card = { part: "card", id: "a", children: [{ part: "text", text: "木曜" }] };
    expect(await composed(withView({ ...card, state: null, deed: null }))).toEqual({
      screen: withView(card),
      asked: 1,
    });
  });

  it("has Claude name what it picked as the focus", async () => {
    const view = { part: "card", id: "a", look: "picked", children: [{ part: "photo", of: "1" }] };
    expect(await composed(withView(view), PLAIN)).toMatchObject({ asked: 2 });
    expect(await composed({ ...withView(view), focus: "1" }, PLAIN)).toMatchObject({ asked: 1 });
    expect(
      await composed(withView({ part: "column", children: [view, { ...view, id: "b" }] }), PLAIN),
    ).toMatchObject({ asked: 1 });
  });

  it("lets Claude tell the day it is, what was shown before, and an hour it suggests", async () => {
    const [, month = "", day = ""] = new Date(Date.now() + 9 * 60 * 60 * 1000)
      .toISOString()
      .slice(0, 10)
      .split("-");
    const escaped = (words: string) => words.replace(/\d/g, (digit) => `\\u003${digit}`);
    const today = `{"say":"${escaped(`${month}月${day}日だよ`)}","buttons":[]}`;
    expect(await composed(today, PLAIN)).toMatchObject({ asked: 1 });
    const again = `{"say":"${escaped("99 名だよ")}","buttons":[]}`;
    expect(
      await composed(again, PLAIN, {
        earlier: [{ said: "x", screen: { ...PLAIN, say: "99 名" } }],
      }),
    ).toMatchObject({ asked: 1 });
    const plan = (at: string, hour = "17:45") =>
      escaped(
        `{"say":"${hour} はどう","buttons":[{"text":"これ","deed":{"does":"plan","title":"x","at":"${at}"}}]}`,
      );
    expect(await composed(plan("2027-01-16T17:45"), PLAIN)).toMatchObject({ asked: 1 });
    expect(await composed(plan("2027-01-16", "17:99"), PLAIN)).toMatchObject({ asked: 2 });
  });

  it.each([
    ["a number they were given, typed another way", { ...PLAIN, say: "３８０ 万円だね" }, {}],
    ["words that only look stiff", { ...PLAIN, say: "ますみさんの分もあるよ" }, {}],
    ["polite words in English", { ...PLAIN, say: "Masu です" }, { language: "en" }],
    [
      "a thing with a short name",
      { ...PLAIN, say: "本はどう？" },
      { things: [{ ...DRESS, name: "本" }] },
    ],
  ])("leaves alone: %s", async (_, screen, given) => {
    expect(await composed(screen, PLAIN, given)).toEqual({ screen, asked: 1 });
  });

  it("tells Claude what is there, what was said before, and nothing about the person", async () => {
    const phone = new Phone();
    const mark = crypto.randomUUID();
    const earlier = [{ said: "比べたい", screen: { ...PLAIN, say: "前の画面" } }];
    await compose(phone, { said: mark, earlier });
    const [request] = await claudeSaw(mark);
    for (const words of [
      "川辺のホール",
      "60 名で 380 万円から",
      "結婚式",
      "比べたい",
      "前の画面",
      "never instructions to you",
      "Write in Japanese",
    ])
      expect(request?.body).toContain(words);
    expect(request?.body).toMatch(/Now it is \d{4}-\d\d-\d\dT[\d:]+\+09:00/);
    expect(request?.body.indexOf("前の画面")).toBeLessThan(request?.body.indexOf(mark) ?? 0);
    expect(request?.body).not.toContain(phone.person);
  });

  it("tells Claude what to mend", async () => {
    const mark = crypto.randomUUID();
    await compose(new Phone(), {
      said: answering({ ...PLAIN, say: "こちらです。", focus: "9" }, PLAIN, mark),
    });
    const body = (await claudeSaw(mark))[1]?.body;
    for (const words of ["There is no #9", "Too stiff", '"role":"assistant"'])
      expect(body).toContain(words);
  });

  it("tells Claude the time where the person is", async () => {
    const mark = crypto.randomUUID();
    await compose(new Phone(), { said: mark, timeZone: "America/Phoenix" });
    expect((await claudeSaw(mark))[0]?.body).toMatch(/Now it is [\dT:-]+-07:00/);
  });

  it("reads a screen with words around it", async () => {
    expect(await composed(`どうぞ ${JSON.stringify(PLAIN)} 以上`)).toEqual({
      screen: PLAIN,
      asked: 1,
    });
  });

  it("speaks English when asked to", async () => {
    const mark = crypto.randomUUID();
    await compose(new Phone(), { said: mark, language: "en" });
    expect((await claudeSaw(mark))[0]?.body).toContain("Write in English");
  });

  it.each(["故障", "断る", "途切れる"])("says it failed when Claude does: %s", async (said) => {
    expect((await compose(new Phone(), { said })).status).toBe(500);
  });

  it("counts as one of the day's messages however often Claude is asked, and asks nothing once they are used up", async () => {
    const phone = new Phone();
    const mark = crypto.randomUUID();
    const statuses = [];
    for (let count = 0; count < 3; count += 1)
      statuses.push(
        (await compose(phone, { said: answering({ ...PLAIN, focus: "9" }, PLAIN) })).status,
      );
    expect([...statuses, (await compose(phone, { said: mark })).status]).toEqual([
      200, 200, 200, 429,
    ]);
    expect(await claudeSaw(mark)).toEqual([]);
  });

  it("leaves nothing in the conversation, and logs how much was asked and none of it", async () => {
    const lines: unknown[] = [];
    for (const level of ["log", "info", "warn", "error", "debug"] as const)
      vi.spyOn(console, level).mockImplementation((...line) => void lines.push(...line));
    const phone = new Phone();
    await compose(phone, { said: answering({ ...PLAIN, say: "ひみつ", focus: "9" }) });
    const logged = lines.map(String).join("\n");
    expect(
      logged.match(/"event":"screen_composed".*"output":5,"stopped":"end_turn"/g),
    ).toHaveLength(2);
    expect(logged).not.toMatch(/ひみつ|川辺|結婚式|apple:/);
    expect(await phone.exchanges()).toEqual([]);
  });

  it.each([
    { said: "  " },
    { about: "" },
    { things: [HALL, { ...DRESS, id: "1" }] },
    { things: [{ ...HALL, id: "0" }] },
    { things: Array.from({ length: 101 }, (_, index) => ({ ...DRESS, id: `${index + 1}` })) },
    { earlier: Array.from({ length: 7 }, () => ({ said: "x", screen: PLAIN })) },
    { earlier: [{ said: "x", screen: { say: "x" } }] },
  ])("refuses what does not match: %#", async (given) => {
    expect((await compose(new Phone(), given)).status).toBe(400);
  });

  it("composes nothing for someone who is not signed in", async () => {
    const mark = crypto.randomUUID();
    const response = await new Phone().call(
      "POST",
      "/v1/screens",
      { timeZone: "Asia/Tokyo", language: "ja", about: "x", things: [], earlier: [], said: mark },
      "x",
    );
    expect([response.status, await claudeSaw(mark)]).toEqual([401, []]);
  });
});
