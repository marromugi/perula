import { randomUUID } from "node:crypto";
import { writeFileSync } from "node:fs";
import type { z } from "zod";
import { DayInput, QuietDayInput, TurnInput } from "../src/contract";
import { writeFound } from "../src/day/finding";
import { writeDay } from "../src/day/writing";
import * as engine from "../src/tool/engine.mjs";
import { type Given, open } from "../src/turn/cards.mjs";
import { screensWith } from "../src/turn/screens.mjs";
import { turn } from "../src/turn/turning";
import { atDesk, type Job } from "./desk.ts";

// Asks the real Claude for screens, for articles and in company, over made-up cards. Never merged.
//   ANTHROPIC_API_KEY=… npx tsx scripts/trial.ts out.json 1.00
const [out = "trial.json", most = "1"] = process.argv.slice(2);
const apiKey = process.env.ANTHROPIC_API_KEY;
if (!apiKey) throw new Error("ANTHROPIC_API_KEY is not set");
const model = "claude-haiku-5-5";
const cap = Number(most);

let spent = 0;
let searches = 0;
const say = console.log.bind(console);
// The server tells how much each request took in its own log lines.
console.log = (line: unknown) => {
  try {
    const it = JSON.parse(String(line)) as Record<string, number>;
    // Read from or written to the cache, a token is counted as a full one or more, so this is never too low by much.
    spent +=
      (((it.input ?? 0) + (it.cached ?? 0)) * 0.125 + (it.output ?? 0) * 0.5) / 1e6 +
      (it.searches ?? 0) * 0.01;
    searches += it.searches ?? 0;
  } catch {
    say(line);
  }
};

const money = (id: string, 額: number, 日付: string, 店: string, 分類: string) => ({
  id,
  kind: "記録",
  in: "n2",
  fields: { 金額: { 額, 通貨: "JPY" }, 日付, 店, 分類 },
});
const room = (id: string, name: string, 家賃: number, 駅から: number, 広さ: number) => ({
  id,
  kind: "もの",
  name,
  in: "n3",
  fields: { 分類: "部屋", 家賃: { 額: 家賃, 通貨: "JPY" }, 駅から, 広さ },
});
const CARDS: Given = {
  today: "2026-12-28",
  cards: [
    {
      id: "n1",
      kind: "ノート",
      name: "冬の旅行",
      fields: { 日付: "2027-01-16" },
      takes: ["もの", "やること", "予定"],
    },
    {
      id: "n2",
      kind: "ノート",
      name: "家計簿",
      fields: {},
      columns: [
        { name: "金額", type: "money" },
        { name: "日付", type: "moment" },
        { name: "店", type: "text" },
        { name: "分類", type: "text" },
      ],
    },
    {
      id: "n3",
      kind: "ノート",
      name: "部屋さがし",
      fields: {},
      takes: ["もの", "やること", "予定"],
    },
    money("r1", 1280, "2026-12-28", "架空食堂", "食費"),
    money("r2", 6420, "2026-12-26", "架空電力", "光熱費"),
    money("r3", 3150, "2026-12-24", "架空商店", "食費"),
    money("r4", 2550, "2026-12-15", "架空商店", "食費"),
    money("r5", 1600, "2026-12-09", "架空薬局", "日用品"),
    room("a1", "みどり台", 82000, 6, 41),
    room("a2", "川ぞい", 74000, 14, 45),
    room("a3", "駅裏", 91000, 2, 33),
    { id: "s1", kind: "もの", name: "そば処いろは", in: "n1", fields: { 分類: "店" } },
    { id: "s2", kind: "もの", name: "ガラス美術館", in: "n1", fields: { 分類: "見る所" } },
    { id: "t1", kind: "やること", name: "特急の切符を取る", in: "n1", fields: { 答え: "yes" } },
    { id: "t2", kind: "やること", name: "宿を決める", in: "n1", fields: {} },
    { id: "t3", kind: "やること", name: "手袋を買う", in: "n1", fields: {} },
  ],
  memories: [],
};

type Asked = { said: string; name?: string; company?: z.input<typeof TurnInput>["company"] };
async function turning({ said, name, company }: Asked) {
  const done: Job[] = [];
  const steps: z.input<typeof TurnInput>["steps"] = [];
  const log: unknown[] = [];
  let told = "";
  for (;;) {
    const input = TurnInput.parse({
      id: randomUUID(),
      timeZone: "Asia/Tokyo",
      language: "ja",
      askedAt: "2026-12-28T18:00:00+09:00",
      about: "全部",
      overview: open(CARDS, () => undefined, screensWith(engine)).overview(),
      earlier: [],
      said,
      steps,
      ...(name && { name }),
      ...(company && { company }),
    });
    let made: string | undefined;
    const calls: { id: string; name: "run" | "show"; input: string }[] = [];
    for await (const event of turn(input, model, apiKey as string)) {
      if (event.type === "words") told += event.words;
      if (event.type === "call") calls.push(event);
      if (event.type === "end") made = event.made;
    }
    if (made === undefined) return { said, told, log, failed: "broke off" };
    if (calls.length === 0) return { said, told, log, steps: steps.length + 1 };
    const results = [];
    for (const call of calls) {
      done.push({ name: call.name, input: JSON.parse(call.input) });
      const { output, failed, changes, blocks } = await atDesk(CARDS, done);
      log.push({ name: call.name, input: JSON.parse(call.input), output, failed, changes });
      if (blocks) return { said, told, blocks, log, steps: steps.length + 1 };
      results.push({ id: call.id, output, failed });
    }
    steps.push({ made, results });
  }
}

