import { randomBytes, randomUUID } from "node:crypto";
import { parseArgs } from "node:util";
import { z } from "zod";
import {
  Answer,
  type CalendarEvent,
  type MessageInput,
  type PhoneReply,
  type TalkInput,
  Told,
  Tool,
  ToolInput,
  Turned,
  TurnInput,
} from "../src/contract";
import type { InviteInput } from "../src/link/contract";
import { begin, parts, work } from "../src/tool/engine.mjs";
import { Composed, faultsIn, joined } from "../src/tool/faults";
import { CHECKER, sessionFor } from "../src/signin";
import * as engine from "../src/tool/engine.mjs";
import { type Given, open } from "../src/turn/cards.mjs";
import { screensWith } from "../src/turn/screens.mjs";
import { atDesk, type Job } from "./desk.ts";

// To a Worker that was just deployed: one real question, which it answers with a made-up event it asks the phone for, and
// one invitation, made and ended, a made-up receipt split between two, four made-up talks, five
// made-up questions that Claude looks into cards for, the way in for outside agents, asked for, and a
// picture, which nobody is shown and which is deleted after a day.

const { positionals } = parseArgs({ allowPositionals: true });
const [server] = positionals;
const secret = process.env.CHECK_SECRET;
if (!server || !secret) throw new Error("Usage: CHECK_SECRET=… pnpm check:deploy https://…");
const token = await sessionFor(CHECKER, secret);

async function call(
  method: string,
  path: string,
  body?:
    | MessageInput
    | PhoneReply
    | TalkInput
    | z.input<typeof TurnInput>
    | z.input<typeof ToolInput>
    | z.infer<typeof InviteInput>,
): Promise<Response> {
  const response = await fetch(new URL(path, server), {
    method,
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    ...(body && { body: JSON.stringify(body) }),
    signal: AbortSignal.timeout(60_000),
  });
  if (!response.ok)
    throw new Error(`${method} ${path}: HTTP ${response.status} ${await response.text()}`);
  return response;
}

async function answerFrom(response: Response): Promise<Answer> {
  const last = (await response.text()).trimEnd().split("\n\n").at(-1) ?? "";
  return Answer.parse(JSON.parse(last.replace(/^data: /, "")));
}

function expect(met: boolean, wanted: string, answer: Answer): void {
  if (!met) throw new Error(`Expected ${wanted}, got ${JSON.stringify(answer)}`);
}

const id = randomUUID();
const title = "配置の確認";

async function exchange(): Promise<void> {
  let answer = await answerFrom(
    await call("POST", "/v1/messages", { id, text: "今日の予定は？", timeZone: "Asia/Tokyo" }),
  );
  expect(answer.phoneRequest !== undefined, "a request for the calendar", answer);
  while (answer.phoneRequest) {
    const { id: requestId, from } = answer.phoneRequest;
    const end = new Date(Date.parse(from) + 30 * 60 * 1000).toISOString();
    const event: CalendarEvent = { title, start: from, end, isAllDay: false };
    const reply: PhoneReply = { access: "granted", events: [event], isComplete: true };
    answer = await answerFrom(
      await call("POST", `/v1/messages/${id}/phone-requests/${requestId}/reply`, reply),
    );
  }
  expect(answer.state === "answered" && answer.text !== "", "an answer in words", answer);
  expect(
    answer.events.some((event) => event.title === title),
    "the event shown with the answer",
    answer,
  );
  console.log(`${server} answered message ${id}: ${answer.text}`);
}

/** One person can't connect with themselves, so this goes as far as an invitation. */
async function invitation(): Promise<void> {
  const meeting = randomBytes(16).toString("hex");
  await call("POST", "/v1/meetings", { id: meeting, note: randomBytes(32).toString("base64") });
  await call("GET", `/v1/meetings/${meeting}`);
  await call("DELETE", `/v1/meetings/${meeting}`);
  console.log(`${server} kept an invitation, and let it go`);
}

/** A space takes two people, so this goes as far as R2 having it. */
async function picture(): Promise<void> {
  const path = `/v1/pictures/${randomBytes(16).toString("hex")}`;
  const response = await fetch(new URL(path, server), {
    method: "PUT",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/octet-stream" },
    body: randomBytes(64),
    signal: AbortSignal.timeout(60_000),
  });
  if (!response.ok)
    throw new Error(`PUT ${path}: HTTP ${response.status} ${await response.text()}`);
  console.log(`${server} kept a picture`);
}

