import { z } from "zod";
import { Button, Deed, Part, type Screen } from "../contract";
import { Call, Fields, Name, read, Unreadable, type Value } from "./syntax";

export type Drawn = Pick<Screen, "view" | "buttons">;

/** What each part takes, in the order it takes what is not named. */
const TAKES = new Map([
  ["Text", ["text", "size", "tone"]],
  ["Photo", ["of", "shape"]],
  ["Icon", ["name", "tone"]],
  ["Badge", ["text", "tone"]],
  ["Meter", ["value", "tone"]],
  ["Map", ["of"]],
  ["Line", []],
  ["Button", ["text", "variant", "action"]],
  ["Choices", ["options"]],
  ["Column", ["children", "gap"]],
  ["Row", ["children", "gap", "align", "shares"]],
  ["Grid", ["children", "columns", "gap"]],
  ["Scroll", ["children"]],
  ["Card", ["children", "id", "look", "state", "action"]],
]);
/** The only words some places take, so that one written in another's place still finds its own. */
const WORDS = new Map([
  ["size", ["huge", "title", "body", "small"]],
  ["tone", ["normal", "quiet", "accent", "warn"]],
  ["shape", ["hero", "wide", "square", "tiny"]],
  ["gap", ["none", "small", "medium", "large"]],
  ["align", ["top", "middle", "bottom"]],
  ["look", ["plain", "picked", "quiet"]],
  ["state", ["set", "tentative", "done"]],
  ["variant", ["primary", "secondary"]],
]);
const HOLDS_IDS = new Set(["of", "thing", "things", "id"]);
/** Names can stand for each other over and over. */
const MOST_VALUES = 3000;
const DEEPEST = 60;

/** Turns what stands between <a2ui> and </a2ui> into perula's parts, or throws Unreadable. */
export function draw(source: string): Drawn {
  const { names, nameless } = read(source);
  const root = names.get("root");
  const roots = root === undefined ? nameless : [root, ...nameless];
  if (roots.length === 0) throw new Unreadable("There is no root");
  return new Drawing(names).drawn(roots);
}

class Drawing {
  private readonly buttons = {
    primary: new Array<Drawn["buttons"][number]>(),
    secondary: new Array<Drawn["buttons"][number]>(),
  };
  private readonly cards = new Set<string>();
  private looked = 0;
  private depth = 0;

  constructor(private readonly names: Map<string, Value>) {}

  /** What stands beside the root without a name goes below it. */
  drawn(roots: Value[]): Drawn {
    const views = roots.map((each) => this.part(each)).filter((each) => each !== undefined);
    const view = views.length > 1 ? { part: "column", children: views } : views[0];
    return {
      ...(view !== undefined && { view: parsed(Part, view) }),
      buttons: [...this.buttons.primary, ...this.buttons.secondary],
    };
  }

  /** What to draw for a part. Nothing for a press that belongs below the piece, or for what held only that. */
  private part(value: Value): Record<string, unknown> | undefined {
    return this.within(() => this.partOf(value));
  }

  private partOf(value: Value): Record<string, unknown> | undefined {
    const it = this.known(value);
    if (typeof it === "string") return { part: "text", text: it };
    if (!(it instanceof Call)) throw new Unreadable("Only a part can be a child");
    const takes = TAKES.get(it.name);
    if (!takes) throw new Unreadable(`There is no part called ${it.name}`);
    const given = inPlace(
      it.name,
      it.values.map((each) => this.known(each)),
      it.named,
      takes,
    );
    const plain = Object.fromEntries(
      [...given]
        .filter(([key]) => key !== "children" && key !== "action")
        .map(([key, each]) => [key, this.plain(each, key)]),
    );
    const action = given.get("action");
    const own = {
      ...plain,
      part: it.name.toLowerCase(),
      ...(action !== undefined && { deed: this.deed(action) }),
    };
    switch (it.name) {
      case "Button":
        return this.button(own);
      case "Map":
        return { ...own, of: [plain["of"]].flat() };
      case "Card":
        return this.holding({ ...own, id: this.cardId(plain["id"]) }, given.get("children"));
      default:
        return takes.includes("children") ? this.holding(own, given.get("children")) : own;
    }
  }

