import Anthropic from "@anthropic-ai/sdk";
import { zodOutputFormat } from "@anthropic-ai/sdk/helpers/zod";
import type { z } from "zod";

/** What is kept of a question to Claude in the server's log. Nothing here may say what was asked, or for whom. */
type AskedLine = {
  event: string;
  ms: number;
  model: string;
  input: number;
  output: number;
  stopped: string | null;
  /** How many searches were paid for. */
  searches?: number;
};

type Asked = {
  event: string;
  model: string;
  apiKey: string;
  instructions: string;
  messages: Anthropic.MessageParam[];
  maxTokens: number;
  output: Anthropic.OutputConfig;
  /** Stops the question when nobody waits for the answer any more. */
  signal?: AbortSignal | undefined;
  maxRetries?: number;
  timeout?: number;
  tools?: Anthropic.ToolUnion[];
};

/** Claude stopped before the end, or would not answer. */
export class Unfinished extends Error {
  override name = "Unfinished";
}

/** Asks Claude once, and logs how much it took. */
async function answerTo({
  event,
  model,
  apiKey,
  instructions,
  messages,
  maxTokens,
  output,
  signal,
  maxRetries = 1,
  timeout = 30_000,
  tools,
}: Asked): Promise<Anthropic.Message> {
  const startedAt = Date.now();
  // Not parse(): that throws on an answer that was cut off, before what it cost can be logged.
  const response = await new Anthropic({ apiKey, timeout, maxRetries }).messages
    .create(
      {
        model,
        max_tokens: maxTokens,
        system: instructions,
        output_config: output,
        messages,
        ...(tools && { tools }),
      },
      { signal },
    )
    .catch((error: unknown) => {
      // Once an answer has begun, the SDK passes on whatever broke it off: a lost connection, a limit, half a JSON.
      throw error instanceof Anthropic.APIError
        ? error
        : new Unfinished("Claude's answer broke off", { cause: error });
    });
  const line: AskedLine = {
    event,
    ms: Date.now() - startedAt,
    model: response.model,
    input: response.usage.input_tokens,
    output: response.usage.output_tokens,
    stopped: response.stop_reason,
    ...(tools && { searches: response.usage.server_tool_use?.web_search_requests ?? 0 }),
  };
  console.log(JSON.stringify(line));
  return response;
}

const wordsIn = ({ content }: Anthropic.Message) =>
  content.flatMap((block) => (block.type === "text" ? [block.text] : []));

/** Asks Claude once, logs how much it took, and gives back the words. */
export async function ask(asked: Asked): Promise<string> {
  const response = await answerTo(asked);
  if (response.stop_reason !== "end_turn") throw new Unfinished("Claude did not finish");
  return wordsIn(response).join("");
}

/** A page Claude was shown, by its address. */
export type Found = Map<string, { title: string; url: string }>;
const MOST_PAUSES = 2;

/** Lets Claude search the web first. Only the pages found tell where something is from: Claude's own word isn't enough. */
export async function askTheWeb(
  asked: Omit<Asked, "tools" | "output"> & {
    searches: number;
    country?: string | undefined;
    answer: z.ZodType;
  },
): Promise<{ words: string; found: Found }> {
  const { searches, country, answer, ...question } = asked;
  const messages = [...asked.messages];
  const found: Found = new Map();
  for (let pauses = 0; ; pauses++) {
    const response = await answerTo({
      ...question,
      messages,
      output: { effort: "low", format: zodOutputFormat(answer) },
      tools: [
        {
          type: "web_search_20260318",
          name: "web_search",
          max_uses: searches,
          allowed_callers: ["direct"],
          ...(country && { user_location: { type: "approximate" as const, country } }),
        },
      ],
    });
    for (const block of response.content)
      if (block.type === "web_search_tool_result" && Array.isArray(block.content))
        for (const { title, url } of block.content)
          if (/^https?:\/\//.test(url)) found.set(url, { title, url });
    if (response.stop_reason === "pause_turn" && pauses < MOST_PAUSES) {
      messages.push({ role: "assistant", content: response.content });
      continue;
    }
    if (response.stop_reason !== "end_turn") throw new Unfinished("Claude did not finish");
    // What it wrote on the way to a search stands before the answer.
    return { words: wordsIn(response).at(-1) ?? "", found };
  }
}

type Question<T extends z.ZodType> = Pick<Asked, "event" | "model" | "apiKey" | "instructions"> & {
  words: string;
  /** A JPEG in base64. */
  picture?: string | undefined;
  answer: T;
};

/** Has Claude read something once and answer in the given shape. */
export async function read<T extends z.ZodType>({
  words,
  picture,
  answer,
  ...asked
}: Question<T>): Promise<z.infer<T>> {
  const pictures = picture
    ? [
        {
          type: "image" as const,
          source: { type: "base64" as const, media_type: "image/jpeg" as const, data: picture },
        },
      ]
    : [];
  const said = await ask({
    ...asked,
    messages: [{ role: "user", content: [...pictures, { type: "text", text: words }] }],
    maxTokens: 4000,
    output: { effort: "low", format: zodOutputFormat(answer) },
  });
  return answer.parse(JSON.parse(said));
}
