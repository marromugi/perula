import { z } from "zod";
import type { Tables } from "../contract";
import {
  begin,
  fill,
  inputs,
  parts,
  pressed,
  set,
  stepsFor,
  Unreadable,
  type World,
  work,
} from "./engine.mjs";

const Person = z.object({
  id: z.string().regex(/^[a-z][a-z0-9_]{0,20}$/),
  name: z.string().trim().min(1).max(20),
});
export const Composed = z.object({
  say: z.string().trim().min(1).max(300),
  people: z.array(Person).max(8).optional(),
  state: z
    .record(
      z.string(),
      z.looseObject({
        per: z.union([z.string(), z.array(z.string())]).optional(),
        from: z.string().optional(),
        but: z.record(z.string(), z.unknown()).optional(),
        ids: z.string().optional(),
      }),
    )
    .optional(),
  view: z.record(z.string(), z.unknown()).optional(),
});
export type Composed = z.infer<typeof Composed>;
/** One that stands among the words of a talk says nothing of its own. */
type Made = Omit<Composed, "say"> & { say?: string };

/** The tables with those the person named among the people. The iPhone adds them the same way. */
export function joined(data: Tables, people: Composed["people"] = []): Tables {
  const there = data.people ?? [];
  return people.length === 0
    ? data
    : {
        ...data,
        people: [...there, ...people.filter(({ id }) => !there.some((one) => one.id === id))],
      };
}

const PRESSES = 200;
/** Of a large screen fewer presses are tried, so that no one keeps the server busy. */
const MOST_STEPS = 3_000_000;
/** What the iPhone could not show, or would show wrongly, found by drawing it and pressing it at random. */
export function faultsIn(tool: Made, given: Tables, { canSave = true } = {}): string[] {
  const found = new Set<string>();
  const data = joined(given, tool.people);
  const before = stepsFor(data);
  try {
    let world: World = { data, state: begin(tool.state, data) };
    let seed = 7;
    const chance = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
    const used = new Set<string>();
    if (!tool.view) {
      fill(tool.say ?? "", world, {});
      return [];
    }
    for (let turn = 0; turn <= PRESSES && stepsFor(data) - before < MOST_STEPS; turn++) {
      const drawn = work(tool.view, world);
      fill(tool.say ?? "", world, {});
      const all = parts(drawn);
      if (all.length === 0) found.add("nothing is drawn");
      if (all.filter(({ t, look }) => t === "button" && look === "main").length > 1)
        found.add("more than one main button");
      for (const { t, does = {}, ready, why } of all) {
        if (t !== "button") continue;
        if (!does.save && !does.say) found.add("a button does nothing");
        if (does.save && !canSave) found.add("a button can only say, and saves nothing");
        else if (does.save && does.save !== "split")
          found.add("a split is the only thing that can be saved");
        if (does.save === "split" && !does.what) found.add("a split without what");
        if (does.save === "split" && ready && leavesOneOut(tool, world))
          found.add("an item is nobody's, while the button can be pressed");
        if (does.save === "split")
          checkSplit(does.parts, data, ready === true).forEach((fault) => found.add(fault));
        if (!ready && !why) found.add("a button can't be pressed, and why is empty");
      }
      const changeable = inputs(drawn);
      changeable.forEach(({ bind }) => used.add(bind.name));
      // Later on, one that another takes from may stand beyond its end for a while.
      if (turn === 0)
        for (const { bind, now, min = 0, max = 0, t } of changeable)
          if ((t === "stepper" || t === "slider") && (Number(now) < min || Number(now) > max))
            found.add(`${t} ${bind.name} starts at ${String(now)}, beyond ${min} to ${max}`);
      const one = changeable[Math.floor(chance() * changeable.length)];
      if (!one) break;
      world = set(world, one.bind, pressed(one, chance));
    }
    for (const name of Object.keys(tool.state ?? {}))
      if (!used.has(name)) found.add(`state ${name} can't be changed by anything on the screen`);
  } catch (error) {
    if (!(error instanceof Unreadable)) throw error;
    found.add(error.message);
  }
  return [...found].slice(0, 8);
}

/**
 * Whether an item is nobody's, and that changes what is paid: share() would lay its price on the others, and still add up.
 * It is found by giving the item to someone and looking at the parts again.
 */
function leavesOneOut({ state, view }: Made, world: World): boolean {
  const someone = z.array(z.object({ id: z.string() })).parse(world.data.people ?? [])[0]?.id;
  const partsIn = (now: World) =>
    parts(work(view, now))
      .flatMap(({ does }) => (does?.save === "split" ? [does.parts] : []))
      .join();
  return Object.entries(state ?? {}).some(([name, { per }]) => {
    const tables = [per ?? []].flat(),
      item = tables.indexOf("items"),
      all = Object.entries(world.state[name]?.all ?? {});
    if (item < 0) return false;
    const owned = new Set(
      all.flatMap(([key, who]) => (isNobody(who, tables.length) ? [] : [key.split("|")[item]])),
    );
    const left = all.find(([key]) => !owned.has(key.split("|")[item]));
    if (!left) return false;
    const [key, who] = left;
    const given = Array.isArray(who)
      ? [someone]
      : typeof who === "boolean"
        ? true
        : typeof who === "number"
          ? 1
          : someone;
    const before = partsIn(world);
    try {
      return partsIn(set(world, { name, key }, given)) !== before;
    } catch (error) {
      // It holds something other than whose the item is, such as its kind.
      if (error instanceof Unreadable) return false;
      throw error;
    }
  });
}
/** A yes or a number says whose an item is only where there is one for each person. */
const isNobody = (who: unknown, tables: number) =>
  who === null ||
  who === "" ||
  (Array.isArray(who) && who.length === 0) ||
  (tables > 1 && (who === false || who === 0));

function checkSplit(written: string | undefined, data: Tables, isReady: boolean): string[] {
  const all = (written ?? "").split("、").map((part) => part.match(/^(.+)=(\d+)$/));
  const known = new Set((data.people ?? []).map(({ id }) => id));
  if (
    all.some((part) => !part || !known.has(part[1] ?? "")) ||
    all.length !== known.size ||
    new Set(all.map((part) => part?.[1])).size < known.size
  )
    return [
      "parts must read id=whole yen for each of the people once, without commas in the yen, joined by 、",
    ];
  const sum = all.reduce((total, part) => total + Number(part?.[2]), 0);
  return !isReady || sum === data.total
    ? []
    : [`parts add up to ${sum}, not to the total, while the button can be pressed`];
}
