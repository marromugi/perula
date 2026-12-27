import { evictDurableObject, runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { env, exports } from "cloudflare:workers";
import { afterEach, describe, expect, it, vi } from "vitest";
import { z } from "zod";
import { Allowance } from "../src/assistant/allowance";
import { CHECKER } from "../src/signin";
import { answersIn, claudeSaw, DENTIST, lastOf, Phone } from "./phone";

const assistantOf = (phone: Phone) => exports.Assistant.getByName(phone.person);
const tag = () => crypto.randomUUID();
const DINNER = {
  ...DENTIST,
  title: "夕食",
  start: "2026-12-22T19:00:00+09:00",
  end: "2026-12-22T21:00:00+09:00",
};
const UNRELATED = { ...DENTIST, title: "関係ない会議" };

afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describe("asking about plans", () => {
  it("asks the phone for the calendar, then answers with the events the answer is about", async () => {
    const phone = new Phone();
    const id = tag();
    const waiting = await phone.ask("今日の予定は？", id);
    expect(waiting).toEqual({
      state: "waitingForPhone",
      text: "",
      events: [],
      phoneRequest: {
        id: expect.stringMatching(/^\d+$/),
        from: "2026-12-22T00:00:00+09:00",
        to: "2026-12-23T00:00:00+09:00",
      },
    });

    const answers = await answersIn(
      await phone.reply(id, waiting.phoneRequest?.id, { events: [DENTIST, UNRELATED] }),
    );
    expect(answers.at(-1)).toEqual({ state: "answered", text: "歯医者 です。", events: [DENTIST] });
    expect(answers.slice(0, -1).every((answer) => answer.state === "working")).toBe(true);
  });

  it("sends the answer little by little", async () => {
    const phone = new Phone();
    const id = tag();
    const { phoneRequest } = await phone.ask("ゆっくり、予定は？", id);
    const long = { ...DENTIST, title: "とても長い名前の、家族みんなで行く歯医者" };
    const response = await phone.reply(id, phoneRequest?.id, { events: [long] });
    expect(response.headers.get("cache-control")).toBe("no-store");
    const answers = await answersIn(response);
    expect(new Set(answers.map((answer) => JSON.stringify(answer))).size).toBe(answers.length);
    const texts = answers.map((answer) => answer.text).filter((text) => text !== "");
    expect(texts.length).toBeGreaterThan(2);
    expect(texts.at(-1)).toBe(`${long.title} です。`);
  });

  it("leaves no copy of the conversation with the model's maker", async () => {
    const mark = tag();
    await new Phone().ask(mark);
    expect((await claudeSaw(mark))[0]?.body).not.toContain('"thread"');
  });

  it("tells the model when the message was sent, in the person's time zone", async () => {
    const mark = tag();
    await new Phone().ask(mark);
    const [request] = await claudeSaw(mark);
    const sent = /Sent (\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\+09:00), \w+day, Asia\/Tokyo/.exec(
      request?.body ?? "",
    )?.[1];
    expect(Math.abs(Date.now() - Date.parse(sent ?? ""))).toBeLessThan(60_000);
  });

  it("goes on when the server slept while the phone was asked", async () => {
    const phone = new Phone();
    const id = tag();
    const waiting = await phone.ask("今日の予定は？", id);
    await evictDurableObject(assistantOf(phone));
    const answer = await lastOf(
      await phone.reply(id, waiting.phoneRequest?.id, { events: [DENTIST] }),
    );
    expect(answer).toMatchObject({ state: "answered", text: "歯医者 です。", events: [DENTIST] });
  });

  it.each(["予定は？", "同時に予定は？", "片方だけ予定は？"])(
    "says so, without asking the model again, when the phone may not read the calendar: %s",
    async (text) => {
      const phone = new Phone();
      const [id, mark] = [tag(), tag()];
      const waiting = await phone.ask(`${text} ${mark}`, id);
      const answer = await lastOf(
        await phone.reply(id, waiting.phoneRequest?.id, { access: "denied" }),
      );
      expect(answer).toEqual({ state: "calendarDenied", text: "", events: [] });
      expect(await claudeSaw(mark)).toHaveLength(1);
    },
  );

  it("never shows what the model wrote before the calendar was read", async () => {
    const phone = new Phone();
    const id = tag();
    const before = await answersIn(await phone.send("ひとことと予定", id));
    const after = await answersIn(
      await phone.reply(id, before.at(-1)?.phoneRequest?.id, { events: [DENTIST] }),
    );
    expect([...before, ...after].filter(({ text }) => text.includes("調べます"))).toEqual([]);
    expect(after.at(-1)).toMatchObject({ state: "answered", text: "歯医者 です。" });
    expect((await phone.exchanges()).at(-1)?.answer.text).toBe("歯医者 です。");
  });

  it("never shows what the model wrote after it asked for a span that is none", async () => {
    const answers = await answersIn(await new Phone().send("ゆっくり、変な日付の予定をひとりごと"));
    expect(answers.at(-1)?.state).toBe("waitingForPhone");
    expect(answers.map(({ text }) => text).join("")).toBe("");
  });

  it("lists events in the order they start, each once, also when the model read twice", async () => {
    const phone = new Phone();
    const id = tag();
    const first = await phone.ask("二日の予定は？", id);
    const second = await lastOf(
      await phone.reply(id, first.phoneRequest?.id, { events: [DENTIST, DINNER] }),
    );
    const tomorrow = {
      ...DENTIST,
      title: "散歩",
      start: "2026-12-23T09:00:00+09:00",
      end: "2026-12-23T10:00:00+09:00",
    };
    const answer = await lastOf(
      await phone.reply(id, second.phoneRequest?.id, { events: [DINNER, tomorrow] }),
    );
    expect(answer.events).toEqual([DENTIST, DINNER, tomorrow]);
  });

  it("asks the phone for no span that ends before it starts", async () => {
    expect(await new Phone().ask("逆の予定は？")).toMatchObject({
      state: "answered",
      text: "予定はありません。",
    });
  });

  it("tells the model of events left out because they were too many to read", async () => {
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const waiting = await phone.ask(`予定は？ ${mark}`, id);
    const events = Array.from({ length: 200 }, () => ({ ...DENTIST, title: "長".repeat(100) }));
    await lastOf(await phone.reply(id, waiting.phoneRequest?.id, { events }));
    const body = (await claudeSaw(mark)).at(-1)?.body;
    expect(body).toContain('isComplete\\":false');
    expect(body).not.toContain("truncated");
  });

  it("shows nothing beside word that the calendar may not be read", async () => {
    const phone = new Phone();
    const id = tag();
    const waiting = await phone.ask("ひとこと、予定は？", id);
    const answer = await lastOf(
      await phone.reply(id, waiting.phoneRequest?.id, { access: "denied" }),
    );
    expect(answer).toEqual({ state: "calendarDenied", text: "", events: [] });
  });

  it("shows no words while they are written, either, when one of two reads was refused", async () => {
    const phone = new Phone();
    const id = tag();
    const first = await phone.ask("二日の予定は？", id);
    const second = await lastOf(
      await phone.reply(id, first.phoneRequest?.id, { events: [DENTIST] }),
    );
    const answers = await answersIn(
      await phone.reply(id, second.phoneRequest?.id, { access: "denied" }),
    );
    expect(answers.at(-1)).toEqual({ state: "calendarDenied", text: "", events: [] });
    expect(answers.map(({ text }) => text).join("")).toBe("");
  });

  it("lets the model correct a span of time it wrote wrongly", async () => {
    const answer = await new Phone().ask("変な日付の予定は？");
    expect(answer).toMatchObject({ state: "answered", text: "予定はありません。" });
  });

  it("asks for words when the model showed events without any", async () => {
    const quiet = { ...DENTIST, title: "無言の会" };
    const answer = await new Phone().plans("今日の予定は？", [quiet]);
    expect(answer).toEqual({ state: "answered", text: "これです。", events: [quiet] });
  });

  it("tells the model when there were more events than fit", async () => {
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const waiting = await phone.ask(`予定は？ ${mark}`, id);
    await lastOf(
      await phone.reply(id, waiting.phoneRequest?.id, { events: [DENTIST], isComplete: false }),
    );
    expect((await claudeSaw(mark)).at(-1)?.body).toContain('isComplete\\":false');
  });
});

describe("an event deleted since the last answer", () => {
  it("is nowhere in what the model sees for the next question", async () => {
    const phone = new Phone();
    const [first, second] = [tag(), tag()];
    await phone.plans(`今日の予定は？ ${first}`, [DENTIST, DINNER]);
    const answer = await phone.plans(`もう一度、今日の予定は？ ${second}`, [DINNER]);
    expect(answer).toEqual({ state: "answered", text: "夕食 です。", events: [DINNER] });

    const later = await claudeSaw(second);
    expect(later).toHaveLength(2);
    for (const { body } of later) {
      expect(body).toMatch(
        new RegExp(`<earlier>[^<]*${first}[^<]*between 2026-12-22T[^<]*</earlier>`),
      );
      expect(body).not.toContain("歯医者");
    }
  });

  it("goes with the questions that got no answer, and all but the newest twenty", async () => {
    const phone = new Phone();
    const [failed, old, mark] = [tag(), tag(), tag()];
    await phone.ask(`こんにちは ${old}`);
    await phone.ask(`故障して ${failed}`);
    const count = 20;
    for (let id = 0; id < count; id += 1) {
      await assistantOf(phone).notice({ id: String(id), source: "timer", text: `知らせ${id}番` });
    }
    await phone.ask(mark);
    const [request] = await claudeSaw(mark);
    expect(request?.body).toContain("知らせ1番");
    for (const gone of ["知らせ0番", failed, old]) expect(request?.body).not.toContain(gone);
  });

  it("goes with the questions whose calendar was never read, whatever the model wrote before it", async () => {
    const phone = new Phone();
    const [id, denied, superseded, mark] = [tag(), tag(), tag(), tag()];
    const { phoneRequest } = await phone.ask(`ひとこと、予定は？ ${denied}`, id);
    await lastOf(await phone.reply(id, phoneRequest?.id, { access: "denied" }));
    await phone.ask(`ひとこと、予定は？ ${superseded}`);
    await phone.ask(mark);
    const [request] = await claudeSaw(mark);
    for (const gone of [denied, superseded, "<earlier>\\n"])
      expect(request?.body).not.toContain(gone);
  });

  it("leaves answers that never read the calendar in the model's sight", async () => {
    const phone = new Phone();
    const mark = tag();
    await phone.ask("こんにちは");
    await phone.ask(`元気？ ${mark}`);
    expect((await claudeSaw(mark))[0]?.body).toContain("いまは予定のことだけ答えられます。");
  });
});

describe("sending the same message again", () => {
  it("gives the same answer without asking the model again", async () => {
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const text = `予定は？ ${mark}`;
    const answer = await phone.plans(text, [DENTIST], id);
    expect(await phone.ask(text, id)).toEqual(answer);
    expect(await claudeSaw(mark)).toHaveLength(2);
    expect(await phone.exchanges()).toHaveLength(1);
  });

  it("gives the same request while the phone is asked", async () => {
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const waiting = await phone.ask(`予定は？ ${mark}`, id);
    expect(await phone.ask(`予定は？ ${mark}`, id)).toEqual(waiting);
    expect(await claudeSaw(mark)).toHaveLength(1);
  });

  it("runs once when both arrive together", async () => {
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const answers = await Promise.all([phone.ask(mark, id), phone.ask(mark, id)]);
    expect(answers[0]).toEqual(answers[1]);
    expect(await claudeSaw(mark)).toHaveLength(1);
  });

  it("gives the same answer when the phone replies again", async () => {
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const waiting = await phone.ask(`予定は？ ${mark}`, id);
    const answer = await lastOf(
      await phone.reply(id, waiting.phoneRequest?.id, { events: [DENTIST] }),
    );
    expect(
      await lastOf(await phone.reply(id, waiting.phoneRequest?.id, { events: [DINNER] })),
    ).toEqual(answer);
    expect(await claudeSaw(mark)).toHaveLength(2);
  });
});

describe("a message too old to be shown", () => {
  it("is not found, whether it is sent again or read again", async () => {
    const phone = new Phone();
    const id = tag();
    await phone.ask("こんにちは", id);
    for (let count = 0; count < 210; count += 1) {
      await assistantOf(phone).notice({ id: String(count), source: "timer", text: "こんにちは" });
    }
    await vi.waitFor(
      async () =>
        expect((await phone.exchanges()).some((exchange) => exchange.id === id)).toBe(false),
      15_000,
    );
    expect((await phone.send("こんにちは", id)).status).toBe(404);
    expect((await phone.call("GET", `/v1/messages/${id}/answer`)).status).toBe(404);
  });
});

describe("a question that is left behind", () => {
  it("is given up when a new one arrives", async () => {
    const phone = new Phone();
    await phone.ask("今日の予定は？");
    expect(await phone.ask("こんにちは")).toMatchObject({ state: "answered" });
    expect((await phone.exchanges()).map(({ answer }) => answer.state)).toEqual([
      "unanswered",
      "answered",
    ]);
  });

  it("is not given up when an older message is sent again", async () => {
    const phone = new Phone();
    const [older, newer] = [tag(), tag()];
    await phone.ask("こんにちは", older);
    const waiting = await phone.ask("今日の予定は？", newer);
    await phone.ask("こんにちは", older);
    expect(
      await lastOf(await phone.reply(newer, waiting.phoneRequest?.id, { events: [DENTIST] })),
    ).toMatchObject({ state: "answered", events: [DENTIST] });
  });

  it("is not given up for a notice from outside", async () => {
    const phone = new Phone();
    const asked = phone.ask("ゆっくり、今日の予定は？");
    await vi.waitFor(async () => expect(await phone.exchanges()).toHaveLength(1));
    await assistantOf(phone).notice({ id: "1", source: "webhook", text: "荷物が届きました" });
    expect(await asked).toMatchObject({ state: "waitingForPhone" });
  });

  it("can be read again while it waits for its turn", async () => {
    const phone = new Phone();
    const [first, second] = [tag(), tag()];
    const running = phone.ask("ゆっくり話して", first);
    await vi.waitFor(async () => expect(await phone.exchanges()).toHaveLength(1));
    const queued = phone.ask("こんにちは", second);
    const followed = await vi.waitFor(async () => {
      const response = await phone.call("GET", `/v1/messages/${second}/answer`);
      expect(response.status).toBe(200);
      return response;
    });
    expect((await phone.exchanges()).map(({ id }) => id)).toEqual([first]);
    expect(await lastOf(followed)).toMatchObject({ state: "answered" });
    expect(await running).toMatchObject({ state: "answered" });
    expect(await queued).toMatchObject({ state: "answered" });
  });

  it("is given up when a new one arrived before it got to ask the phone", async () => {
    const phone = new Phone();
    const first = phone.ask("ゆっくり、今日の予定は？");
    await vi.waitFor(async () => expect(await phone.exchanges()).toHaveLength(1));
    expect(await phone.ask("こんにちは")).toMatchObject({ state: "answered" });
    expect(await first).toMatchObject({ state: "unanswered" });
  });

  it("is given up when the phone stays silent for ten minutes", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => undefined);
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const waiting = await phone.ask(`予定は？ ${mark}`, id);
    vi.useFakeTimers({ toFake: ["Date"], now: Date.now() + 9 * 60_000 });
    await runDurableObjectAlarm(assistantOf(phone));
    expect((await phone.exchanges())[0]?.answer.state).toBe("waitingForPhone");
    vi.setSystemTime(Date.now() + 2 * 60_000);
    await evictDurableObject(assistantOf(phone));
    await runDurableObjectAlarm(assistantOf(phone));
    await vi.waitFor(async () =>
      expect((await phone.exchanges())[0]?.answer.state).toBe("unanswered"),
    );
    await vi.waitFor(() => expect(JSON.stringify(log.mock.calls)).toContain("phoneSilent"));

    expect(
      await lastOf(await phone.reply(id, waiting.phoneRequest?.id, { events: [DENTIST] })),
    ).toMatchObject({ state: "unanswered" });
    expect(await claudeSaw(mark)).toHaveLength(1);
  });
});

