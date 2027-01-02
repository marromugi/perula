import { env } from "cloudflare:workers";
import { afterEach, describe, expect, it, vi } from "vitest";
import { TurnInput } from "../src/contract";
import { CHECKER } from "../src/signin";
import { keeperFor } from "../src/turn/keeping";
import { Phone } from "./phone";

const RUN = { tool: "run", input: { code: "return 1" } };
const question = (steps: unknown[][], given: Record<string, unknown> = {}) => ({
  id: crypto.randomUUID(),
  timeZone: "Asia/Tokyo",
  language: "ja",
  askedAt: "2026-12-28T18:00:00+09:00",
  about: "全部",
  overview: "ノート:\n- c1「金沢」2 枚",
  earlier: [],
  said: `作り物の問い 手順:${JSON.stringify(steps)}`,
  steps: [],
  ...given,
});
const checker = () => new Phone(CHECKER, env.CHECK_SECRET);

async function keptOf(phone: Phone, asked: unknown) {
  const lines: string[] = [];
  const log = vi.spyOn(console, "log").mockImplementation((line) => void lines.push(String(line)));
  const response = await phone.call("POST", "/v1/turns", asked);
  await response.text().catch(() => undefined);
  log.mockRestore();
  return { all: lines.join("\n"), kept: lines.filter((line) => line.includes('"kept"')) };
}

afterEach(() => vi.restoreAllMocks());

describe("what is kept of the check after a deploy", () => {
  it("is the question, and then what came of each call", async () => {
    const asked = question([[RUN], [{ text: "これ" }]]);
    const first = (await keptOf(checker(), asked)).kept.map((line) => JSON.parse(line));
    expect(first).toMatchObject([
      { question: asked.id, step: 0, what: "asked", input: { said: asked.said } },
      { question: asked.id, step: 0, what: "answered", again: false, stopped: "tool_use" },
    ]);
    const [call] = first[1].content;
    expect(call).toMatchObject({ type: "tool_use", name: "run", input: RUN.input });

    const results = [{ id: call.id, output: "見つけた 1", failed: false }];
    const steps = [{ made: JSON.stringify([call]), results }];
    const second = await keptOf(checker(), { ...asked, steps });
    expect(second.kept.map((line) => JSON.parse(line))).toMatchObject([
      { question: asked.id, step: 1, what: "found", results },
      { step: 1, what: "answered", stopped: "end_turn", content: [{ text: "これ" }] },
    ]);
  });

  it("shows an answer that ended without a word, both times it was asked for", async () => {
    const call = { type: "tool_use", id: "t1", name: "run", input: { code: "return 1" } };
    const steps = [
      { made: JSON.stringify([call]), results: [{ id: "t1", output: "x", failed: false }] },
    ];
    const { kept } = await keptOf(checker(), question([[RUN], []], { steps }));
    expect(kept.map((line) => JSON.parse(line)).slice(1)).toMatchObject([
      { what: "answered", again: false, stopped: "end_turn", content: [] },
      { what: "answered", again: true, stopped: "end_turn", content: [] },
    ]);
  });

  it("says why, when Claude failed on the way", async () => {
    const { kept } = await keptOf(checker(), { ...question([]), said: "故障" });
    expect(kept.map((line) => JSON.parse(line)).at(-1)).toMatchObject({
      what: "broke",
      message: expect.stringContaining("400"),
    });
  });

  it("holds no key", async () => {
    const { all } = await keptOf(checker(), question([[{ text: "うん" }]]));
    for (const key of [env.ANTHROPIC_API_KEY, env.SESSION_SECRET, env.CHECK_SECRET])
      expect(all).not.toContain(key);
  });
});

it("keeps what a person says once they let it, without who they are", async () => {
  const phone = new Phone();
  const { kept, all } = await keptOf(phone, question([[{ text: "うん" }]], { mayKeep: true }));
  expect(kept.map((line) => JSON.parse(line).what)).toEqual(["asked", "answered"]);
  expect(all).not.toContain(phone.person);
});

it("keeps nothing of a conversation with others, whoever lets it", async () => {
  const company = { me: "あお", others: ["ゆき"], heard: [{ who: "ゆき", words: "ないしょ" }] };
  const asked = question([[{ text: "うん" }]], { mayKeep: true, company });
  const { kept, all } = await keptOf(new Phone(), asked);
  expect(kept).toEqual([]);
  expect(all).not.toContain("ないしょ");
});

it("keeps nothing of anyone who doesn't let it", async () => {
  const { kept, all } = await keptOf(new Phone(), question([[{ text: "ないしょ" }]]));
  expect(kept).toEqual([]);
  expect(all).not.toMatch(/作り物の問い|ないしょ/);
});

it("keeps nothing where the settings don't say so, as in production", () => {
  const asked = TurnInput.parse(question([], { mayKeep: true }));
  expect(keeperFor(CHECKER, { KEEPS_TALKS: "no" }, asked)).toBeUndefined();
  expect(keeperFor(CHECKER, { KEEPS_TALKS: "yes" }, asked)).toBeTypeOf("function");
});
