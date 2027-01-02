export type World = {
  data: Record<string, unknown>;
  state: Record<string, { depth: number; all: Record<string, unknown> }>;
};
export type Drawn = {
  t: string;
  id?: string;
  text?: string;
  label?: string;
  strong?: boolean;
  unit?: string;
  huge?: boolean;
  items?: { label: string; value: number }[];
  look?: string;
  ready?: boolean;
  why?: string;
  now?: unknown;
  min?: number;
  max?: number;
  does?: Record<string, string>;
  bind?: { name: string; key: string };
  children?: Drawn[];
};
export class Unreadable extends Error {}
export function stepsFor(data: Record<string, unknown>): number;
export function shares(total: number, weights: number[]): number[];
export function begin(state: unknown, data: Record<string, unknown>): World["state"];
export function work(view: unknown, world: World): Drawn | null;
export function traced(
  source: string,
  world: World,
): { value: unknown; counted: string[]; lacking: string[] };
export function fill(text: string, world: World, names: Record<string, unknown>): string;
export function set(world: World, bind: { name: string; key: string }, now: unknown): World;
export function inputs(drawn: Drawn | null): (Drawn & { bind: { name: string; key: string } })[];
export function parts(drawn: Drawn | null): Drawn[];
export function pressed(input: Drawn, chance: () => number): unknown;