describe("when the model fails", () => {
  it("does not take half an answer for one", async () => {
    expect(await new Phone().ask("切れて")).toMatchObject({ state: "unanswered" });
  });

  it("does not take an answer that ran out of room for a whole one", async () => {
    expect(await new Phone().ask("長すぎ")).toEqual({ state: "unanswered", text: "", events: [] });
  });

  it("leaves the question unanswered and answers the next one", async () => {
    const phone = new Phone();
    expect(await phone.ask("故障して")).toEqual({ state: "unanswered", text: "", events: [] });
    expect(await phone.ask("こんにちは")).toMatchObject({ state: "answered" });
  });
});

describe("reading again", () => {
  it("shows the whole conversation, oldest first", async () => {
    const phone = new Phone();
    await phone.plans("今日の予定は？", [DENTIST]);
    await phone.ask("こんにちは");
    const exchanges = await phone.exchanges();
    expect(exchanges.map(({ author, text }) => [author, text])).toEqual([
      ["person", "今日の予定は？"],
      ["person", "こんにちは"],
    ]);
    expect(exchanges[0]?.answer).toEqual({
      state: "answered",
      text: "歯医者 です。",
      events: [DENTIST],
    });
  });

  it("follows an answer that is still being written", async () => {
    const phone = new Phone();
    const id = tag();
    const sent = phone.send("ゆっくり話して", id);
    await vi.waitFor(async () => expect(await phone.exchanges()).toHaveLength(1));
    const followed = await answersIn(await phone.call("GET", `/v1/messages/${id}/answer`));
    expect(followed.at(-1)).toEqual((await answersIn(await sent)).at(-1));
    expect(followed.length).toBeGreaterThan(1);
  });

  it("goes on writing after the phone has gone away", async () => {
    const phone = new Phone();
    const response = await phone.send("ゆっくり話して");
    await response.body?.cancel();
    await vi.waitFor(
      async () => expect((await phone.exchanges())[0]?.answer.state).toBe("answered"),
      5000,
    );
  });

  it("shows nobody else's messages", async () => {
    const [phone, other] = [new Phone(), new Phone()];
    const id = tag();
    await phone.ask("今日の予定は？", id);
    expect(await other.exchanges()).toEqual([]);
    expect((await other.call("GET", `/v1/messages/${id}/answer`)).status).toBe(404);
    expect((await other.reply(id, "1", {})).status).toBe(404);
  });
});

