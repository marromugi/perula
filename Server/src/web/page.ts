import { openAddress } from "./address";
import { type Words, wordsIn } from "./words";

const LARGEST = 2 * 1024 * 1024;
const LONGEST_MS = 8_000;
const LONGEST_DRAWN_MS = 15_000;
const MOST_REDIRECTS = 5;
/** With fewer letters than this, a page that has a script is likely drawn by it. */
const HARDLY_ANY = 200;

export type Page = Omit<Words, "hasScript"> & { url: string };
/** `closed`: an address that is not read from. `missing`: an answer without a page. `other`: no page of words. */
export type Unread = { why: "closed" | "missing" | "other" | "unreached"; status?: number };
/** What is used of Cloudflare's Browser Run. */
export type Browser = {
  quickAction(action: "content", options: BrowserRunContentOptions): Promise<Response>;
};
type Fetched = { html: string; url: URL; isPlain: boolean };

/** Reads a page as anyone could who isn't signed in anywhere. One drawn by its script is opened in a browser. */
export async function readPage(
  address: string,
  browser: Browser,
  signal?: AbortSignal,
): Promise<Page | Unread> {
  const startedAt = Date.now();
  const log = (outcome: string, isDrawn = false) =>
    console.log(
      JSON.stringify({ event: "page_read", ms: Date.now() - startedAt, drawn: isDrawn, outcome }),
    );
  const fetched = await fetchPage(address, signal);
  if ("why" in fetched) {
    log(fetched.why);
    return fetched;
  }
  const { html, url, isPlain } = fetched;
  if (isPlain) {
    log("read");
    return { url: url.href, title: "", text: html.trim(), facts: "", links: [] };
  }
  const { hasScript, ...words } = await wordsIn(html, url);
  if (!hasScript || words.facts !== "" || words.text.length >= HARDLY_ANY) {
    log("read");
    return { url: url.href, ...words };
  }
  const drawn = await draw(url, browser);
  signal?.throwIfAborted();
  log("read", drawn !== undefined);
  if (!drawn) return { url: url.href, ...words };
  const { hasScript: _, ...seen } = await wordsIn(drawn, url);
  return { url: url.href, ...(seen.text.length > words.text.length ? seen : words) };
}

async function fetchPage(address: string, signal?: AbortSignal): Promise<Fetched | Unread> {
  const limit = AbortSignal.timeout(LONGEST_MS);
  let url = openAddress(address);
  for (let hops = 0; url && hops <= MOST_REDIRECTS; hops++) {
    let response: Response;
    let body: Uint8Array;
    try {
      // Each address on the way is looked at, so none leads to where the first could not have.
      response = await fetch(url, {
        redirect: "manual",
        signal: signal ? AbortSignal.any([signal, limit]) : limit,
        headers: {
          accept: "text/html,application/xhtml+xml,text/plain;q=0.8",
          "accept-language": "ja,en;q=0.7",
          "user-agent": "Mozilla/5.0 (compatible; PageReader/1.0)",
        },
      });
      const to = response.headers.get("location");
      if (response.status >= 300 && response.status < 400 && to !== null) {
        await response.body?.cancel();
        url = openAddress(to, url);
        continue;
      }
      if (!response.ok) {
        await response.body?.cancel();
        return { why: "missing", status: response.status };
      }
      if (!/^(?:text\/(?:html|plain)|application\/xhtml\+xml)\b/i.test(typeOf(response))) {
        await response.body?.cancel();
        return { why: "other" };
      }
      body = await beginningOf(response);
    } catch (error) {
      if (signal?.aborted) throw error;
      // Whatever goes wrong between here and someone's site is theirs, and told by its kind alone.
      return { why: "unreached" };
    }
    const isPlain = /^text\/plain/i.test(typeOf(response));
    return { html: decoded(body, typeOf(response)), url, isPlain };
  }
  return { why: url ? "unreached" : "closed" };
}

const typeOf = (response: Response) => response.headers.get("content-type") ?? "";

/** No more than is worth reading, however much there is. */
async function beginningOf(response: Response): Promise<Uint8Array> {
  const body = new Uint8Array(LARGEST);
  let length = 0;
  const reader = response.body?.getReader();
  while (reader && length < LARGEST) {
    const { done, value } = await reader.read();
    if (done) break;
    body.set(value.subarray(0, LARGEST - length), length);
    length = Math.min(LARGEST, length + value.length);
  }
  await reader?.cancel();
  return body.subarray(0, length);
}

/** Many older pages in Japanese are in Shift_JIS or EUC-JP, and some say so only within. */
function decoded(body: Uint8Array, type: string): string {
  const head = new TextDecoder("latin1").decode(body.subarray(0, 2048));
  const named = /charset\s*=\s*["']?([\w-]+)/i;
  const charset = (named.exec(type) ?? named.exec(head))?.[1] ?? "utf-8";
  try {
    return new TextDecoder(charset).decode(body);
  } catch (error) {
    if (!(error instanceof RangeError)) throw error;
    return new TextDecoder().decode(body);
  }
}

/** The page once its script has run. Nothing when the browser can't say, which leaves what was fetched. */
async function draw(url: URL, browser: Browser): Promise<string | undefined> {
  try {
    const response = await browser.quickAction("content", {
      url: url.href,
      browser: "kitesurf",
      gotoOptions: { waitUntil: "networkidle2", timeout: LONGEST_DRAWN_MS },
      bestAttempt: true,
      rejectResourceTypes: ["image", "media", "font"],
    });
    const answer = await response.json<
      BrowserRunContentSuccessResponse | BrowserRunErrorResponse
    >();
    if (answer.success) return answer.result.slice(0, LARGEST);
    console.error(JSON.stringify({ event: "page_not_drawn", error: response.status }));
  } catch (error) {
    // The binding throws whatever the browser's side does, and none of it is ours to mend.
    console.error(
      JSON.stringify({
        event: "page_not_drawn",
        error: error instanceof Error ? error.name : typeof error,
      }),
    );
  }
  return undefined;
}