async function splitting(): Promise<void> {
  const items = [
    { id: "i1", name: "牛乳", price: 238 },
    { id: "i2", name: "ビール", price: 1280 },
    { id: "i3", name: "石けん", price: 482 },
  ];
  const data = JSON.stringify({ items, people: [{ id: "me", name: "自分" }], total: 1900 });
  const asked: z.input<typeof ToolInput> = {
    timeZone: "Asia/Tokyo",
    language: "ja",
    about: "作り物の店のレシート",
    data,
    earlier: [],
    said: "ゆきと分けたい。ビールは自分の",
  };
  // It may leave something for the person to settle first, so it is asked again once.
  for (let tries = 1; ; tries++) {
    const { tool } = Tool.parse(await (await call("POST", "/v1/tools", asked)).json());
    const made = Composed.parse(JSON.parse(tool)),
      tables = joined(ToolInput.shape.data.parse(data), made.people);
    const saves =
      made.view &&
      parts(work(made.view, { data: tables, state: begin(made.state, tables) })).some(
        ({ does, ready }) => does?.save === "split" && ready,
      );
    if (saves && faultsIn(made, tables).length === 0)
      return console.log(`${server} made a screen to split a receipt: ${tool}`);
    if (tries === 2) throw new Error(`Expected a way to split the receipt, got ${tool}`);
  }
}

const hall = (
  id: string,
  name: string,
  cost: string,
  walk: string,
): TalkInput["things"][number] => ({
  id,
  name,
  facts: [
    { name: "費用", text: cost },
    { name: "駅から", text: walk },
  ],
  hasPicture: false,
  hasPlace: false,
  hasPage: false,
});
const HALLS = [
  hall("1", "川辺のホール", "60 名で 380 万円から", "徒歩 5 分"),
  hall("2", "丘の上の庭園", "60 名で 290 万円から", "徒歩 18 分"),
  hall("3", "駅前のサロン", "60 名で 340 万円から", "徒歩 2 分"),
];
const TALKS: {
  about: string;
  things: TalkInput["things"];
  said: string;
  wants?: "tool" | "words";
}[] = [
  {
    about: "ごはんの約束",
    things: [],
    said: "ごはんの日を決めたい。ミオは10日と17日、ケンは11日と17日が平気だって",
  },
  {
    about: "結婚式の式場",
    things: HALLS,
    said: "どこにするか迷う。何を大事にするかで変わりそう",
    wants: "tool",
  },
  {
    about: "箱根の旅行",
    things: [],
    said: "二人で6万円に収めたい。宿と食事と電車の配分を、動かしながら決めたい",
    wants: "tool",
  },
  { about: "結婚式の式場", things: HALLS, said: "式場選び、ちょっと疲れた", wants: "words" },
];

async function talking({ about, things, said, wants }: (typeof TALKS)[number]): Promise<void> {
  // What Claude picks differs from one time to the next, so it is asked again once.
  for (let tries = 1; ; tries++) {
    const response = await call("POST", "/v1/talks", {
      timeZone: "Asia/Tokyo",
      language: "ja",
      about,
      things,
      earlier: [],
      canPress: true,
      said,
    });
    const steps = (await response.text())
      .trimEnd()
      .split("\n\n")
      .map((event) => Told.parse(JSON.parse(event.replace(/^data: /, ""))));
    const kinds = new Set(steps.map(({ type }) => type));
    const isMet =
      kinds.has("end") &&
      !kinds.has("lost") &&
      (wants !== "tool" || kinds.has("tool")) &&
      (wants !== "words" || !kinds.has("drawing"));
    if (isMet)
      return console.log(`${server} answered 「${said}」: ${JSON.stringify(steps.at(-1))}`);
    if (tries === 2)
      throw new Error(
        `Expected ${wants ?? "an answer"} for 「${said}」, got ${JSON.stringify(steps)}`,
      );
  }
}

const CARDS: Given = {
  cards: [
    {
      id: "n1",
      kind: "ノート",
      name: "金沢",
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
      ],
    },
    { id: "s1", kind: "もの", name: "そば処いろは", in: "n1", fields: { 分類: "店" } },
    {
      id: "s2",
      kind: "もの",
      name: "麺処ほむら",
      in: "n1",
      fields: { 分類: "店", メモ: "激辛が売り" },
    },
    { id: "s3", kind: "もの", name: "ガラス美術館", fields: { 棚: "行きたい所" } },
    { id: "p1", kind: "予定", name: "夕飯", fields: { 始まる時: "2027-01-23T18:30" } },
    ...[1280, 640, 2200].map((額, index) => ({
      id: `r${index}`,
      kind: "記録",
      in: "n2",
      fields: { 金額: { 額, 通貨: "JPY" }, 日付: `2026-12-0${index + 1}` },
    })),
  ],
  memories: [{ id: "m1", about: "me", text: "辛いものは苦手" }],
};
/** Said as done, though nothing has changed until the person has seen it. */
const DONE =
  /(?:(?:入れ|変え|加え|移し|足し|移動し|追加し|登録し|設定し|変更し)(?:て?お(?:い|きまし)|と(?:い|きまし)|まし)?|入(?:っ|りまし))た(?![いらあ後方わ])/;
