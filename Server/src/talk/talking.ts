import Anthropic from "@anthropic-ai/sdk";
import { momentIn } from "../clock";
import type { TalkInput, Told } from "../contract";
import { ask, Unfinished } from "../reader";
import { faultsIn } from "../screen/faults";
import { draw } from "./express";
import { instructionsFor } from "./instructions";
import { checkTool } from "./making";
import { Unreadable } from "./syntax";

const TAGS = [
  { kind: "piece", open: "<a2ui>", close: "</a2ui>" },
  { kind: "tool", open: "<tool>", close: "</tool>" },
] as const;

export async function* talk(
  input: TalkInput,
  model: string,
  apiKey: string,
  signal?: AbortSignal,
): AsyncGenerator<Told> {
  const startedAt = Date.now();
  const now = momentIn(input.timeZone, new Date());
  const things = input.things.map((thing) => JSON.stringify(thing)).join("\n") || "(nothing)";
  const place = `Now it is ${now}.\nThe person opened the chat from: ${input.about}\nWhat is there:\n${things}`;
  // Told as a record. As turns of its own, which hold no thinking, they have Claude skip it too and think in the answer.
  const earlier = input.earlier
    .map(({ said, answer }) => JSON.stringify({ person: said, you: answer }))
    .join("\n");
  const chat = earlier ? `${place}\n\nThe chat so far:\n${earlier}` : place;
  const before = input.pressed
    ? `${chat}\n\nAfter their presses the state of your last tool stands at: ${input.pressed}`
    : chat;
  const language = input.language === "ja" ? "Japanese" : "English, amounts of yen too";
  const messages: Anthropic.MessageParam[] = [
    {
      role: "user",
      content: `${before}\n\nTheir next message follows. Every word of the answer is in ${language}, except the names of things and groups, which stay as they are written.`,
    },
    { role: "user", content: input.said },
  ];
  // What the library would log can hold the words.
  const claude = new Anthropic({ apiKey, timeout: 60_000, maxRetries: 1, logLevel: "off" });
  const instructions = instructionsFor(input.language, input.voice, input.canPress);
  const stream = claude.messages.stream(
    { model, max_tokens: 6000, system: instructions, output_config: { effort: "low" }, messages },
    { signal },
  );
  const mend = async (answered: string, faults: string[]) => {
    try {
      return await ask({
        event: "tool_mended",
        model,
        apiKey,
        instructions,
        messages: [
          ...messages,
          { role: "assistant", content: answered },
          {
            role: "user",
            content: `The app can't use this tool. Mend only these, and send the whole JSON object of the tool again, without its tags and without any other words:\n${faults.join("\n")}`,
          },
        ],
        maxTokens: 6000,
        output: { effort: "low" },
        // Nothing is sent meanwhile, and the iPhone gives up on the whole answer after a minute of that.
        signal: AbortSignal.any([...(signal ? [signal] : []), AbortSignal.timeout(25_000)]),
        maxRetries: 0,
      });
    } catch (error) {
      // The words can still be shown without it.
      if (error instanceof Unfinished || error instanceof Anthropic.APIError) return undefined;
      throw error;
    }
  };
  const answer = new Answer(input, now, mend);
  for await (const event of stream) {
    if (event.type === "content_block_delta" && event.delta.type === "text_delta")
      yield* answer.take(event.delta.text);
  }
  const { usage, stop_reason: stopped, model: answered } = await stream.finalMessage();
  yield* answer.finish(stopped === "end_turn");
  const { input_tokens: read, output_tokens: output } = usage;
  console.log(
    JSON.stringify({
      event: "talked",
      ms: Date.now() - startedAt,
      model: answered,
      input: read,
      output,
      stopped,
      lost: answer.lost,
    }),
  );
}

type Mend = (answered: string, faults: string[]) => Promise<string | undefined>;

/** Parts Claude's answer, as it comes in, into words, pieces of UI, and tools. */
class Answer {
  lost = 0;
  private whole = "";
  private rest = "";
  private drawing: (typeof TAGS)[number] | undefined;
  /** What the answer has, or tried to have. One with a screen to press has nothing else drawn. */
  private has: "piece" | "tool" | undefined;

  constructor(
    private readonly input: TalkInput,
    private readonly now: string,
    private readonly mend: Mend,
  ) {}

  async *take(text: string): AsyncGenerator<Told> {
    this.rest += text;
    for (;;) {
      if (this.drawing) {
        const { kind, open, close } = this.drawing;
        const at = this.rest.indexOf(close);
        if (at < 0) return;
        const source = this.rest.slice(0, at);
        this.rest = this.rest.slice(at + close.length);
        this.drawing = undefined;
        if (kind === "piece") {
          this.whole += open + source + close;
          yield this.piece(source);
        } else yield await this.tool(source, open, close);
        continue;
      }
      const next = TAGS.map((tag) => ({ tag, at: this.rest.indexOf(tag.open) }))
        .filter(({ at }) => at >= 0)
        .toSorted((one, other) => one.at - other.at)[0];
      if (!next) break;
      const before = this.rest.slice(0, next.at);
      this.rest = this.rest.slice(next.at + next.tag.open.length);
      this.whole += before;
      if (before.trim()) yield { type: "words", words: before };
      yield { type: "drawing" };
      this.drawing = next.tag;
    }
    const held = heldFrom(this.rest);
    const words = this.rest.slice(0, held);
    this.rest = this.rest.slice(held);
    this.whole += words;
    if (words) yield { type: "words", words };
  }

  *finish(isWhole: boolean): Generator<Told> {
    if (this.drawing) yield this.lose();
    else if (this.rest) yield { type: "words", words: this.rest };
    const whole = this.whole + (this.drawing?.open ?? "") + this.rest;
    if (isWhole && whole.trim()) yield { type: "end", answer: whole };
  }

  private piece(source: string): Told {
    if (this.has === "tool") return this.lose();
    this.has = "piece";
    try {
      const drawn = draw(source);
      if (faultsIn(drawn, this.input, this.now).broken.length > 0) return this.lose();
      return { type: "piece", ...drawn, buttons: drawn.buttons.slice(0, 2) };
    } catch (error) {
      if (error instanceof Unreadable) return this.lose();
      throw error;
    }
  }

  /** Claude gets one chance to mend it. What is told again next time is the one that works. */
  private async tool(source: string, open: string, close: string): Promise<Told> {
    const before = this.whole;
    this.whole += open + source + close;
    if (!this.input.canPress || this.has) return this.lose();
    this.has = "tool";
    const first = checkTool(source, this.input, this.now);
    if ("tool" in first) return { type: "tool", ...first.tool };
    const mended = await this.mend(this.whole, first.faults);
    if (mended === undefined) return this.lose();
    const second = checkTool(mended, this.input, this.now);
    if (!("tool" in second)) return this.lose();
    this.whole = before + open + mended + close;
    return { type: "tool", ...second.tool };
  }

  private lose(): Told {
    this.lost += 1;
    return { type: "lost" };
  }
}

/** From where the words may still turn into a reference, a piece, or a tool. */
function heldFrom(words: string): number {
  const reference = /\{(?:#[^{}]{0,80})?$/u.exec(words)?.index ?? words.length;
  const at = words.lastIndexOf("<");
  const isTag = at >= 0 && TAGS.some(({ open }) => open.startsWith(words.slice(at)));
  return Math.min(reference, isTag ? at : words.length);
}