describe("deleting the conversation", () => {
  it("leaves nothing of it on the server", async () => {
    const phone = new Phone();
    await phone.plans("今日の予定は？", [DENTIST]);
    expect((await phone.call("DELETE", "/v1/conversation")).status).toBe(204);

    const stored = await runInDurableObject(assistantOf(phone), (_, { storage }) => {
      const tables = storage.sql
        .exec<{ name: string }>("SELECT name FROM sqlite_master WHERE type = 'table'")
        .toArray();
      const rows = tables
        .map(({ name }) => name)
        .filter((name) => !name.startsWith("_cf_") && !name.startsWith("sqlite_"))
        .flatMap((name) => storage.sql.exec(`SELECT * FROM "${name}"`).toArray());
      return JSON.stringify(rows);
    });
    expect(stored).not.toContain("予定");
    expect(stored).not.toContain("歯医者");
    expect(await phone.exchanges()).toEqual([]);
  });

  it("works while an answer is being written, and the next question starts afresh", async () => {
    const phone = new Phone();
    const [before, after] = [tag(), tag()];
    await phone.ask(`予定は？ ${before}`);
    await phone.call("DELETE", "/v1/conversation");
    expect(await phone.ask(after)).toMatchObject({ state: "answered" });
    expect((await claudeSaw(after))[0]?.body).not.toContain(before);
  });

  it("leaves not even when messages were sent, two days later", async () => {
    const phone = new Phone();
    await phone.ask("こんにちは");
    await phone.call("DELETE", "/v1/conversation");
    expect(await phone.exchanges()).toEqual([]);
    const times = () =>
      runInDurableObject(assistantOf(phone), (_, { storage }) =>
        storage.sql.exec("SELECT at FROM sent").toArray(),
      );
    expect(await times()).toHaveLength(1);
    await evictDurableObject(assistantOf(phone));
    vi.useFakeTimers({ toFake: ["Date"], now: Date.now() + 47 * 60 * 60_000 });
    await runDurableObjectAlarm(assistantOf(phone));
    expect(await times()).toHaveLength(1);
    vi.setSystemTime(Date.now() + 61 * 60_000);
    expect(await runDurableObjectAlarm(assistantOf(phone))).toBe(true);
    expect(await times()).toEqual([]);
    expect(await phone.ask("こんにちは")).toMatchObject({ state: "answered" });
  });

  it("leaves no time that no longer counts", async () => {
    const phone = new Phone();
    await phone.ask("こんにちは");
    vi.useFakeTimers({ toFake: ["Date"], now: Date.now() + 30 * 24 * 60 * 60_000 });
    await phone.call("DELETE", "/v1/conversation");
    const times = await runInDurableObject(assistantOf(phone), (_, { storage }) =>
      storage.sql.exec("SELECT at FROM sent").toArray(),
    );
    expect(times).toEqual([]);
  });

  it("says so when it failed", async () => {
    const phone = new Phone();
    await phone.ask("こんにちは");
    vi.spyOn(Allowance.prototype, "restore").mockImplementation(() => {
      throw new Error("storage failed");
    });
    expect((await phone.call("DELETE", "/v1/conversation")).status).toBe(500);
  });

  it("does not give back the day's messages", async () => {
    const phone = new Phone();
    for (const text of ["一", "二", "三"]) await phone.ask(text);
    await phone.call("DELETE", "/v1/conversation");
    expect((await phone.send("四")).status).toBe(429);
  });
});

