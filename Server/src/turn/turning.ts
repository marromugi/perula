import Anthropic from "@anthropic-ai/sdk";
import { momentIn } from "../clock";
import { type MadeStep, MOST_CALLS, MOST_STEPS, type Turned, type TurnInput } from "../contract";
import { instructionsFor } from "./instructions";
import { doingIn } from "./doing";
import { type Keep, legible } from "./keeping";
import { shown } from "./templates";
import { toolsFor } from "./tools";
import { isOnTheWeb, onTheWeb, pagesOf, type Web, webDoing, webTools } from "./web";

/** What the iPhone shows by itself once the answer is whole, so that nothing needs to be said of it. */
const CHANGING =
  /\bperula\s*\.\s*(?:change|add|write|lay|dress|remove|remember|forget|addMemo|changeMemo)\s*\(/;
type Step = TurnInput["steps"][number];
/** Whether the step changed anything, and all of it went well. */
function hasChanged(step: Step | undefined): boolean {
  return (
    step !== undefined &&
    step.results.every(({ failed }) => !failed) &&
    step.made.some(
      (block) =>
        block.type === "tool_use" &&
        block.name === "run" &&
        CHANGING.test(String(block.input["code"])),
    )
  );
}

/** Said right after a change, as the rule alone, far above, is forgotten by the time of the answer. */
const SHOWN =
  "アプリからの知らせ: 変えたこと、覚えたこと、忘れたことは、答えの後に iPhone が本人に見せる。「入れたよ」「移すね」「覚えたよ」「外れている」のように、何をどうしたか、前はどうだったかは書かず、show でも見せない。頼まれたことがこれで全部で、ほかに伝えることも無ければ、何も書かずに終わる。まだ残っていれば続ける。";

/** Now and then Claude stops without a word once it saw what its calls came to, as if all were said. */
const SILENT =
  "まだ何も答えていない。ここまでで分かったことと、これからすることを、本人に言葉で答える。";

/** How often Claude may go to the web within a step, and how long what it made may get before it has to answer. */
const MOST_ROUNDS = 6;
const LONGEST_MADE = 50_000;

type Call = Extract<MadeStep[number], { type: "tool_use" }>;
type Result = Extract<MadeStep[number], { type: "web_results" }>["results"][number];
/** `silent` when Claude was done and had said nothing. */
type Asked = { made: MadeStep; calls: Call[] } | "silent" | "broken";

/**
 * One step of an answer. The iPhone holds what came before, and sends it along as it was: Claude's thinking is only good
 * after the very words it came from. What Claude looks up on the web is found here, and goes along with what it made.
 */
export async function* turn(
  input: TurnInput,
  model: string,
  apiKey: string,
  web: Web,
  signal?: AbortSignal,
  keep?: Keep,
): AsyncGenerator<Turned> {
  const { steps, ...question } = input;
  const before = steps.at(-1);
  keep?.(before ? { what: "found", results: before.results } : { what: "asked", input: question });
  try {
    yield* answer(input, model, apiKey, web, signal, keep);
  } catch (error) {
    const { name, message } = error instanceof Error ? error : new Error(String(error));
    keep?.({ what: "broke", error: name, message });
    throw error;
  }
}

async function* answer(
  input: TurnInput,
  model: string,
  apiKey: string,
  web: Web,
  signal?: AbortSignal,
  keep?: Keep,
): AsyncGenerator<Turned> {
  const done: MadeStep = [];
  for (let round = 0; ; round++) {
    const hasToAnswer = round >= MOST_ROUNDS || JSON.stringify(done).length > LONGEST_MADE;
    let asked = yield* ask(input, done, web, hasToAnswer, model, apiKey, signal, keep);
    if (asked === "silent" && input.steps.length + done.length > 0)
      asked = yield* ask(input, done, web, true, model, apiKey, signal, keep, true);
    if (asked === "silent" || asked === "broken") return;
    done.push(...asked.made);
    const onWeb = asked.calls.filter(isOnTheWeb);
    const isOpen = pagesOf(input, done);
    const onPhone: Call[] = [];
    const wrong: Result[] = [];
    for (const call of asked.calls.filter((one) => !isOnTheWeb(one))) {
      const ready = call.name === "show" ? shown(call.input, input.language, isOpen) : call;
      if ("wrong" in ready)
        wrong.push({ id: call.id, output: `誤り: ${ready.wrong}`, failed: true });
      else onPhone.push({ ...call, input: ready.input });
    }
    if (onWeb.length > 0) {
      const found = await onTheWeb(onWeb, input, done, web, signal);
      keep?.({ what: "found", results: found.results });
      done.push(found);
    }
    if (wrong.length > 0) {
      keep?.({ what: "found", results: wrong });
      done.push({ type: "web_results", results: wrong });
    }
    if (onWeb.length + wrong.length > 0 && onPhone.length === 0) continue;
    yield* onPhone.flatMap(phoneCall);
    yield { type: "end", made: JSON.stringify(done) };
    return;
  }
}

/** `done` is what was made in this step so far. `again` is for asking Claude for its answer after it said nothing. */
async function* ask(
  input: TurnInput,
  done: MadeStep,
  web: Web,
  hasToAnswer: boolean,
  model: string,
  apiKey: string,
  signal?: AbortSignal,
  keep?: Keep,
  again = false,
): AsyncGenerator<Turned, Asked> {
  const startedAt = Date.now();
  // What the library would log can hold the words.
  const claude = new Anthropic({ apiKey, timeout: 60_000, maxRetries: 1, logLevel: "off" });
  const isLast = hasToAnswer || input.steps.length >= MOST_STEPS;
  const messages = messagesOf(input, done);
  if (again) messages.push({ role: "user", content: SILENT });
  const stream = claude.beta.messages.stream(
    {
      model,
      max_tokens: 8000,
      system: instructionsFor(
        input.language,
        input.voice,
        input.company !== undefined,
        input.hasMemos,
        input.hasTallies,
        input.keepsForms,
        input.drawsStyles,
      ),
      // While a new server takes over, the two may answer steps of one question, and where their instructions differ,
      // neither can go on from the other's thinking.
      thinking: { type: "adaptive", block_binding: { prefix_mismatch_behavior: "drop_block" } },
      betas: ["thinking-binding-controls-2026-08-01"],
      output_config: { effort: "medium" },
      cache_control: { type: "ephemeral" },
      tools: [...toolsFor(input.drawsFound, input.keepsForms), ...webTools(web)],
      ...(isLast && { tool_choice: { type: "none" } }),
      messages,
    },
    { signal },
  );
  // What has come of the call that is being written, until it has told what it does.
  let writing: { input: string; only: ReturnType<typeof webDoing> } | undefined;
  for await (const event of stream) {
    if (event.type === "content_block_start") {
      const { content_block: block } = event;
      const only = block.type === "tool_use" ? webDoing(block) : undefined;
      writing =
        only || (block.type === "tool_use" && block.name === "run")
          ? { input: "", only }
          : undefined;
      if (input.hearsDoing && block.type === "tool_use" && block.name === "show")
        yield { type: "doing", kind: "lay" };
    }
    if (event.type !== "content_block_delta") continue;
    if (event.delta.type === "text_delta") yield { type: "words", words: event.delta.text };
    if (event.delta.type === "input_json_delta" && writing !== undefined && input.hearsDoing) {
      writing.input += event.delta.partial_json;
      const doing = doingIn(writing.input, writing.only);
      if (doing) {
        writing = undefined;
        yield { type: "doing", ...doing };
      }
    }
  }
  const {
    content,
    usage,
    stop_reason: stopped,
    model: answered,
    input_transformations: transformed,
  } = await stream.finalMessage();
  keep?.({ what: "answered", again, stopped, content: legible(content) });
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
      again,
      dropped: transformed?.filter(({ type }) => type === "thinking_dropped").length ?? 0,
    }),
  );
  const isKnown = (call: Call) => isOnTheWeb(call) || phoneCall(call).length > 0;
  const isWhole =
    stopped === "tool_use"
      ? calls.length > 0 && calls.every(isKnown) && calls.length <= MOST_CALLS
      : stopped === "end_turn" && calls.length === 0 && made.some(({ type }) => type === "text");
  const isSilent =
    stopped === "end_turn" && !made.some(({ type }) => type === "text" || type === "tool_use");
  // What was looked up since the change is still to be told.
  const needsNoWords = isSilent && done.length === 0 && hasChanged(input.steps.at(-1));
  if (isWhole || needsNoWords) return { made, calls };
  return isSilent ? "silent" : "broken";
}

