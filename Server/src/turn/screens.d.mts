import type * as engine from "../tool/engine.mjs";
import type { Drawn, World } from "../tool/engine.mjs";

/** What Claude writes: where the rows come from, what the person can change, and what is drawn. */
export type Design = {
  tables?: Record<
    string,
    | { find?: Record<string, unknown>; take?: Record<string, string>; rows?: undefined }
    | { rows: ({ name: string } & Record<string, string | number | boolean | null>)[] }
  >;
  state?: Record<string, unknown>;
  groups: unknown[];
};
export const ICONS: string[];
export type Screens = {
  faultsIn(design: unknown, data: World["data"]): string[];
  drawn(
    design: Design,
    data: World["data"],
    state?: World["state"],
  ): { view: Drawn; state: World["state"] } | { failed: string };
  set(
    design: Design,
    data: World["data"],
    state: World["state"] | undefined,
    bind: { name: string; key: string },
    now: unknown,
  ): World["state"];
};
export function screensWith(given: Omit<typeof engine, "shares" | "fill">): Screens;
