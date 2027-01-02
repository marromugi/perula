import { z } from "zod";
import type { TurnInput } from "../contract";
import type { Design } from "./screens.mjs";

// How what was found on the web looks. Each kind is a screen of the parts Claude has too, so that another is added here
// without a new version of the app.

const line = z.string().trim().min(1).max(80);
const words = z.string().trim().max(200).default("");
const address = z.string().trim().max(120).default("");
/** The town something stands in, for the iPhone to look for it by name where no address is known. */
const area = z.string().trim().max(40).default("");
const url = z.string().trim().max(2000).default("");
const urls = z.array(z.string().trim().max(2000)).max(4).default([]);
const many = <Item extends z.ZodType>(item: Item, most = 10) => z.array(item).min(1).max(most);

const KINDS = {
  places: z.object({ items: many(z.object({ name: line, why: words, address, area, url })) }),
  goods: z.object({
    items: many(
      z.object({ name: line, price: z.string().trim().max(30).default(""), why: words, url }),
    ),
  }),
  events: z.object({
    items: many(
      z.object({
        name: line,
        date: z.iso.date(),
        time: z.union([z.literal(""), z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/)]).default(""),
        why: words,
        address,
        url,
      }),
    ),
  }),
  compare: z.object({
    options: z.tuple([line, line]),
    rows: many(
      z.object({
        label: line,
        values: z.tuple([line, line]),
        best: z.union([z.literal(0), z.literal(1)]).optional(),
      }),
    ),
    urls,
  }),
  answer: z.object({ about: line, value: line, note: words, card: z.string().optional(), urls }),
  steps: z.object({ steps: many(z.string().trim().min(1).max(200), 15), urls }),
};
export type Kind = keyof typeof KINDS;
type Given<K extends Kind> = z.infer<(typeof KINDS)[K]>;
type Language = TurnInput["language"];

const SAID = {
  ja: {
    keep: "ポケットに入れる",
    plan: "予定に入れる",
    write: "カードに足す",
    planLater: (name: string, day: string) => `${day}の「${name}」を予定に入れたい`,
    onCard: (about: string, value: string) => `「${about}: ${value}」をカードに足して`,
  },
  en: {
    keep: "Keep",
    plan: "Add to plans",
    write: "Add to the card",
    planLater: (name: string, day: string) => `Put “${name}” on ${day} in my plans`,
    onCard: (about: string, value: string) => `Add “${about}: ${value}” to the card`,
  },
} satisfies Record<Language, unknown>;

const title = { t: "text", text: "{i.name}", size: "title" };
const why = { t: "text", text: "{i.why}", if: "i.why != ''" };
const source = { t: "source", page: "i.url", if: "i.url != ''" };
const photo = { t: "photo", page: "i.url", name: "{i.name}", shape: "wide" };
const button = (text: string, act: Record<string, string>, when?: string) => ({
  t: "button",
  text,
  look: "quiet",
  do: act,
  ...(when && { if: when }),
});
const sideways = (children: unknown[]) => ({
  t: "scroll",
  of: "found",
  as: "i",
  look: "cards",
  child: { t: "stack", children },
});
/** The pages that were read, one under another. */
const pages = (all: string[]): { tables: NonNullable<Design["tables"]>; parts: unknown[] } =>
  all.length === 0
    ? { tables: {}, parts: [] }
    : {
        tables: { pages: { rows: all.map((page) => ({ name: "", url: page })) } },
        parts: [{ t: "list", of: "pages", as: "i", child: source }],
      };

