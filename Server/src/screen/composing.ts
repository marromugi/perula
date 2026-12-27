import Anthropic from "@anthropic-ai/sdk";
import { momentIn } from "../clock";
import { Screen, type ScreenInput } from "../contract";
import { ask, Unfinished } from "../reader";
import { faultsIn } from "./faults";
import { instructionsFor } from "./instructions";

/** Twice, Claude pointed at what is not there or left the form. */
class NotComposed extends Error {
  override name = "NotComposed";
}

/** A screen that answers what the person said. Claude gets one chance to mend it, and nothing of it is kept. */
export async function composeScreen(
  input: ScreenInput,
  model: string,
  apiKey: string,
): Promise<Screen> {
  const now = momentIn(input.timeZone, new Date());
  const messages = messagesFor(input, now);
  const compose = async () =>
    ask({
      event: "screen_composed",
      model,
      apiKey,
      instructions: instructionsFor(input.language),
      messages,
      maxTokens: 8000,
      output: { effort: "low" },
    });
  const first = await compose();
  const { screen, faults, isShowable } = check(first, input, now);
  if (screen && faults.length === 0) return screen;
  messages.push(
    { role: "assistant", content: first },
    {
      role: "user",
      content: `The app can't show this well. Mend only these, and send the whole object again:\n${faults.join("\n")}`,
    },
  );
  // What is only clumsy is shown all the same; what points at nothing is not.
  const fallback = isShowable ? screen : undefined;
  try {
    const mended = check(await compose(), input, now);
    if (mended.screen && mended.isShowable) return mended.screen;
  } catch (error) {
    const isClaudes = error instanceof Unfinished || error instanceof Anthropic.APIError;
    if (!fallback || !isClaudes) throw error;
    console.error(
      JSON.stringify({
        event: "screen_not_mended",
        error: error.constructor.name,
        status: error instanceof Anthropic.APIError ? error.status : undefined,
      }),
    );
  }
  if (fallback) return fallback;
  throw new NotComposed("No screen was composed");
}

function messagesFor(
  { about, things, earlier, said }: ScreenInput,
  now: string,
): Anthropic.MessageParam[] {
  const context = `Now it is ${now}.\nThe person is looking at: ${about}\nWhat is there:\n${things.map((thing) => JSON.stringify(thing)).join("\n")}`;
  const turns = earlier.flatMap(({ said: words, screen }): Anthropic.MessageParam[] => [
    { role: "user", content: spoken(words) },
    { role: "assistant", content: JSON.stringify(screen) },
  ]);
  return [{ role: "user", content: context }, ...turns, { role: "user", content: spoken(said) }];
}

const spoken = (words: string) => `The person says: ${words}`;

type Checked = { screen?: Screen; faults: string[]; isShowable: boolean };

function check(answer: string, input: ScreenInput, now: string): Checked {
  const parsed = Screen.safeParse(withoutBlanks(objectIn(answer)));
  if (!parsed.success) {
    const faults = parsed.error.issues
      .slice(0, 8)
      .map(({ path, message }) => `${path.join(".") || "the object"}: ${message}`);
    return { faults, isShowable: false };
  }
  const { broken, unknown, clumsy } = faultsIn(parsed.data, input, now);
  return {
    screen: parsed.data,
    faults: [...broken, ...unknown, ...clumsy],
    isShowable: broken.length + unknown.length === 0,
  };
}

/** Claude may write what it leaves out as "" or null. Null is taken out while reading. */
const withoutBlanks = (screen: unknown): unknown =>
  typeof screen === "object" && screen !== null
    ? Object.fromEntries(
        Object.entries(screen).filter(
          ([key, value]) =>
            !(
              ["note", "focus", "view"].includes(key) &&
              typeof value === "string" &&
              value.trim() === ""
            ),
        ),
      )
    : screen;

/** The JSON object in the words, or undefined when there is none. */
function objectIn(words: string): unknown {
  try {
    return JSON.parse(
      words.slice(words.indexOf("{"), words.lastIndexOf("}") + 1),
      (_, value: unknown) => value ?? undefined,
    );
  } catch (error) {
    if (error instanceof SyntaxError) return undefined;
    throw error;
  }
}
