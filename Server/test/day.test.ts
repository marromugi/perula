import { afterEach, describe, expect, it, vi } from "vitest";
import { DayArticle, type Happening } from "../src/contract";
import { claudeSaw, Phone } from "./phone";

const RECEIPT: Happening = {
  id: "1",
  at: "13:10",
  who: "person",
  did: "recorded",
  name: "みなと食堂",
  place: "家計ノート",
  facts: [{ name: "金額", text: "1,280円" }],
};
const CAFE: Happening = {
  id: "2",
  at: "18:05",
  who: "perula",
  did: "kept",
  name: "こもれび喫茶",
  facts: [],
};
const LUNCH = {
  heading: "お昼は1,280円でした",
  words: "昼過ぎに渡されたレシートです。家計ノートに入れました。",
  strong: "家計ノート",
  of: ["1"],
};
const SHOP = {
  heading: "こもれび喫茶を入れました",
  words: "夕方に渡されたお店です。",
  strong: null,
  of: ["2"],
};
const WHOLE = { title: "お昼は1,280円でした", lead: "お店も1つ入れました。", parts: [LUNCH, SHOP] };
const { strong: _, ...PLAIN_SHOP } = SHOP;
const ARTICLE = { ...WHOLE, parts: [LUNCH, PLAIN_SHOP], rest: [] };

/** Without digits, which would count as numbers Claude was given. */
const newMark = () =>
  crypto.randomUUID().replace(/\d/g, (digit) => "ghijklmnop".charAt(Number(digit)));

async function write(answers: unknown[], given: Record<string, unknown> = {}, phone = new Phone()) {
  const mark = newMark();
  await fetch("https://test.invalid/articles", {
    method: "POST",
    body: JSON.stringify({ mark, answers }),
  });
  const response = await phone.call("POST", "/v1/days", {
    timeZone: "Asia/Tokyo",
    language: "ja",
    date: "2026-12-28",
    happened: [RECEIPT, { ...CAFE, words: mark }],
    ...given,
  });
  const article =
    response.status === 200 ? DayArticle.parse(await response.json()) : response.status;
  return { article, asked: await claudeSaw(mark) };
}

afterEach(() => vi.restoreAllMocks());

