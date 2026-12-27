import { afterEach, describe, expect, it, vi } from "vitest";
import { Told } from "../src/contract";
import { claudeSaw, eventsIn, Phone } from "./phone";
import { button, DATA, HALL, plain, tool } from "./tools";

const tagged = (made: unknown) => `<tool>${plain(made)}</tool>`;
const shown = ({ data, ...made }: ReturnType<typeof tool>) => ({
  type: "tool",
  made: JSON.stringify(made),
  data: JSON.stringify(data),
});

/** The steps the iPhone gets when Claude answers this, and what Claude was asked. */
async function told(answer: string, given: object = {}, mended?: string) {
  const mark = crypto.randomUUID();
  const response = await new Phone().call("POST", "/v1/talks", {
    timeZone: "Asia/Tokyo",
    language: "ja",
    about: "箱根",
    things: [HALL],
    earlier: [],
    canPress: true,
    said: `${mark} 6万円に収めたい 返事:${answer}${mended === undefined ? "" : `直し:${mended}`}`,
    ...given,
  });
  const steps = await eventsIn(Told, response);
  return {
    steps: steps.reduce<Told[]>((all, step) => {
      const last = all.at(-1);
      return step.type === "words" && last?.type === "words"
        ? [...all.slice(0, -1), { type: "words", words: last.words + step.words }]
        : [...all, step];
    }, []),
    saw: await claudeSaw(mark),
  };
}
const lost = (answer: string): Told[] => [
  { type: "words", words: "まえ" },
  { type: "drawing" },
  { type: "lost" },
  { type: "words", words: "あと" },
  { type: "end", answer },
];

afterEach(() => vi.restoreAllMocks());