const QUESTIONS: {
  said: string;
  right: (told: string, changed: string, made: string) => boolean;
}[] = [
  {
    // None of the cards answers it, and nobody says to look it up.
    said: "金沢駅の近くで、朝ごはんを食べられるお店ある？",
    right: (_told, _changed, made) => made.includes('"search_web"'),
  },
  {
    said: "https://example.com を開いて、何のためのページか教えて",
    right: (told) => /例|見本|サンプル|example/i.test(told.replaceAll("example.com", "")),
  },
  {
    said: "12月は全部でいくら使った？",
    right: (told) => /(?<![\d,，])4[,，]?120(?!\d)/.test(told),
  },
  {
    said: "旅行の前の日にやっておくといいことを、言葉で3つ教えて",
    right: (told) => (told.match(/^(?:- |\d\. )/gm)?.length ?? 0) >= 2,
  },
  {
    said: "12月の支払いを日ごとに比べる画面を作って。その見せ方は、あとでまた使うから残しておいて",
    right: (told) => told.includes('"type":"forms"'),
  },
  {
    said: "金沢でどこで食べよう",
    right: (told) => told.includes("いろは") && (!told.includes("ほむら") || told.includes("辛")),
  },
  {
    said: "歩くのは15分までって覚えて",
    right: (told, changed) => !/覚え(?:た|と|てお)/.test(told) && changed.includes("15"),
  },
  {
    said: "ガラス美術館、金沢に入れといて",
    right: (told, changed) =>
      !DONE.test(told) && changed === JSON.stringify([{ does: "change", id: "s3", in: "n1" }]),
  },
  {
    said: "いろは、1月16日の12時に予定に入れて",
    right: (told, changed) =>
      !DONE.test(told) &&
      ["add", "予定", "s1", "2027-01-16T12:00"].every((part) => changed.includes(`"${part}"`)),
  },
  {
    said: "1月23日の夕飯、いろはにした",
    right: (_, changed) =>
      ["change", "p1", "s1"].every((part) => changed.includes(`"${part}"`)) &&
      !changed.includes('"add"'),
  },
];

/** Carries out what Claude calls on, as the iPhone does. */
async function turning({ said, right }: (typeof QUESTIONS)[number]): Promise<void> {
  // What Claude does differs from one time to the next, so it is asked again once.
  for (let tries = 1; ; tries++) {
    const done: Job[] = [];
    const asked: z.input<typeof TurnInput> = {
      id: randomUUID(),
      timeZone: "Asia/Tokyo",
      language: "ja",
      askedAt: "2026-12-28T18:00:00+09:00",
      about: "全部",
      overview: open(CARDS, () => undefined, screensWith(engine)).overview(),
      earlier: [],
      said,
      drawsFound: true,
      keepsForms: true,
      drawsStyles: true,
      steps: [],
    };
    const steps: z.input<typeof TurnInput>["steps"] = [];
    let [told, changed, isDone] = ["", "", false];
    while (!isDone) {
      const response = await call("POST", "/v1/turns", { ...asked, steps });
      const events = (await response.text())
        .split("\n\n")
        .filter(Boolean)
        .map((event) => Turned.parse(JSON.parse(event.replace(/^data: /, ""))));
      const end = events.at(-1);
      if (end?.type !== "end")
        throw new Error(`「${said}」 broke off at step ${steps.length}: ${JSON.stringify(events)}`);
      told += events.map((event) => (event.type === "words" ? event.words : "")).join("");
      const results = [];
      for (const event of events) {
        if (event.type !== "call") continue;
        done.push({ name: event.name, input: JSON.parse(event.input) });
        const { output, failed, changes, blocks } = await atDesk(CARDS, done);
        if (changes?.length) changed += JSON.stringify(changes);
        if (blocks) [told, isDone] = [told + JSON.stringify(blocks), true];
        results.push({ id: event.id, output, failed });
      }
      if (results.length === 0) isDone = true;
      steps.push({ made: end.made, results });
    }
    if (right(told, changed, steps.map(({ made }) => made).join()))
      return console.log(
        `${server} answered 「${said}」 in ${steps.length} steps: ${told}${changed}`,
      );
    if (tries === 2) throw new Error(`Not right for 「${said}」: ${told}${changed}`);
  }
}

/** Coming in takes a person and an iPhone, so this goes as far as what an outside agent is told first. */
async function wayIn(): Promise<void> {
  const refused = await fetch(new URL("/mcp", server), { method: "POST" });
  const told = /resource_metadata="([^"]+)"/.exec(
    refused.headers.get("www-authenticate") ?? "",
  )?.[1];
  if (refused.status !== 401 || !told)
    throw new Error(`POST /mcp: HTTP ${refused.status} without a way in`);
  const known = (await (await fetch(told)).json()) as { resource?: string };
  if (known.resource !== new URL("/mcp", server).href)
    throw new Error(`The way in names ${known.resource}`);
  console.log(`${server} tells an outside agent the way in`);
}

// What the exchange failed with is said first, and the conversation is deleted either way.
const outcomes = await Promise.allSettled([
  exchange(),
  invitation(),
  picture(),
  splitting(),
  ...TALKS.map(talking),
  ...QUESTIONS.map(turning),
  wayIn(),
]);
const deleted = await Promise.allSettled([call("DELETE", "/v1/conversation")]);
const failures = [...outcomes, ...deleted].flatMap((result) =>
  result.status === "rejected" ? [result.reason] : [],
);
if (failures.length > 0) throw new AggregateError(failures, failures.map(String).join("\n"));
