import { DOINGS, type Turned } from "../contract";

type Doing = Pick<Extract<Turned, { type: "doing" }>, "kind" | "words">;
const LONGEST = 60;

/**
 * What a call says it does, once both of its parts are whole. Nothing while they are still being written. `only` is for
 * a tool that does one kind of thing, and so doesn't say which.
 */
export function doingIn(input: string, only?: Doing["kind"]): Doing | undefined {
  const [kind, doing] = [only ?? stringOf("kind", input), stringOf("doing", input)];
  if (kind === undefined || doing === undefined) return undefined;
  const words = doing.replaceAll(/\s+/g, " ").trim();
  return {
    kind: DOINGS.find((known) => known === kind) ?? "look",
    ...(words !== "" && words.length <= LONGEST && { words }),
  };
}

/** A quote within the script has a backslash before it, so a name in there is never taken for one of these. */
function stringOf(name: string, input: string): string | undefined {
  const found = new RegExp(`"${name}"\\s*:\\s*("(?:[^"\\\\]|\\\\.)*")`).exec(input)?.[1];
  return found === undefined ? undefined : String(JSON.parse(found));
}
