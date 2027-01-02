import Anthropic from "@anthropic-ai/sdk";
import { momentIn } from "../clock";
import { type MadeStep, MOST_CALLS, MOST_STEPS, type Turned, type TurnInput } from "../contract";
import { instructionsFor } from "./instructions";
import { doingIn } from "./doing";
import { TOOLS } from "./tools";

/** What the iPhone shows by itself once the answer is whole, so that nothing needs to be said of it. */
const CHANGING =
  /\bperula\s*\.\s*(?:change|add|write|lay|remove|remember|forget|addMemo|changeMemo)\s*\(/;
/** Whether the last thing done was a change, and it went well. */
function hasChanged({ steps }: TurnInput): boolean {
  const last = steps.at(-1);
  return (
    last !== undefined &&
    last.results.every(({ failed }) => !failed) &&
    last.made.some(
      (block) =>
        block.type === "tool_use" &&
        block.name === "run" &&
        CHANGING.test(String(block.input["code"])),
    )
  );
}

/** Now and then Claude stops without a word once it saw what its calls came to, as if all were said. */
const SILENT =
  "まだ何も答えていない。ここまでで分かったことと、これからすることを、本人に言葉で答える。";

/**
 * One step of an answer. The iPhone holds what came before, and sends it along as it was: Claude's thinking is only good
 * after the very words it came from.
 */
export async function* turn(
  input: TurnInput,
  model: string,
  apiKey: string,
  signal?: AbortSignal,
): AsyncGenerator<Turned> {
  const wasSilent = yield* ask(input, model, apiKey, signal);
  if (wasSilent && input.steps.length > 0) yield* ask(input, model, apiKey, signal, true);
}

/** Tells whether Claude was done and had said nothing. `again` is for asking it for its answer after that. */
async function* ask(
  input: TurnInput,
  model: string,
  apiKey: string,
  signal?: AbortSignal,
  again = false,
): AsyncGenerator<Turned, boolean> {
  const startedAt = Date.now();
  // What the library would log can hold the words.
  const claude = new Anthropic({ apiKey, timeout: 60_000, maxRetries: 1, logLevel: "off" });
  const isLast = again || input.steps.length >= MOST_STEPS;
  const messages = messagesOf(input);
  if (again) messages.push({ role: "user", content: SILENT });
  const stream = claude.messages.stream(
    {
      model,
      max_tokens: 8000,
      system: instructionsFor(
        input.language,
        input.voice,
        input.company !== undefined,
        input.hasMemos,
        input.hasTallies,
      ),
      thinking: { type: "adaptive" },
      output_config: { effort: "medium" },
      cache_control: { type: "ephemeral" },
      tools: TOOLS,
      ...(isLast && { tool_choice: { type: "none" } }),
      messages,
    },
    { signal },
  );
  // What has come of the call that is being written, until it has told what it does.
  let writing: string | undefined;
  for await (const event of stream) {
    if (event.type === "content_block_start") {
      const { content_block: block } = event;
      writing = block.type === "tool_use" && block.name === "run" ? "" : undefined;
      if (input.hearsDoing && block.type === "tool_use" && block.name === "show")
        yield { type: "doing", kind: "lay" };
    }
    if (event.type !== "content_block_delta") continue;
    if (event.delta.type === "text_delta") yield { type: "words", words: event.delta.text };
    if (event.delta.type === "input_json_delta" && writing !== undefined && input.hearsDoing) {
      writing += event.delta.partial_json;
      const doing = doingIn(writing);
      if (doing) {
        writing = undefined;
        yield { type: "doing", ...doing };
      }
    }
  }
  const { content, usage, stop_reason: stopped, model: answered } = await stream.finalMessage();
  const made = content.flatMap(kept);
  const calls = made.flatMap((block) => (block.type === "tool_use" ? [toolCall(block)] : []));
  console.log(
    JSON.stringify({
      event: "turned",
      ms: Date.now() - startedAt,
      model: answered,
      step: input.steps.length,
      input: usage.input_tokens,
      cached: usage.cache_read_input_tokens ?? 0,
      output: usage.output_tokens,
      calls: calls.length,
      stopped,
      again,
    }),
  );
  const known = calls.filter((call) => call !== undefined);
  const isWhole =
    stopped === "tool_use"
      ? known.length > 0 && known.length === calls.length && calls.length <= MOST_CALLS
      : stopped === "end_turn" && calls.length === 0 && made.some(({ type }) => type === "text");
  const isSilent =
    stopped === "end_turn" && !made.some(({ type }) => type === "text" || type === "tool_use");
  if (!isWhole && !(isSilent && hasChanged(input))) return isSilent;
  yield* known;
  yield { type: "end", made: JSON.stringify(made) };
  return false;
}

/** Nothing for a tool that the iPhone doesn't have. */
function toolCall({ id, name, input }: Extract<MadeStep[number], { type: "tool_use" }>) {
  if (name !== "run" && name !== "show") return undefined;
  return { type: "call", id, name, input: JSON.stringify(input) } as const;
}

/** Only what Claude takes back. */
function kept(block: Anthropic.ContentBlock): MadeStep {
  if (block.type === "text")
    return block.text.trim() === "" ? [] : [{ type: "text", text: block.text }];
  if (block.type === "thinking")
    return [{ type: "thinking", thinking: block.thinking, signature: block.signature }];
  if (block.type === "redacted_thinking") return [{ type: "redacted_thinking", data: block.data }];
  if (block.type !== "tool_use") return [];
  const { id, name, input } = block;
  return [{ type: "tool_use", id, name, input: input as Record<string, unknown> }];
}

function messagesOf(input: TurnInput): Anthropic.MessageParam[] {
  const now = momentIn(input.timeZone, new Date(input.askedAt));
  // Told as a record, since the thinking behind it is gone.
  const earlier = input.earlier
    .map(({ said, answer }) => JSON.stringify({ 本人: said, あなた: answer }))
    .join("\n");
  // Names and words are the people's own, so they are told as records as well.
  const { name, company } = input;
  const heard = company?.heard
    .map(({ who, words }) => JSON.stringify({ だれ: who ?? "あなた", 言葉: words }))
    .join("\n");
  const place = [
    `いまは ${now}。`,
    ...(name ? [`本人が付けた、あなたの名前: ${JSON.stringify(name)}`] : []),
    ...(company
      ? [`この会話にいる人: ${JSON.stringify({ 本人: company.me, ほかの人: company.others })}`]
      : []),
    `本人が話し始めた所: ${input.about}`,
    input.overview,
    ...(earlier ? [`これまでの会話:\n${earlier}`] : []),
    ...(heard ? [`これまでの会話:\n${heard}`] : []),
    "次が、本人のいまの言葉。",
  ].join("\n\n");
  return [
    {
      role: "user",
      content: [
        { type: "text", text: place },
        { type: "text", text: input.said },
      ],
    },
    ...input.steps.flatMap(({ made, results }): Anthropic.MessageParam[] => [
      { role: "assistant", content: made },
      {
        role: "user",
        content: results.map(({ id, output, failed }) => ({
          type: "tool_result",
          tool_use_id: id,
          content: output,
          is_error: failed,
        })),
      },
    ]),
  ];
}