describe("writing a day", () => {
  it("gives back the article, and tells Claude which day it was", async () => {
    const { article, asked } = await write([WHOLE]);
    expect(article).toEqual(ARTICLE);
    expect(asked).toHaveLength(1);
    expect(asked[0]?.body).toContain("The day: 2026-12-28, Monday");
  });

  it.each<[string, unknown]>([
    ["something is left out", { ...WHOLE, parts: [LUNCH] }],
    ["something isn't there", { ...WHOLE, parts: [LUNCH, { ...SHOP, of: ["2", "9"] }] }],
    ["something is told twice", { ...WHOLE, parts: [LUNCH, { ...SHOP, of: ["2", "1"] }] }],
    ["a title is empty", { ...WHOLE, title: " " }],
    ["a heading is empty", { ...WHOLE, parts: [LUNCH, { ...SHOP, heading: "" }] }],
    ["a part has no words", { ...WHOLE, parts: [LUNCH, { ...SHOP, words: " " }] }],
    ["the title has a number of its own", { ...WHOLE, title: "食費は18,400円です" }],
    ["the lead has a number of its own", { ...WHOLE, lead: "歩いて45分です。" }],
    [
      "a part has a number of its own",
      { ...WHOLE, parts: [LUNCH, { ...SHOP, words: "歩いて45分です。" }] },
    ],
  ])("has Claude mend it when %s", async (_, broken) => {
    const { article, asked } = await write([broken, WHOLE]);
    expect(article).toEqual(ARTICLE);
    expect(asked).toHaveLength(2);
  });

  it("names what stays untold, and leaves out what stays wrong", async () => {
    const stays = async (draft: unknown) => (await write([draft])).article;
    expect(await stays({ ...WHOLE, parts: [LUNCH] })).toEqual({
      ...ARTICLE,
      parts: [LUNCH],
      rest: ["2"],
    });
    expect(await stays({ ...WHOLE, parts: [LUNCH, { ...SHOP, words: "45分です。" }] })).toEqual({
      ...ARTICLE,
      parts: [LUNCH],
      rest: ["2"],
    });
    expect(await stays({ ...WHOLE, parts: [LUNCH, { ...SHOP, of: ["1", "9", "2"] }] })).toEqual(
      ARTICLE,
    );
    expect(await stays({ ...WHOLE, parts: [LUNCH, SHOP, { ...SHOP, of: ["9"] }] })).toEqual(
      ARTICLE,
    );
    expect(await stays({ ...WHOLE, title: "45分", lead: "45分" })).toEqual({
      title: LUNCH.heading,
      parts: ARTICLE.parts,
      rest: [],
    });
  });

  it("marks only words that stand there", async () => {
    const parts = [{ ...LUNCH, strong: "どこにもない" }, SHOP];
    const { article, asked } = await write([{ ...WHOLE, lead: null, parts }]);
    const { strong: _gone, ...plain } = LUNCH;
    expect(article).toEqual({ title: WHOLE.title, parts: [plain, PLAIN_SHOP], rest: [] });
    expect(asked).toHaveLength(1);
  });

  it("keeps the first article when Claude fails to mend it, and logs only why", async () => {
    const errors = vi.spyOn(console, "error").mockImplementation(() => {});
    const half = { ...WHOLE, parts: [LUNCH] };
    for (const [answer, error] of [
      ["refused", "BadRequestError"],
      ["cut", "Unfinished"],
      [{ ...WHOLE, parts: [] }, "NotWritten"],
    ]) {
      const { article } = await write([half, answer]);
      expect(article).toMatchObject({ parts: [LUNCH], rest: ["2"] });
      expect(errors).toHaveBeenLastCalledWith(JSON.stringify({ event: "day_not_mended", error }));
    }
  });

  it("fails when nothing tells of the day", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    expect((await write([{ ...WHOLE, parts: [] }])).article).toBe(500);
  });

  it("does not take a failure of its own for one of Claude's", async () => {
    let times = 0;
    vi.spyOn(console, "error").mockImplementation(() => {});
    vi.spyOn(console, "log").mockImplementation(() => {
      if (++times === 2) throw new TypeError("a bug");
    });
    expect((await write([{ ...WHOLE, parts: [LUNCH] }, WHOLE])).article).toBe(500);
  });

  it("logs how much it took, and nothing of the day", async () => {
    const lines = vi.spyOn(console, "log").mockImplementation(() => {});
    await write([WHOLE]);
    const written = lines.mock.calls
      .map(([line]) => String(line))
      .filter((l) => l.includes("day_"));
    expect(written).toHaveLength(1);
    expect(Object.keys(JSON.parse(written[0] ?? "{}") as object).sort()).toEqual([
      "event",
      "input",
      "model",
      "ms",
      "output",
      "stopped",
    ]);
  });

  it.each<[string, Record<string, unknown>]>([
    ["nothing happened", { happened: [] }],
    ["two have one id", { happened: [RECEIPT, { ...CAFE, id: "1" }] }],
    ["there is no such day", { date: "2026-02-30" }],
    ["there is no such time", { happened: [{ ...RECEIPT, at: "25:00" }] }],
  ])("refuses it when %s", async (_, given) => {
    expect((await write([WHOLE], given)).article).toBe(400);
  });

  it("counts as one of the day's messages, also when it was mended", async () => {
    const phone = new Phone();
    const left = Number((await import("cloudflare:workers")).env.DAILY_LIMIT);
    await write([{ ...WHOLE, parts: [LUNCH] }, WHOLE], {}, phone);
    for (let sent = 1; sent < left; sent++) await write([WHOLE], {}, phone);
    expect((await write([WHOLE], {}, phone)).article).toBe(429);
  });
});
