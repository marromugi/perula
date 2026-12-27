import { createHmac } from "node:crypto";
import { z } from "zod";
import type { SharedSpace } from "../link/space";
import { Key, open, seal } from "./sealed";

/** What the agent's token opens, and nothing else does. */
export type Pass = { person: string; space: string; key: string };

// As the iPhone writes them. What the person isn't told an agent sees, such as the day of a project, is left out here
// too, should an iPhone send it.
const Offer = z.object({ space: z.string(), key: Key, project: z.string(), name: z.string() });
const Change = z.object({
  item: z.string(),
  fields: z.record(z.string(), z.string().nullable()),
  stamp: z.object({ count: z.number(), by: z.string() }),
  at: z.number(),
});
type Change = z.infer<typeof Change>;
type Word = { text: string | null; stamp: Change["stamp"] };

export const FACTS = ["費用", "人数", "日時", "場所", "ひとこと"] as const;
const HOW: Record<string, string> = {
  written: "the page says so",
  said: "the person wrote it",
  guessed: "a guess",
  looked: "looked up on a map",
  agent: "an agent looked it up",
  told: "the person told an agent",
};
const isLater = (a: Change["stamp"], b: Change["stamp"]) =>
  a.count > b.count || (a.count === b.count && a.by > b.by);
/** The iPhone counts seconds from 2001. */
const now = () => Date.now() / 1000 - 978_307_200;

export type Thing = {
  id: string;
  project: string;
  name: string;
  kind?: string;
  link?: string;
  note?: string;
  facts: Record<string, { text: string; known: string }>;
  putInBy: "you" | "the person";
};
export type Draft = {
  name?: string;
  kind?: string;
  link?: string;
  note?: string;
  facts?: Partial<Record<(typeof FACTS)[number], string>>;
  isTold?: boolean;
};

/** Why a space takes nothing more. */
export type NotTaken = Exclude<Awaited<ReturnType<DurableObjectStub<SharedSpace>["put"]>>, "put">;
const uuidOf = (name: string) =>
  name.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, "$1-$2-$3-$4-$5");

/** One project the person shows, as the agent knows it. */
export class Shelf {
  private readonly items = new Map<string, Map<string, Word>>();
  private clock = 0;
  private constructor(
    private readonly space: DurableObjectStub<SharedSpace>,
    private readonly id: string,
    private readonly key: Buffer,
    private readonly person: string,
  ) {}

  /** Nothing once the person showed it to nobody. */
  static async read(
    space: DurableObjectStub<SharedSpace>,
    id: string,
    key: string,
    person: string,
  ): Promise<Shelf | undefined> {
    const shelf = new Shelf(space, id, Buffer.from(key, "base64"), person);
    const entries = await all(space, person);
    if (!entries) return undefined;
    for (const sealed of entries) {
      const change = Change.safeParse(open(sealed, shelf.key, `space ${id}`));
      if (change.success) shelf.take(change.data);
    }
    return shelf;
  }
  private take(change: Change): void {
    this.clock = Math.max(this.clock, change.stamp.count);
    const known = this.items.get(change.item) ?? new Map<string, Word>();
    this.items.set(change.item, known);
    for (const [field, text] of Object.entries(change.fields)) {
      const old = known.get(field);
      if (!old || isLater(change.stamp, old.stamp)) known.set(field, { text, stamp: change.stamp });
    }
  }
  private text(item: string, field: string): string | undefined {
    return this.items.get(item)?.get(field)?.text ?? undefined;
  }
  get name(): string {
    return this.text("project", "name") ?? "";
  }
  get things(): Thing[] {
    return [...this.items.keys()].flatMap((item) =>
      item.startsWith("item:") && this.text(item, "gone") === undefined ? [this.thing(item)] : [],
    );
  }
  private thing(item: string): Thing {
    const facts = FACTS.flatMap((name) => {
      const fact = this.text(item, `fact.${name}`);
      const [how = "", ...text] = fact?.split("|") ?? [];
      return fact ? [[name, { text: text.join("|"), known: HOW[how] ?? how }] as const] : [];
    });
    const optional = Object.fromEntries(
      (["kind", "link", "note"] as const).flatMap((field) => {
        const text = this.text(item, field);
        return text === undefined ? [] : [[field, text]];
      }),
    );
    return {
      id: item.slice(5).toLowerCase(),
      project: this.name,
      name: this.text(item, "name") ?? "",
      ...optional,
      facts: Object.fromEntries(facts),
      putInBy: this.text(item, "by") === this.person ? "you" : "the person",
    };
  }

