import { z } from "zod";
import { tavily } from "./tavily";

/** Of a service that searches the web, all that the rest knows. Another one takes its place in `searchOf` alone. */
export type Search = (asked: Query, signal?: AbortSignal) => Promise<Found[] | Unfound>;
export type Query = { words: string; language: "ja" | "en" };
export type Found = { title: string; url: string; excerpt: string };
/** `spent`: no more searches for now. `unreached`: the service didn't answer as it should. */
export type Unfound = { why: "spent" | "unreached" };

/** Not named in the settings, which would keep the server from being deployed before there is one. */
const Keys = z.object({ TAVILY_API_KEY: z.string().min(1).optional() });

/** Nothing while there is no key for it. */
export function searchOf(env: object): Search | undefined {
  const { TAVILY_API_KEY: key } = Keys.parse(env);
  return key === undefined ? undefined : logged(tavily(key));
}

/** What was searched for is the person's own, so only how it went is kept. */
function logged(search: Search): Search {
  return async (asked, signal) => {
    const startedAt = Date.now();
    const found = await search(asked, signal);
    console.log(
      JSON.stringify({
        event: "web_searched",
        ms: Date.now() - startedAt,
        ...("why" in found ? { outcome: found.why } : { outcome: "found", count: found.length }),
      }),
    );
    return found;
  };
}