  private holding(
    own: Record<string, unknown>,
    held: Value = [],
  ): Record<string, unknown> | undefined {
    const list = this.known(held);
    const all = (Array.isArray(list) ? list : [list]).map((each) => this.part(each));
    const children = all.filter((each) => each !== undefined);
    if (children.length === 0) return undefined;
    const { shares, ...rest } = own;
    const fits =
      children.length === all.length && Array.isArray(shares) && shares.length === children.length;
    // Without shares that fit, the children are as wide as each other, which beats showing nothing.
    return { ...rest, children, ...(fits && { shares }) };
  }

  private button({
    variant,
    ...button
  }: Record<string, unknown>): Record<string, unknown> | undefined {
    if (variant !== "primary" && variant !== "secondary") return button;
    this.buttons[variant].push(parsed(Button, button));
    return undefined;
  }

  /** Only tells the app which card it is, so a missing or repeated one is made up. */
  private cardId(given: unknown): string {
    let id = typeof given === "string" && given !== "" ? given : "card";
    for (let count = 2; this.cards.has(id); count += 1) id = `card-${count}`;
    this.cards.add(id);
    return id;
  }

  private deed(value: Value): Deed {
    const event = this.known(value);
    if (!(event instanceof Call) || event.name !== "Event")
      throw new Unreadable("An action is an Event");
    const [name = null, context = new Fields(new Map())] = event.values;
    const fields = this.known(context);
    if (!(fields instanceof Fields)) throw new Unreadable("An Event takes its name and {…}");
    return parsed(Deed, { ...this.fields(fields), does: this.plain(name, "does") });
  }

  private fields({ values }: Fields): Record<string, unknown> {
    return Object.fromEntries(
      [...values]
        .filter(([, each]) => each !== null)
        .map(([key, each]) => [key, this.plain(each, key)]),
    );
  }

  private plain(value: Value, key: string): unknown {
    return this.within(() => this.plainOf(value, key));
  }

  private plainOf(value: Value, key: string): unknown {
    const it = this.known(value);
    if (Array.isArray(it)) return it.map((each) => this.plain(each, key));
    if (it instanceof Fields) return this.fields(it);
    if (it instanceof Call) throw new Unreadable(`A part stands where ${key} belongs`);
    if (HOLDS_IDS.has(key) && (typeof it === "string" || typeof it === "number"))
      return String(it).replace(/^#/, "");
    return it;
  }

  private within<T>(look: () => T): T {
    this.depth += 1;
    if (this.depth > DEEPEST) throw new Unreadable("Too deep");
    const found = look();
    this.depth -= 1;
    return found;
  }

  private known(value: Value): Exclude<Value, Name> {
    let it: Value | undefined = value;
    for (;;) {
      this.looked += 1;
      if (this.looked > MOST_VALUES) throw new Unreadable("Too much");
      if (!(it instanceof Name)) return it;
      const { of }: Name = it;
      it = this.names.get(of);
      if (it === undefined) throw new Unreadable(`Nothing is called ${of}`);
    }
  }
}

/** Gives every value its key. */
function inPlace(
  part: string,
  values: Value[],
  named: Map<string, Value>,
  takes: string[],
): Map<string, Value> {
  const given = new Map<string, Value>();
  for (const [index, value] of values.entries()) {
    const own = takes[index];
    if (own === undefined) throw new Unreadable(`${part} takes ${takes.join(", ")}`);
    if (value === null) continue;
    const key = keyFor(
      value,
      own,
      takes.filter((each) => !given.has(each)),
    );
    if (!given.has(key)) given.set(key, value);
  }
  for (const [key, value] of named) {
    if (!takes.includes(key)) throw new Unreadable(`${part} has no ${key}`);
    given.set(key, value);
  }
  return new Map([...given].filter(([, value]) => value !== null));
}

/** Its own place, or, when it can't stand there, the first free one where it can. */
function keyFor(value: Value, own: string, free: string[]): string {
  return isFor(own, value, free) ? own : (free.find((key) => isFor(key, value, free)) ?? own);
}

function isFor(key: string, value: Value, free: string[]): boolean {
  const words = WORDS.get(key);
  if (words) return typeof value === "string" && words.includes(value);
  switch (key) {
    case "action":
      return value instanceof Call && value.name === "Event";
    case "columns":
      return typeof value === "number";
    case "shares":
      return Array.isArray(value);
    case "id":
      return (
        typeof value === "number" ||
        (typeof value === "string" && !free.some((other) => WORDS.get(other)?.includes(value)))
      );
    default:
      return true;
  }
}

function parsed<T>(schema: z.ZodType<T>, value: unknown): T {
  const result = schema.safeParse(value);
  if (!result.success) throw new Unreadable(z.prettifyError(result.error));
  return result.data;
}