const LAID: { [K in Kind]: (given: Given<K>, language: Language) => Design } = {
  places({ items }, language) {
    const canBeFound = (item: (typeof items)[number]) => item.address !== "" || item.area !== "";
    const isNumbered = items.length > 1 && items.every(canBeFound);
    return {
      tables: {
        found: {
          rows: items.map((item, at) => ({
            ...item,
            called: isNumbered ? `${at + 1}. ${item.name}` : item.name,
          })),
        },
      },
      groups: [
        {
          children: [
            ...(items.some(canBeFound)
              ? [
                  {
                    t: "map",
                    of: "found",
                    as: "i",
                    where: "i.address != '' or i.area != ''",
                    address: "i.address",
                    area: "i.area",
                  },
                ]
              : []),
            sideways([
              photo,
              { ...title, text: "{i.called}" },
              why,
              source,
              button(SAID[language].keep, {
                add: "もの",
                name: "{i.name}",
                link: "{i.url}",
                place: "{i.address}",
              }),
            ]),
          ],
        },
      ],
    };
  },
  goods: ({ items }, language) => ({
    tables: { found: { rows: items } },
    groups: [
      {
        children: [
          sideways([
            photo,
            title,
            { t: "text", text: "{i.price}", size: "title", if: "i.price != ''" },
            why,
            source,
            button(SAID[language].keep, { add: "もの", name: "{i.name}", link: "{i.url}" }),
          ]),
        ],
      },
    ],
  }),
  events({ items }, language) {
    const told = (date: string, options: Intl.DateTimeFormatOptions) =>
      new Intl.DateTimeFormat(language, { ...options, timeZone: "UTC" }).format(new Date(date));
    const rows = items
      .toSorted((one, other) =>
        `${one.date}${one.time}`.localeCompare(`${other.date}${other.time}`),
      )
      .map(({ date, time, ...item }) => ({
        ...item,
        month: [told(date, { month: "long" }), told(date, { weekday: "long" }), time]
          .filter(Boolean)
          .join(" "),
        day: String(Number(date.slice(8))),
        at: time && `${date}T${time}`,
        ask: SAID[language].planLater(item.name, told(date, { month: "long", day: "numeric" })),
      }));
    return {
      tables: { found: { rows } },
      groups: [
        {
          children: [
            sideways([
              { t: "number", label: "{i.month}", value: "{i.day}" },
              title,
              why,
              source,
              button(
                SAID[language].plan,
                { add: "予定", name: "{i.name}", at: "{i.at}", link: "{i.url}", say: "{i.ask}" },
                "i.at != ''",
              ),
              button(SAID[language].plan, { say: "{i.ask}" }, "i.at == ''"),
            ]),
          ],
        },
      ],
    };
  },
  compare({ options, rows, urls: read }) {
    const { tables, parts } = pages(read);
    const cell = (text: string, more = {}) => ({ t: "text", text, ...more });
    return {
      tables: {
        head: { rows: [{ name: "", one: options[0], other: options[1] }] },
        found: {
          rows: rows.map(({ label, values: [one, other], best }) => ({
            name: label,
            one,
            other,
            best: best ?? -1,
          })),
        },
        ...tables,
      },
      groups: [
        {
          card: true,
          children: [
            {
              t: "list",
              of: "head",
              as: "i",
              child: {
                t: "equal",
                children: [
                  cell(" "),
                  cell("{i.one}", { strong: "true" }),
                  cell("{i.other}", { strong: "true" }),
                ],
              },
            },
            {
              t: "list",
              of: "found",
              as: "i",
              child: {
                t: "equal",
                children: [
                  cell("{i.name}", { size: "small", tone: "quiet" }),
                  cell("{i.one}", { strong: "i.best == 0" }),
                  cell("{i.other}", { strong: "i.best == 1" }),
                ],
              },
            },
          ],
        },
        ...(parts.length > 0 ? [{ children: parts }] : []),
      ],
    };
  },
  answer({ about, value, note, card, urls: read }, language) {
    const { tables, parts } = pages(read);
    // As wide as the large figures can be.
    const isShort =
      Array.from(value).reduce((sum, one) => sum + (/[ -~]/.test(one) ? 0.6 : 1), 0) <= 7;
    return {
      tables: {
        found: {
          rows: [{ name: about, value, why: note, ask: SAID[language].onCard(about, value) }],
        },
        ...tables,
      },
      groups: [
        {
          card: true,
          children: [
            {
              t: "list",
              of: "found",
              as: "i",
              child: {
                t: "stack",
                children: [
                  { t: "text", text: "{i.name}", size: "small", tone: "quiet" },
                  isShort
                    ? { t: "number", value: "{i.value}", huge: true }
                    : { t: "text", text: "{i.value}", size: "title" },
                  why,
                  ...(card ? [button(SAID[language].write, { say: "{i.ask}" })] : []),
                ],
              },
            },
            ...parts,
          ],
        },
      ],
    };
  },
  steps({ steps, urls: read }) {
    const { tables, parts } = pages(read);
    return {
      tables: { found: { rows: steps.map((name) => ({ name })) }, ...tables },
      state: { done: { per: "found", start: false } },
      groups: [
        {
          card: true,
          children: [
            {
              t: "list",
              of: "found",
              as: "i",
              child: {
                t: "row",
                children: [
                  { t: "check", bind: "done[i.id]" },
                  { t: "text", text: "{i.name}", fill: true },
                ],
              },
            },
          ],
        },
        ...(parts.length > 0 ? [{ children: parts }] : []),
      ],
    };
  },
};

const isObject = (it: unknown): it is Record<string, unknown> =>
  typeof it === "object" && it !== null && !Array.isArray(it);

function laid(block: Record<string, unknown>, language: Language): Design | string {
  const lay = <K extends Kind>(kind: K): Design | string => {
    const given = KINDS[kind].safeParse(block);
    return given.success
      ? LAID[kind](given.data as Given<K>, language)
      : given.error.issues
          .slice(0, 4)
          .map(({ path, message }) => `${path.join(".")}: ${message}`)
          .join("\n");
  };
  const { kind } = block;
  return typeof kind === "string" && Object.hasOwn(KINDS, kind)
    ? lay(kind as Kind)
    : `found の kind は ${Object.keys(KINDS).join("、")} のどれかです`;
}

/** An address that came from nowhere the person or Claude read is left out, so that nothing of theirs goes along in one. */
function withPages(block: Record<string, unknown>, isKnown: (url: string) => boolean) {
  if (!isObject(block["tables"])) return block;
  const tables = Object.entries(block["tables"]).map(([name, table]) => {
    if (!isObject(table) || !Array.isArray(table["rows"])) return [name, table];
    const rows = table["rows"].map((row: unknown) =>
      isObject(row) && row["url"] !== undefined
        ? { ...row, url: typeof row["url"] === "string" && isKnown(row["url"]) ? row["url"] : "" }
        : row,
    );
    return [name, { ...table, rows }];
  });
  return { ...block, tables: Object.fromEntries(tables) };
}

/** What Claude shows, as the iPhone draws it, or what Claude should mend. */
export function shown(
  input: Record<string, unknown>,
  language: Language,
  isKnown: (url: string) => boolean,
): { input: Record<string, unknown> } | { wrong: string } {
  const { blocks } = input;
  if (!Array.isArray(blocks)) return { input };
  const all: unknown[] = [];
  for (const [at, block] of blocks.entries()) {
    if (!isObject(block)) {
      all.push(block);
      continue;
    }
    const design = block["type"] === "found" ? laid(block, language) : block;
    if (typeof design === "string") return { wrong: `blocks[${at}]: ${design}` };
    all.push(withPages({ ...design, type: design === block ? block["type"] : "screen" }, isKnown));
  }
  return { input: { ...input, blocks: all } };
}
