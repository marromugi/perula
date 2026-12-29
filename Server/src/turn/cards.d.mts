type Value =
  | string
  | number
  | boolean
  | { 額: number; 通貨: string }
  | { カード: string }
  | Value[]
  | { [key: string]: Value };
export type Given = {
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
  }[];
  memories?: { id: string; about: string; text: string }[];
  /** Left out when the person has not let them go to Claude. */
  visits?: { place: string; card?: string; from: string; to?: string }[];
};
export type MemoryChange =
  | { does: "remember"; id: string; about: string; text: string }
  | { does: "forget"; id: string };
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
    }
  | { does: "remove"; kind: "やること" | "予定"; id: string }
  | {
      does: "add";
      id: string;
      kind: "やること" | "予定";
      name: string;
      in?: string;
      about?: string;
      at?: string;
      link?: string;
    };
export class Unusable extends Error {}
export function open(
  given: Given,
  distanceOf: (one: string, other: string) => number | undefined,
): {
  run(
    code: string,
  ): Promise<{ failed: boolean; output: string; changes: (MemoryChange | CardChange)[] }>;
  show(
    input: unknown,
  ): { blocks: ({ type: string } & Record<string, unknown>)[] } | { failed: string };
  overview(): string;
};
