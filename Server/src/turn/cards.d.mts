import type { World } from "../tool/engine.mjs";
import type { Screens, Tallied } from "./screens.mjs";

type Value =
  | string
  | number
  | boolean
  | { 額: number; 通貨: string }
  | { カード: string }
  | Value[]
  | { [key: string]: Value };
export type Given = {
  /** The day it is, such as 2026-12-24. */
  today?: string;
  cards: {
    id: string;
    kind: string;
    name?: string;
    in?: string;
    shown?: string[];
    fields: Record<string, Value>;
    columns?: { name: string; type: string }[];
    /** The kinds a script may put in this note. */
    takes?: string[];
    isNoteTheirs?: boolean;
  }[];
  memories?: { id: string; about: string; text: string }[];
  /** The page of each pocket. `ids` is its note, or the loose things in it. */
  layouts?: { ids: string[]; parts: LaidPart[]; more: string[]; tally?: string }[];
  /** The looks of screens that were kept. `design` is as `keepForm` gave it. */
  forms?: { id: string; name: string; when: string; design: string }[];
  /** Left out when the person has not let them go to Claude. */
  visits?: { place: string; card?: string; from: string; to?: string }[];
};
/** What the page of a pocket shows. `id` is left out for a value that is new there. */
export type LaidPart = { id?: string; part: string; size: string; card?: string; label?: string };
export type MemoryChange =
  | { does: "remember"; id: string; about: string; text: string }
  | { does: "forget"; id: string };
/** What becomes of the looks of screens that are kept. `design` is JSON, and holds nothing of what it was filled with. */
export type FormChange =
  | { does: "keepForm"; id: string; name: string; when: string; design: string }
  | { does: "dropForm"; id: string };
/** What a script would have of the cards. The iPhone does it, and asks the person first where it has to. */
export type CardChange =
  | {
      does: "change";
      id: string;
      name?: string;
      in?: string | null;
      fields?: Record<string, Value | null>;
    }
  | {
      does: "change";
      kind: "やること" | "予定";
      id: string;
      name?: string;
      at?: string;
      about?: string | null;
      link?: string | null;
      done?: true;
    }
  | {
      does: "change";
      kind: "ノート" | "記録";
      id: string;
      name?: string;
      date?: string | null;
      away?: boolean;
      fields?: Record<string, Value | null>;
    }
  | {
      does: "write";
      id: string;
      body: { id?: string; heading?: string; text?: string; card?: string }[];
    }
  | { does: "lay"; id: string; parts: LaidPart[] }
  /** The number at the head of a pocket as JSON, or nothing for the one the app puts there. */
  | { does: "tally"; id: string; tally: string | null }
  | { does: "dress"; id: string; icon?: string; color?: string }
  | { does: "remove"; kind: "やること" | "予定" | "もの" | "記録"; id: string }
  | {
      does: "add";
      id: string;
      kind: "やること" | "予定" | "もの" | "記録" | "ノート";
      /** Left out for a record, and for a thing that the iPhone reads. */
      name?: string;
      in?: string;
      about?: string;
      at?: string;
      link?: string;
      date?: string;
      fields?: Record<string, Value>;
    };
export const POCKET_ICONS: Record<string, string>;
export const POCKET_COLORS: string[];
export class Unusable extends Error {}
export function open(
  given: Given,
  distanceOf: (one: string, other: string) => number | undefined,
  screens: Screens,
): {
  run(
    code: string,
  ): Promise<{
    failed: boolean;
    output: string;
    changes: (MemoryChange | FormChange | CardChange)[];
  }>;
  show(
    input: unknown,
  ):
    | { blocks: ({ type: string } & Record<string, unknown>)[]; changes?: FormChange[] }
    | { failed: string };
  draw(
    design: string,
    state?: World["state"] | null,
    press?: { bind: { name: string; key: string }; now: unknown },
  ): ReturnType<Screens["drawn"]>;
  count(
    tally: string,
    on?: string | null,
  ): Tallied & Partial<{ label: string; unit: string; how: string }>;
  overview(): string;
};
