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
    /** Latitude and longitude. No code of Claude's can read them. */
    at?: [number, number];
  }[];
  memories?: { id: string; about: string; text: string }[];
  /** Left out when the person has not let them go to Claude. */
  visits?: { place: string; card?: string; from: string; to?: string }[];
};
export type MemoryChange =
  | { does: "remember"; id: string; about: string; text: string }
  | { does: "forget"; id: string };
export class Unusable extends Error {}
export function open(given: Given): {
  run(code: string): Promise<{ failed: boolean; output: string; changes: MemoryChange[] }>;
  show(
    input: unknown,
  ): { blocks: ({ type: string } & Record<string, unknown>)[] } | { failed: string };
  overview(): string;
};