describe("a tool among the words of a talk", () => {
  it("comes in its place, as the iPhone's engine reads it", async () => {
    const answer = `まえ${tagged(tool())}あと`;
    const { steps, saw } = await told(answer);
    expect(steps).toEqual([
      { type: "words", words: "まえ" },
      { type: "drawing" },
      shown(tool()),
      { type: "words", words: "あと" },
      { type: "end", answer },
    ]);
    expect(saw).toHaveLength(1);
  });

  it("is told of only to an app that can show one, and never sent to another", async () => {
    const answer = `まえ${tagged(tool())}あと`;
    const { steps, saw } = await told(answer, { canPress: undefined });
    expect(steps).toEqual(lost(answer));
    expect(saw).toHaveLength(1);
    expect(saw[0]?.body).not.toContain("<tool>\\n{");
    expect((await told("うん")).saw[0]?.body).toContain("<tool>\\n{");
  });

  it("is mended once, and the one that works is what Claude is given again", async () => {
    const broken = tool({ view: { t: "text", text: "{nothing}" } });
    const { steps, saw } = await told(`まえ${tagged(broken)}あと`, {}, `はい。${plain(tool())}`);
    expect(steps).toEqual([
      { type: "words", words: "まえ" },
      { type: "drawing" },
      shown(tool()),
      { type: "words", words: "あと" },
      { type: "end", answer: `まえ${tagged(`はい。${plain(tool())}`)}あと` },
    ]);
    expect(saw).toHaveLength(2);
    expect(saw[1]?.body).toContain("nothing is called nothing");
  });

  it.each<[string, unknown]>([
    ["what is no JSON", "{oops"],
    ["no view", { data: {} }],
    ["words of its own", { ...tool(), say: "見出し" }],
    ["two rows with one id", tool({ data: { ...DATA, kinds: [DATA.kinds[0], DATA.kinds[0]] } })],
    ["a table that isn't there", tool({ data: { limit: 60000 } })],
    [
      "a button that saves",
      tool({ view: button({ save: "split", what: "x", parts: "x" }), state: {} }),
    ],
    ["people without names", tool({ data: { ...DATA, people: [{ id: "me", name: 3 }] } })],
    ["a name every object has", { data: {}, view: { t: "text", text: { toString: 1 } } }],
    ["a button that does nothing", tool({ view: button({}), state: {} })],
  ])("is left out, with the words around it kept, for %s", async (_, made) => {
    const answer = `まえ${tagged(made)}あと`;
    const { steps, saw } = await told(answer, {}, plain(made));
    expect(steps).toEqual(lost(answer));
    expect(saw).toHaveLength(2);
  });

  it.each(["直せない", "途切れる", "断る", "半分で終わる", "切れる"])(
    "is left out when Claude can't mend it: %s",
    async (how) => {
      vi.spyOn(console, "error").mockImplementation(() => {});
      const { steps, saw } = await told(`まえ${tagged("{oops")}あと`, {}, `${how}{}`);
      expect(steps).toEqual(lost(`まえ${tagged("{oops")}あと`));
      expect(saw.length).toBeGreaterThan(1);
    },
  );

  it.each([
    ["two", tagged(tool()).repeat(2), ["tool", "lost"], 1],
    ["many that are broken", "<tool>{</tool>".repeat(12), Array<string>(12).fill("lost"), 2],
    ["one after a piece", `<a2ui>Line()</a2ui>${tagged(tool())}`, ["piece", "lost"], 1],
    ["one before a piece", `${tagged(tool())}<a2ui>Line()</a2ui>`, ["tool", "lost"], 1],
  ])("is the only thing drawn, and mended once at most: %s", async (_, answer, kinds, asked) => {
    const { steps, saw } = await told(answer, {}, "{");
    expect(steps.map(({ type }) => type)).toEqual([
      ...kinds.flatMap((kind) => ["drawing", kind]),
      "end",
    ]);
    expect(saw).toHaveLength(asked);
  });

  it("is not asked for again when it could not be mended, since the iPhone waits only so long", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const { steps, saw } = await told(`まえ${tagged("{oops")}あと`, {}, "混んで直せない{}");
    expect(steps).toEqual(lost(`まえ${tagged("{oops")}あと`));
    expect(saw).toHaveLength(2);
  });

  it("has no end when the answer stops within it, and never sends half a tag", async () => {
    const { steps } = await told("あふれる<tool>{");
    expect(steps).toEqual([
      { type: "words", words: "あふれる" },
      { type: "drawing" },
      { type: "lost" },
    ]);
    expect((await told("あ<too")).steps).toEqual([
      { type: "words", words: "あ<too" },
      { type: "end", answer: "あ<too" },
    ]);
  });

  it("starts again from where the presses left it", async () => {
    const pressed = '{"yen":{"inn":41000}}';
    const { steps, saw } = await told(tagged(tool({ data: { ...DATA, limit: 41000 } })), {
      pressed,
    });
    expect(steps[1]?.type).toBe("tool");
    expect(saw[0]?.body).toContain(
      `your last tool stands at: ${JSON.stringify(pressed).slice(1, -1)}`,
    );
    expect((await told("うん")).saw[0]?.body).not.toContain("your last tool stands at");
  });

  it("is given up when the mended one does not come to its end", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const soon = AbortSignal.timeout.bind(AbortSignal, 700);
    const after = vi.spyOn(AbortSignal, "timeout").mockImplementation(soon);
    const answer = `まえ${tagged("{oops")}あと`;
    expect((await told(answer, {}, "待たせる{}")).steps).toEqual(lost(answer));
    expect(after).toHaveBeenCalledWith(25_000);
  });

  it("logs that it was mended, and nothing of what it holds", async () => {
    const lines: unknown[] = [];
    for (const level of ["log", "info", "warn", "error", "debug"] as const)
      vi.spyOn(console, level).mockImplementation((...line) => void lines.push(...line));
    await told(tagged("{ひみつ"), { pressed: "ないしょ" }, plain(tool()));
    const logged = lines.map(String).join("\n");
    expect(logged).toMatch(/"event":"tool_mended"/);
    expect(logged).toMatch(/"event":"talked".*"lost":0/);
    expect(logged).not.toMatch(/ひみつ|ないしょ|宿|箱根/);
  });
});