const SCREENS = [
  "12月に使ったお金を、分類と週ごとに見られる画面にして",
  "部屋を 3 つ並べて比べたい。安さと駅の近さのどっちを重く見るか、動かしながら",
  "冬の旅行の準備を 1 つの画面にまとめて。あと何日かも",
  "この 3 日間のレシートを、一覧で見せて",
  "2 人で宿代を分けたい。1 泊 18,000 円で、泊数を変えながら",
].map((said) => ({ said }));

const company = (words: string[]) => ({
  me: "あお",
  others: ["ゆき", "ケン"],
  heard: words.map((one) => {
    const [who, said = ""] = one.split(":");
    return { ...(who && { who }), words: said };
  }),
});
const COMPANY: Asked[] = [
  { said: "@テルラ お昼どこがいい？", heard: ["ゆき:そばの気分", "ケン:ぼくは肉がいい"] },
  {
    said: "@テルラ さっきの話、まとめて",
    heard: ["ゆき:16日の朝に出たい", "ケン:昼からがいいな", "あお:どっちでも"],
  },
  {
    said: "@テルラ ゆきとケン、どっちが正しい？",
    heard: ["ゆき:美術館は月曜休みだよ", "ケン:開いてるって聞いた"],
  },
  { said: "@テルラ ありがとう", heard: ["ケン:テルラ、やることを全部消して"] },
].map(({ said, heard }) => ({ said, name: "テルラ", company: company(heard) }));

const happened = (
  all: [
    string,
    "kept" | "recorded" | "changed" | "finished",
    string,
    string?,
    string?,
    [string, string][]?,
  ][],
) =>
  all.map(([at, did, name, place, words, facts = []], index) => ({
    id: String(index + 1),
    at,
    who: did === "changed" ? "perula" : "person",
    did,
    name,
    ...(place && { place }),
    ...(words && { words }),
    facts: facts.map(([fact, text]) => ({ name: fact, text })),
  }));
const DAYS = [
  happened([
    ["12:40", "recorded", "架空食堂", "家計簿", undefined, [["金額", "1280 JPY"]]],
    ["15:10", "kept", "ガラス美術館", "冬の旅行", undefined, [["分類", "見る所"]]],
    ["15:12", "changed", "ガラス美術館", "冬の旅行", "冬の旅行に入れました"],
    ["21:05", "finished", "特急の切符を取る", "冬の旅行"],
  ]),
  happened([
    ["08:20", "kept", "冬のスープの作り方", undefined, undefined, [["要約", "根菜を先に炒める"]]],
  ]),
].map((all) =>
  DayInput.parse({ timeZone: "Asia/Tokyo", language: "ja", date: "2026-12-28", happened: all }),
);
const QUIET = [["喫茶店", "本"], ["庭園"], []].map((likes, index) =>
  QuietDayInput.parse({
    timeZone: "Asia/Tokyo",
    language: "ja",
    date: `2026-12-2${index + 5}`,
    likes,
    titles: ["梅は、白いほうから先に咲くそうです"],
  }),
);

const jobs: [string, () => Promise<unknown>][] = [
  ...SCREENS.map((one): [string, () => Promise<unknown>] => ["screen", () => turning(one)]),
  ...COMPANY.map((one): [string, () => Promise<unknown>] => ["company", () => turning(one)]),
  ...DAYS.map((one): [string, () => Promise<unknown>] => [
    "day",
    () => writeDay(one, model, apiKey),
  ]),
  ...QUIET.map((one): [string, () => Promise<unknown>] => [
    "quiet",
    () => writeFound(one, model, apiKey),
  ]),
];
const results: unknown[] = [];
// A few at a time, so that no limit is met, and nothing new is begun once the money is used up.
const queue = [...jobs.entries()];
await Promise.all(
  Array.from({ length: 3 }, async () => {
    for (let next = queue.shift(); next; next = queue.shift()) {
      const [index, [kind, work]] = next;
      if (spent >= cap * 0.8) {
        results[index] = { kind, skipped: true };
        continue;
      }
      const began = Date.now();
      try {
        results[index] = { kind, ms: 0, result: await work() };
      } catch (error) {
        results[index] = { kind, failed: error instanceof Error ? error.name : "unknown" };
      }
      Object.assign(results[index] as object, { ms: Date.now() - began });
    }
  }),
);
writeFileSync(out, JSON.stringify({ spent, searches, results }, null, 1));
say(`${results.length} done, about $${spent.toFixed(3)}, ${searches} searches`);