describe("the day's messages", () => {
  it("run out without asking the model, while messages already sent can be sent again", async () => {
    const phone = new Phone();
    const [id, mark] = [tag(), tag()];
    const first = await phone.ask("一", id);
    await phone.ask("二");
    await phone.ask("三");
    const refused = await phone.send(mark);
    expect([refused.status, await refused.json()]).toEqual([429, { code: "dailyLimit" }]);
    expect(await claudeSaw(mark)).toEqual([]);
    expect(await phone.ask("一", id)).toEqual(first);
  });

  it("are as many as is set apart for the check after a deploy, also after it slept", async () => {
    const checker = new Phone(CHECKER, env.CHECK_SECRET);
    for (const text of ["一", "二", "三"]) await checker.ask(text);
    await evictDurableObject(assistantOf(checker));
    expect(await checker.ask("四")).toMatchObject({ state: "answered" });
    expect((await checker.send("五")).status).toBe(429);
  });
});

describe("the log", () => {
  /** What was logged about answers, each line as it was written. */
  const watch = () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => undefined);
    return () => log.mock.calls.map(([line]): unknown => JSON.parse(String(line)));
  };
  const line = (message: string, outcome: string, calls: number) => ({
    event: "answer",
    message,
    ms: expect.any(Number),
    model: "claude-haiku-5-5",
    input: 3210 * calls,
    output: 5 * calls,
    calls,
    outcome,
  });

  it("has one line for an answer, with what it took and nothing else", async () => {
    const lines = watch();
    const phone = new Phone();
    const id = tag();
    const waiting = await phone.ask("今日の予定は？", id);
    expect(lines()).toEqual([]);
    await scheduler.wait(300);
    await lastOf(await phone.reply(id, waiting.phoneRequest?.id, { events: [DENTIST] }));
    await vi.waitFor(() => expect(lines()).toEqual([line(id, "answered", 2)]));
    const [{ ms }] = z.tuple([z.object({ ms: z.number() })]).parse(lines());
    expect(ms).toBeGreaterThanOrEqual(300);
    expect(ms).toBeLessThan(20_000);
  });

  it.each([
    ["長すぎ", "outOfRoom", 1],
    ["何もなし", "empty", 1],
  ])("says how an answer without words ended: %s", async (text, outcome, calls) => {
    const lines = watch();
    const id = tag();
    expect(await new Phone().ask(text, id)).toMatchObject({ state: "unanswered" });
    await vi.waitFor(() => expect(lines()).toEqual([line(id, outcome, calls)]));
  });

  it("counts a call that failed, and not what an earlier question took", async () => {
    const lines = watch();
    const phone = new Phone();
    const [first, broken, busy] = [tag(), tag(), tag()];
    await phone.ask("一", first);
    await phone.ask("故障", broken);
    await phone.ask(`混雑 ${busy}`, busy);
    await vi.waitFor(() =>
      expect(lines()).toEqual([
        line(first, "answered", 1),
        { ...line(broken, "model_error", 1), input: 0, output: 0 },
        { ...line(busy, "answered", 2), input: 3210, output: 5 },
      ]),
    );
  });

  it("says when the answer ran out of room after the calendar was read", async () => {
    const lines = watch();
    const id = tag();
    await new Phone().plans("今日の予定は？", [{ ...DENTIST, title: "あふれる会" }], id);
    await vi.waitFor(() => expect(lines()).toEqual([line(id, "outOfRoom", 2)]));
  });

  it("names the model that was called, also when another was set since", async () => {
    const lines = watch();
    const phone = new Phone();
    const id = tag();
    const waiting = await phone.ask("今日の予定は？", id);
    const set = env.MODEL;
    try {
      Object.assign(env, { MODEL: "claude-sonnet-5-6" });
      await lastOf(await phone.reply(id, waiting.phoneRequest?.id, { access: "denied" }));
      await vi.waitFor(() => expect(lines()).toEqual([line(id, "calendarDenied", 1)]));
    } finally {
      Object.assign(env, { MODEL: set });
    }
  });

  it("says when the calendar was refused, a newer question came, or the day was used up", async () => {
    const lines = watch();
    const phone = new Phone();
    const [denied, left, last, refused] = [tag(), tag(), tag(), tag()];
    const waiting = await phone.ask("今日の予定は？", denied);
    await lastOf(await phone.reply(denied, waiting.phoneRequest?.id, { access: "denied" }));
    await phone.ask("明日の予定は？", left);
    await phone.ask("一", last);
    expect((await phone.send("二", refused)).status).toBe(429);
    await vi.waitFor(() =>
      expect(lines()).toEqual([
        line(denied, "calendarDenied", 1),
        line(left, "superseded", 1),
        line(last, "answered", 1),
        { ...line(refused, "dailyLimit", 0), ms: 0 },
      ]),
    );
  });

  it("holds nothing of a question, its answer, or the plans", async () => {
    const levels = ["debug", "info", "log", "warn", "error"] as const;
    const logs = levels.map((level) =>
      vi.spyOn(console, level).mockImplementation(() => undefined),
    );
    expect(await new Phone().plans("今日の予定は？", [DENTIST])).toMatchObject({
      state: "answered",
    });
    const logged = () => JSON.stringify(logs.flatMap((log) => log.mock.calls));
    await vi.waitFor(() => expect(logged()).toContain("answered"));
    expect(logged()).not.toMatch(/歯医者|予定|2026-12-2|apple:/);
  });

  it("holds nothing of what an error says, which can be the person's words", async () => {
    const log = vi.spyOn(console, "error").mockImplementation(() => undefined);
    vi.spyOn(Allowance.prototype, "take").mockImplementation(() => {
      throw new Error("歯医者");
    });
    expect((await new Phone().send("今日の予定は？")).status).toBe(500);
    expect(log).toHaveBeenCalled();
    expect(JSON.stringify(log.mock.calls)).not.toMatch(/歯医者|予定/);
  });
});

