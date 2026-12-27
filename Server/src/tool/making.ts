import type Anthropic from "@anthropic-ai/sdk";
import { momentIn } from "../clock";
import type { Tables, Tool, ToolInput } from "../contract";
import { ask } from "../reader";
import { Composed, faultsIn } from "./faults";
import { INSTRUCTIONS } from "./instructions";

/** Twice, Claude made something that breaks when it is pressed. */
class NotMade extends Error {
  override name = "NotMade";
}
const LANGUAGES = { en: "English", ja: "Japanese" };

/** A small screen for what the person has to settle. Claude gets one chance to mend it, and nothing of it is kept. */
export async function makeTool(input: ToolInput, model: string, apiKey: string): Promise<Tool> {
  const { data } = input;
  const messages = messagesFor(input);
  const make = () =>
    ask({
      event: "tool_made",
      model,
      apiKey,
      instructions: INSTRUCTIONS,
      messages,
      maxTokens: 8000,
      output: { effort: "low" },
    });
  const first = await make();
  const { tool, faults } = check(first, data);
  if (tool) return tool;
  messages.push(
    { role: "assistant", content: first.trim() || "{}" },
    {
      role: "user",
      content: `The app can't use this. Mend only these, and send the whole object again:\n${faults.join("\n")}`,
    },
  );
  const mended = check(await make(), data);
  if (mended.tool) return mended.tool;
  throw new NotMade("No tool was made");
}

function messagesFor({
  timeZone,
  language,
  about,
  data,
  earlier,
  pressed,
  said,
}: ToolInput): Anthropic.MessageParam[] {
  const context = `Now it is ${momentIn(timeZone, new Date())}. The language is ${LANGUAGES[language]}.\nThe person is looking at: ${about}\nTables and values:\n${JSON.stringify(data)}`;
  const turns = earlier.flatMap(({ said: words, tool }): Anthropic.MessageParam[] => [
    { role: "user", content: spoken(words) },
    { role: "assistant", content: tool },
  ]);
  const stands = pressed ? `After their presses the state stands at: ${pressed}\n` : "";
  return [
    { role: "user", content: context },
    ...turns,
    { role: "user", content: stands + spoken(said) },
  ];
}
const spoken = (words: string) => `The person says: ${words}`;

function check(answer: string, data: Tables): { tool?: Tool; faults: string[] } {
  const parsed = Composed.safeParse(objectIn(answer));
  if (!parsed.success)
    return {
      faults: parsed.error.issues
        .slice(0, 8)
        .map(({ path, message }) => `${path.join(".") || "the object"}: ${message}`),
    };
  const faults = faultsIn(parsed.data, data);
  return faults.length > 0 ? { faults } : { tool: { tool: JSON.stringify(parsed.data) }, faults };
}

/** The JSON object in the words, with what is null left out, or undefined when there is none. Within the state null has a meaning. */
function objectIn(words: string): unknown {
  try {
    const found: unknown = JSON.parse(words.slice(words.indexOf("{"), words.lastIndexOf("}") + 1));
    return typeof found === "object" && found !== null
      ? Object.fromEntries(Object.entries(found).filter(([, value]) => value !== null))
      : found;
  } catch (error) {
    if (error instanceof SyntaxError) return undefined;
    throw error;
  }
}
