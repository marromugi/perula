import Anthropic from "@anthropic-ai/sdk";
import { momentIn } from "../clock";
import { type MadeStep, MOST_STEPS, type Turned, type TurnInput } from "../contract";
import { instructionsFor } from "./instructions";
import { TOOLS } from "./tools";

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
  const startedAt = Date.now();
  // What the library would log can hold the words.
  const claude = new Anthropic({ apiKey, timeout: 60_000, maxRetries: 1, logLevel: "off" });
  const isLast = input.steps.length >= MOST_STEPS;
  const stream = claude.messages.stream(
    {
      model,
      max_tokens: 8000,
      system: instructionsFor(input.language, input.voice),
      thinking: { type: "adaptive" },
      output_config: { effort: "medium" },
      cache_control: { type: "ephemeral" },
      tools: TOOLS,
      ...(isLast && { tool_choice: { type: "none" } }),
      messages: messagesOf(input),
    },
    { signal },
  );
  for await (const event of stream) {
    if (event.type === "content_block_delta" && event.delta.type === "text_delta")
      yield { type: "words", words: event.delta.text };
  }
  const { content, usage, stop_reason: stopped, model: answered } = await stream.finalMessage();
  const made = content.flatMap(kept);
  const calls = made.filter((block) => block.type === "tool_use");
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
    }),
  );
  const isWhole =
    stopped === "tool_use" ? calls.length > 0 : stopped === "end_turn" && made.some(isSaid);
  if (!isWhole) return;
  for (const { id, name, input: given } of calls) {
    if (name === "run" || name === "show")
      yield { type: "call", id, name, input: JSON.stringify(given) };
  }
  yield { type: "end", made: JSON.stringify(made) };
}

const isSaid = (block: MadeStep[number]) => block.type === "text" && block.text.trim() !== "";

/** Only what Claude takes back. */
function kept(block: Anthropic.ContentBlock): MadeStep {
  if (block.type === "text") return block.text === "" ? [] : [{ type: "text", text: block.text }];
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
  const place = [
    `いまは ${now}。`,
    `本人が話し始めた所: ${input.about}`,
    input.overview,
    ...(earlier ? [`これまでの会話:\n${earlier}`] : []),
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
