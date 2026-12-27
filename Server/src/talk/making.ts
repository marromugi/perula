import { z } from "zod";
import { Tabled, type TalkInput } from "../contract";
import { Composed, faultsIn } from "../tool/faults";
import { KANJI_UNIT, amountOf, numbersIn } from "./numbers";

const Made = Composed.pick({ state: true })
  .extend({
    data: Tabled.refine(
      ({ people = [] }) => people.every(({ name }) => typeof name === "string"),
      "everyone in people has a name, in text",
    ),
    view: z.record(z.string(), z.unknown()),
  })
  .strict();

const MOST_NESTED = 60;

type Checked = { tool: { made: string; data: string } } | { faults: string[] };

/**
 * Reads what stands between <tool> and </tool>, and tells what the iPhone could not show, or would show wrongly.
 * `now` is what Claude was told of the time.
 */
export function checkTool(source: string, input: TalkInput, now: string): Checked {
  const written = jsonIn(source);
  if (!isPlain(written)) return { faults: ["nested too deep, or a name that can't be used"] };
  const parsed = Made.safeParse(written);
  if (!parsed.success)
    return {
      faults: parsed.error.issues
        .slice(0, 8)
        .map(({ path, message }) => `${path.join(".") || "the object"}: ${message}`),
    };
  const { data, ...made } = parsed.data;
  const faults = [...madeUp(data, input, now), ...faultsIn(made, data, { canSave: false })];
  return faults.length > 0
    ? { faults }
    : { tool: { made: JSON.stringify(made), data: JSON.stringify(data) } };
}

/** Whether nothing in it stands in the way of what every object has, such as toString, or is too deep to go through. */
function isPlain(value: unknown, deep = 0): boolean {
  if (typeof value !== "object" || value === null) return true;
  return (
    deep < MOST_NESTED &&
    Object.entries(value).every(
      ([name, held]) =>
        (Array.isArray(value) || !(name in Object.prototype)) && isPlain(held, deep + 1),
    )
  );
}

/** The numbers of the tables that nobody told Claude, in text too. Small ones may have been counted. */
function madeUp(data: z.infer<typeof Tabled>, input: TalkInput, now: string): string[] {
  const { things, about, earlier, said, pressed = "" } = input;
  const isGiven = numbersIn(
    [
      about,
      said,
      pressed,
      ...earlier.map((turn) => turn.said),
      ...things.flatMap(({ name, facts }) => [name, ...facts.map(({ text }) => text)]),
    ].join("\n"),
  );
  const days = daysFrom(now);
  const isTold = (number: number) =>
    (Number.isInteger(number) && Math.abs(number) <= 10) || days.has(number) || isGiven(number);
  const faults: string[] = [];
  const look = (value: unknown, where: string) => {
    if (typeof value === "object" && value !== null) {
      for (const [name, held] of Object.entries(value))
        if (name !== "id") look(held, `${where} ${name}`.trim());
      return;
    }
    const numbers =
      typeof value === "number" ? [value] : typeof value === "string" ? amountsIn(value) : [];
    for (const number of numbers)
      if (!isTold(number))
        faults.push(
          `${where} has ${number}, which is in nothing you were given. Leave it out, or let the state start there as your suggestion`,
        );
  };
  look(data, "");
  return faults.slice(0, 8);
}

const AMOUNT = new RegExp(`(?<![A-Za-z_\\d.])\\d+(?:\\.\\d+)?(?:${KANJI_UNIT}\\d*)*`, "gu");
/** What reads as an amount in a text. A time, a date, and an id with a number in it do not. */
function amountsIn(text: string): number[] {
  const plain = text.normalize("NFKC").replace(/(?<=\d),(?=\d{3})/g, "");
  return [...plain.matchAll(AMOUNT)].flatMap(([amount]) => {
    const number = amountOf(amount);
    return /[十百千万億]/.test(amount) || number > 59 ? [number] : [];
  });
}

/** The days of the month that "tomorrow" or "next Saturday" may mean, this month and the next, and this year and the next. */
function daysFrom(now: string): Set<number> {
  const today = new Date(`${now.slice(0, 10)}T00:00:00Z`);
  const [year, month] = [today.getUTCFullYear(), today.getUTCMonth()];
  return new Set([
    year,
    year + 1,
    month + 1,
    ((month + 1) % 12) + 1,
    ...Array.from({ length: 15 }, (_, ahead) =>
      new Date(today.getTime() + ahead * 86_400_000).getUTCDate(),
    ),
  ]);
}

/** The JSON object in the words, or undefined when there is none. */
function jsonIn(words: string): unknown {
  try {
    return JSON.parse(words.slice(words.indexOf("{"), words.lastIndexOf("}") + 1));
  } catch (error) {
    if (error instanceof SyntaxError) return undefined;
    throw error;
  }
}
