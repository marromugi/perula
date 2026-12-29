import Anthropic from "@anthropic-ai/sdk";
import { zodOutputFormat } from "@anthropic-ai/sdk/helpers/zod";
import { z } from "zod";
import type { DayArticle, DayInput } from "../contract";
import { ask, Unfinished } from "../reader";
import { numbersIn } from "../talk/numbers";
import { instructionsFor } from "./instructions";

/** Claude wrote nothing that can be shown. */
export class NotWritten extends Error {
  override name = "NotWritten";
}

const Draft = z.object({
  title: z.string(),
  parts: z.array(
    z.object({ heading: z.string().nullable(), words: z.string(), of: z.array(z.string()) }),
  ),
});
type Draft = z.infer<typeof Draft>;

/** An article about the day. Claude gets one chance to mend it, and what is still wrong then is left out. */
export async function writeDay(
  input: DayInput,
  model: string,
  apiKey: string,
): Promise<DayArticle> {
  const messages: Anthropic.MessageParam[] = [{ role: "user", content: told(input) }];
  const write = async () =>
    ask({
      event: "day_written",
      model,
      apiKey,
      instructions: instructionsFor(input.language),
      messages,
      maxTokens: 6000,
      output: { effort: "low", format: zodOutputFormat(Draft) },
    });
  const first = await write();
  const draft = Draft.parse(JSON.parse(first));
  const faults = faultsIn(draft, input);
  if (faults.length === 0) return settled(draft, input);
  messages.push(
    { role: "assistant", content: first },
    {
      role: "user",
      content: `Mend only these, and send the whole article again:\n${faults.join("\n")}`,
    },
  );
  try {
    return settled(Draft.parse(JSON.parse(await write())), input);
  } catch (error) {
    const isClaudes =
      error instanceof Unfinished ||
      error instanceof Anthropic.APIError ||
      error instanceof NotWritten;
    if (!isClaudes) throw error;
    console.error(JSON.stringify({ event: "day_not_mended", error: error.constructor.name }));
    return settled(draft, input);
  }
}

const told = ({ date, happened }: DayInput) => {
  const weekday = new Intl.DateTimeFormat("en-US", { weekday: "long", timeZone: "UTC" });
  return `The day: ${date}, ${weekday.format(new Date(date))}\nWhat came about:\n${happened.map((one) => JSON.stringify(one)).join("\n")}`;
};

/** Numbers of two digits or more that nothing given holds. */
function madeUp(input: DayInput): (words: string) => string[] {
  const given = [
    input.date,
    ...input.happened.map((one) => JSON.stringify({ ...one, id: undefined })),
  ];
  const isGiven = numbersIn(given.join("\n"));
  return (words) =>
    (words.normalize("NFKC").match(/\d[\d,]*(?:\.\d+)?/g) ?? []).filter((number) => {
      const plain = number.replaceAll(",", "");
      return plain.length > 1 && !isGiven(Number(plain));
    });
}

function faultsIn({ title, parts }: Draft, input: DayInput): string[] {
  const ids = new Set(input.happened.map(({ id }) => id));
  const used = parts.flatMap(({ of }) => of);
  const made = madeUp(input);
  const all = [title, ...parts.flatMap(({ heading, words }) => [heading ?? "", words])];
  return [
    ...used.filter((id) => !ids.has(id)).map((id) => `There is no ${id}`),
    ...[...ids].filter((id) => !used.includes(id)).map((id) => `No part tells of ${id}`),
    ...used
      .filter((id, index) => used.indexOf(id) < index)
      .map((id) => `More than one part tells of ${id}`),
    ...all.flatMap((words) =>
      made(words).map((number) => `${number} is in nothing you were given: ${words}`),
    ),
    ...(title.trim() === "" ? ["The title is empty"] : []),
    ...(title.normalize("NFKC").includes(input.date.slice(0, 4))
      ? ["The title has the date in it"]
      : []),
    ...parts
      .filter(({ heading, words }, index) => (index > 0 && !heading?.trim()) || words.trim() === "")
      .map(({ of }) => `The part about ${of.join(", ")} has no heading or no words`),
  ];
}

/** A title or a heading, which ends without a full stop. */
export const unstopped = (words: string) => words.trim().replace(/[。.]$/, "");

/** Only what holds. What no part is left to tell of is named, so that the person misses nothing. */
function settled({ title, parts }: Draft, input: DayInput): DayArticle {
  const left = new Set(input.happened.map(({ id }) => id));
  const made = madeUp(input);
  const holds = (words: string) => words.trim() !== "" && made(words).length === 0;
  const kept = parts.flatMap(({ heading, words, of }, index) => {
    if (!holds(words) || (index > 0 && !holds(heading ?? ""))) return [];
    const own = of.filter((id) => left.delete(id));
    if (own.length === 0) return [];
    return [
      {
        ...(heading !== null && holds(heading) && { heading: unstopped(heading) }),
        words,
        of: own,
      },
    ];
  });
  const [first] = kept;
  if (!first) throw new NotWritten("Nothing told of the day");
  const named = [title, ...kept.map(({ heading }) => heading ?? "")].find(holds);
  if (named === undefined) throw new NotWritten("Nothing names the day");
  return { title: unstopped(named), parts: kept, rest: [...left] };
}
