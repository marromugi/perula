import { z } from "zod";
import { openAddress } from "./address";
import type { Search } from "./search";

const LONGEST_MS = 10_000;
const MOST_FOUND = 6;
const LONGEST_EXCERPT = 800;
/** Too many at once, the month's free searches used up, and the limit of a paid plan. */
const SPENT = [429, 432, 433];

const Answer = z.object({
  results: z.array(z.object({ title: z.string(), url: z.string(), content: z.string() })),
});

/** https://docs.tavily.com/documentation/api-reference/endpoint/search */
export function tavily(key: string): Search {
  return async ({ words, language }, signal) => {
    const limit = AbortSignal.timeout(LONGEST_MS);
    let status: number;
    let body: unknown;
    try {
      const response = await fetch("https://api.tavily.com/search", {
        method: "POST",
        signal: signal ? AbortSignal.any([signal, limit]) : limit,
        headers: { authorization: `Bearer ${key}`, "content-type": "application/json" },
        body: JSON.stringify({
          query: words,
          // The one that costs a single search.
          search_depth: "basic",
          max_results: MOST_FOUND,
          ...(language === "ja" && { country: "japan" }),
        }),
      });
      status = response.status;
      body = response.ok ? await response.json() : await response.body?.cancel();
    } catch (error) {
      if (signal?.aborted) throw error;
      // The service is out of reach, or broke off what it said.
      return { why: "unreached" };
    }
    const answer = Answer.safeParse(body);
    if (answer.success)
      return answer.data.results.flatMap(({ title, url, content }) => {
        const open = openAddress(url);
        return open ? [{ title, url: open.href, excerpt: content.slice(0, LONGEST_EXCERPT) }] : [];
      });
    // A wrong key shows here too, and only here.
    console.error(JSON.stringify({ event: "search_failed", status }));
    return { why: SPENT.includes(status) ? "spent" : "unreached" };
  };
}