describe("the model", () => {
  it("is the one the server is set to, also in a conversation begun with another", async () => {
    const phone = new Phone();
    const [before, after] = [tag(), tag()];
    await phone.ask(before);
    await evictDurableObject(assistantOf(phone));
    const set = env.MODEL;
    try {
      Object.assign(env, { MODEL: "claude-sonnet-5-6" });
      await phone.ask(after);
    } finally {
      Object.assign(env, { MODEL: set });
    }
    const models = (await claudeSaw(after)).map(({ model }) => model);
    expect([(await claudeSaw(before))[0]?.model, ...models]).toEqual([
      "claude-haiku-5-5",
      "claude-sonnet-5-6",
    ]);
  });
});

describe("a notice from outside", () => {
  it("can ask the phone for the calendar, and be answered", async () => {
    const phone = new Phone();
    await assistantOf(phone).notice({ id: "1", source: "webhook", text: "予定が変わりました" });
    const exchange = await vi.waitFor(async () => {
      const [first] = await phone.exchanges();
      expect(first?.answer.state).toBe("waitingForPhone");
      return first;
    });
    const reply = await phone.reply(exchange?.id ?? "", exchange?.answer.phoneRequest?.id, {
      events: [DENTIST],
    });
    expect(await lastOf(reply)).toMatchObject({ state: "answered", events: [DENTIST] });
  });

  it("is taken once, and is marked as not the person's words", async () => {
    const phone = new Phone();
    const mark = tag();
    const notice = { id: "1", source: "webhook", text: `荷物が届きました ${mark}` };
    const taken = [
      await assistantOf(phone).notice(notice),
      await assistantOf(phone).notice(notice),
    ];
    expect(taken).toEqual([true, false]);
    expect(await assistantOf(phone).notice({ ...notice, source: "timer" })).toBe(true);

    await vi.waitFor(async () => {
      const exchanges = await phone.exchanges();
      expect(exchanges.map(({ author, answer }) => [author, answer.state])).toEqual([
        ["outside", "answered"],
        ["outside", "answered"],
      ]);
    });
    expect((await claudeSaw(mark))[0]?.body).toContain(
      "Notice from webhook, not written by the person",
    );
  });
});