/** Nothing for a tool that the iPhone doesn't have. */
function phoneCall({ id, name, input }: Call) {
  if (name !== "run" && name !== "show") return [];
  return [{ type: "call", id, name, input: JSON.stringify(input) } as const];
}

/** Only what Claude takes back. */
function kept(block: Anthropic.Beta.BetaContentBlock): MadeStep {
  if (block.type === "text")
    return block.text.trim() === "" ? [] : [{ type: "text", text: block.text }];
  if (block.type === "thinking")
    return [{ type: "thinking", thinking: block.thinking, signature: block.signature }];
  if (block.type === "redacted_thinking") return [{ type: "redacted_thinking", data: block.data }];
  if (block.type !== "tool_use") return [];
  const { id, name, input } = block;
  return [{ type: "tool_use", id, name, input: input as Record<string, unknown> }];
}

function messagesOf(input: TurnInput, done: MadeStep): Anthropic.Beta.BetaMessageParam[] {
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
    ...input.steps.flatMap((step) =>
      madeAndFound(step.made, step.results, hasChanged(step) ? SHOWN : undefined),
    ),
    ...madeAndFound(done),
  ];
}

/**
 * Claude's own words and what came of its calls take turns. All that came of one turn's calls goes back at once, and
 * `note` after the last of it.
 */
function madeAndFound(
  made: MadeStep,
  onPhone: Result[] = [],
  note?: string,
): Anthropic.Beta.BetaMessageParam[] {
  const turns: { own: Anthropic.Beta.BetaContentBlockParam[]; found: Result[] }[] = [];
  for (const block of made) {
    const last = turns.at(-1);
    if (block.type === "web_results") last?.found.push(...block.results);
    else if (last?.found.length === 0) last.own.push(block);
    else turns.push({ own: [block], found: [] });
  }
  turns.at(-1)?.found.push(...onPhone);
  return turns.flatMap(({ own, found }, index): Anthropic.Beta.BetaMessageParam[] => [
    { role: "assistant", content: own },
    {
      role: "user",
      content: [
        ...found.map(({ id, output, failed }) => ({
          type: "tool_result" as const,
          tool_use_id: id,
          content: output,
          is_error: failed,
        })),
        ...(note !== undefined && index === turns.length - 1
          ? [{ type: "text" as const, text: note }]
          : []),
      ],
    },
  ]);
}
