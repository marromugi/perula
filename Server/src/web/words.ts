import { openAddress } from "./address";

export type Words = {
  title: string;
  text: string;
  /** What the page tells machines of a shop or an event, as it is written there. */
  facts: string;
  links: { label: string; url: string }[];
  hasScript: boolean;
};

/** An element tells only the last who asked of its end, so none of these is asked anywhere else. */
const FACTS = 'script[type="application/ld+json"]';
const UNSEEN =
  "script:not([type='application/ld+json']), style, noscript, template, iframe, select, title, svg";
const LINES =
  "p, div, li, tr, br, h1, h2, h3, h4, h5, h6, section, article, header, footer, dt, dd, table, hr";
const MOST_FACTS = 3000;
const NAMED: Record<string, string> = {
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'",
  nbsp: " ",
  copy: "©",
  yen: "¥",
  middot: "·",
  hellip: "…",
  ndash: "–",
  mdash: "—",
};

/** What a person would read on a page. */
export async function wordsIn(html: string, address: URL): Promise<Words> {
  const words: Words = { title: "", text: "", facts: "", links: [], hasScript: false };
  let isUnseen = false;
  let titles = 0;
  let fact: string | undefined;
  let link: Words["links"][number] | undefined;
  const page = new HTMLRewriter()
    .on(UNSEEN, {
      element(element) {
        // Only the outermost is waited for. The end of some within a picture is never told.
        if (!isUnseen && atEnd(element, () => void (isUnseen = false))) isUnseen = true;
      },
    })
    .on("script", { element: () => void (words.hasScript = true) })
    .on("title", {
      element: () => void (titles += 1),
      // Pictures within the page may have some of their own.
      text: ({ text }) => void (words.title += titles === 1 ? text : ""),
    })
    .on(FACTS, {
      element(element) {
        const isOpen = atEnd(element, () => {
          const told = tidy(fact ?? "");
          if (/"(?:address|openingHours\w*|startDate)"/.test(told)) words.facts += `${told}\n`;
          fact = undefined;
        });
        if (isOpen) fact = "";
      },
    })
    .on(LINES, { element: () => void (words.text += "\n") })
    .on("td, th", { element: () => void (words.text += " ") })
    .on("a[href]", {
      element(element) {
        const url = openAddress(plain(element.getAttribute("href") ?? ""), address);
        if (!url) return;
        const found = { label: "", url: url.href };
        const isOpen = atEnd(element, () => {
          link = undefined;
          const label = tidy(plain(found.label)).slice(0, 60);
          if (label !== "" && !words.links.some((one) => one.url === found.url))
            words.links.push({ ...found, label });
        });
        if (isOpen) link = found;
      },
    })
    .onDocument({
      text({ text }) {
        if (fact !== undefined) fact += text;
        if (isUnseen || fact !== undefined) return;
        words.text += text.replaceAll(/\s+/g, " ");
        if (link) link.label += text;
      },
    })
    .transform(new Response(html));
  await page.text();
  return {
    ...words,
    title: tidy(plain(words.title)),
    text: plain(words.text)
      .split("\n")
      .map(tidy)
      .filter((line) => line !== "")
      .join("\n"),
    facts: words.facts.slice(0, MOST_FACTS),
  };
}

/** False for what closes itself, as <a/> may within a picture. The rewriter throws there. */
function atEnd(element: Element, then: () => void): boolean {
  try {
    element.onEndTag(then);
    return true;
  } catch (error) {
    if (error instanceof TypeError) return false;
    throw error;
  }
}

const tidy = (text: string) => text.replaceAll(/\s+/g, " ").trim();

/** The rewriter leaves the likes of &amp; as they are. */
function plain(text: string): string {
  return text.replaceAll(
    /&(?:#(\d{1,7})|#x([\da-f]{1,6})|(\w{2,8}));/gi,
    (whole, ten, hex, name) => {
      if (name !== undefined) return NAMED[String(name).toLowerCase()] ?? whole;
      const code = ten === undefined ? parseInt(String(hex), 16) : Number(ten);
      return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : whole;
    },
  );
}
