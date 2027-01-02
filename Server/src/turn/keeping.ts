import type Anthropic from "@anthropic-ai/sdk";
import type { TurnInput } from "../contract";
import { CHECKER } from "../signin";

/** What was said and done in a step, for finding out later why Claude answered as it did. */
type Kept =
  | { what: "asked"; input: Omit<TurnInput, "steps"> }
  | { what: "found"; results: unknown }
  | { what: "answered"; again: boolean; stopped: string | null; content: unknown }
  | { what: "broke"; error: string; message: string };
export type Keep = (kept: Kept) => void;

/**
 * Only where the settings say so, for the made-up person of the check after a deploy and for whoever lets it. Nobody can
 * let it for the others they talk with.
 */
export function keeperFor(
  person: string,
  { KEEPS_TALKS }: Pick<Env, "KEEPS_TALKS">,
  { id, steps, mayKeep, company }: TurnInput,
): Keep | undefined {
  const isLet = person === CHECKER || (mayKeep === true && company === undefined);
  if (KEEPS_TALKS !== "yes" || !isLet) return undefined;
  return (kept) =>
    console.log(JSON.stringify({ event: "kept", question: id, step: steps.length, ...kept }));
}

/** All Claude sent, with what the server drops too. What only Claude can read says nothing here. */
export const legible = (content: Anthropic.Beta.BetaContentBlock[]) =>
  content.map((block) => {
    if (block.type === "thinking") return { type: block.type, thinking: block.thinking };
    return block.type === "redacted_thinking" ? { type: block.type } : block;
  });