  async add(drafts: Draft[]): Promise<Thing[] | NotTaken> {
    const items = drafts.map((draft) => {
      const fields = { ...fieldsOf(draft), about: "other", by: this.person };
      return { item: `item:${uuidOf(this.nameFor(fields)).toUpperCase()}`, fields };
    });
    return (await this.write(items)) ?? items.map(({ item }) => this.thing(item));
  }
  /** A fact said again stays with whoever said it first. */
  private says(item: string, field: string, text: string | null): boolean {
    const old = this.text(item, field) ?? null;
    return field.startsWith("fact.") ? wordsOf(old) === wordsOf(text) : old === text;
  }
  /** Nothing when it isn't there any more. */
  async change(id: string, draft: Draft): Promise<Thing | NotTaken | undefined> {
    const item = `item:${id.toUpperCase()}`;
    if (!this.items.has(item) || this.text(item, "gone") !== undefined) return undefined;
    const fields = Object.fromEntries(
      Object.entries(fieldsOf(draft)).filter(([field, text]) => !this.says(item, field, text)),
    );
    return (
      (Object.keys(fields).length > 0 ? await this.write([{ item, fields }]) : undefined) ??
      this.thing(item)
    );
  }
  private async write(
    what: { item: string; fields: Record<string, string | null> }[],
  ): Promise<NotTaken | undefined> {
    if (what.length === 0) return undefined;
    const names = what.map(({ item, fields }) => this.nameFor([item, fields]));
    const changes = what.map(({ item, fields }): Change => ({
      item,
      fields,
      stamp: { count: ++this.clock, by: this.person },
      at: now(),
    }));
    const put = await this.space.put(
      this.person,
      changes.map((change, index) => ({
        id: names[index] ?? "",
        sealed: seal(change, this.key, `space ${this.id}`),
      })),
    );
    if (put !== "put") return put;
    for (const change of changes) this.take(change);
    return undefined;
  }
  /** The same for the same words after the same history: sent twice at once, they stay one, since a space keeps an id once. */
  private nameFor(what: unknown): string {
    return createHmac("sha256", this.key)
      .update(JSON.stringify([this.id, this.clock, what]))
      .digest("hex")
      .slice(0, 32);
  }
}

const wordsOf = (fact: string | null) => fact?.slice(fact.indexOf("|") + 1);

function fieldsOf({ facts, isTold, ...draft }: Draft): Record<string, string | null> {
  const plain = Object.entries(draft).flatMap(([field, text]) =>
    text === undefined ? [] : [[field, text === "" ? null : text] as const],
  );
  const known = Object.entries(facts ?? {}).map(
    ([name, text]) =>
      [`fact.${name}`, text ? `${isTold ? "told" : "agent"}|${text}` : null] as const,
  );
  return Object.fromEntries([...plain, ...known]);
}

async function all(
  space: DurableObjectStub<SharedSpace>,
  person: string,
): Promise<string[] | undefined> {
  const sealed: string[] = [];
  for (let after = 0; ;) {
    const page = await space.read(person, after);
    if (!page || page.isEnded) return undefined;
    sealed.push(...page.entries.map((entry) => entry.sealed));
    if (!page.hasMore) return sealed;
    after = page.entries.at(-1)?.seq ?? after;
  }
}

/** Everything the person shows this agent now. Nothing once they ended it. */
export async function shelves(
  pass: Pass,
  spaceOf: (id: string) => DurableObjectStub<SharedSpace>,
): Promise<Shelf[] | undefined> {
  const words = await all(spaceOf(pass.space), pass.person);
  if (!words) return undefined;
  const key = Buffer.from(pass.key, "base64");
  const offers = words.flatMap((sealed) => {
    const offer = Offer.safeParse(open(sealed, key, `space ${pass.space}`));
    return offer.success ? [offer.data] : [];
  });
  const found = await Promise.all(
    [...new Map(offers.map((offer) => [offer.space, offer])).values()].map((offer) =>
      Shelf.read(spaceOf(offer.space), offer.space, offer.key.bytes, pass.person),
    ),
  );
  return found.filter((shelf) => shelf !== undefined);
}
