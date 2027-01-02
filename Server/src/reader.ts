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
};

/** Claude stopped before the end, or would not answer. */
export class Unfinished extends Error {
  override name = "Unfinished";
}

/** Asks Claude once, logs how much it took, and gives back the words. */
export async function ask({
  event,
  model,
  apiKey,
  instructions,
  messages,
  maxTokens,
  output,
  signal,
  maxRetries = 1,
}: Asked): Promise<string> {
  const startedAt = Date.now();
  // Not parse(): that throws on an answer that was cut off, before what it cost can be logged.
  const response = await new Anthropic({ apiKey, timeout: 30_000, maxRetries }).messages
    .create(
      { model, max_tokens: maxTokens, system: instructions, output_config: output, messages },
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
  };
  console.log(JSON.stringify(line));
  if (response.stop_reason !== "end_turn") throw new Unfinished("Claude did not finish");
  return response.content.flatMap((block) => (block.type === "text" ? [block.text] : [])).join("");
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
