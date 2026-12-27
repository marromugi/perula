import type { Deed, Part, Screen, ScreenInput, Thing } from "../contract";

/**
 * broken: points at what isn't there, so it can't be shown. unknown: tells a fact the thing doesn't have, which the app
 * shows as unknown. clumsy: can be shown, but shouldn't be.
 */
export type Faults = { broken: string[]; unknown: string[]; clumsy: string[] };

const REFERENCE = /\{#(\d+)\.([^{}]+)\}/g;
const NAME = "name";
const DEEPEST = 8;
/** The app speaks as a friend does. */
const STIFF =
  /(です|ます|でした|ました|ましょう|ません|ください)(?=(?:よね|よ|ね|か|が|けど)?(?:[。、!！?？\s]|$))/;

export function faultsIn(
  screen: Pick<Screen, "view" | "buttons"> & Partial<Screen>,
  input: Pick<ScreenInput, "things" | "language">,
  now: string,
): Faults {
  const things = new Map(input.things.map((thing) => [thing.id, thing]));
  const given = plain(JSON.stringify([now, input]));
  const broken = new Set<string>();
  const unknown = new Set<string>();
  const clumsy = new Set<string>();
  const cards = new Set<string>();
  const ownNumbers: [string, string][] = [];
  const suggested = new Set<string>();

  const find = (id: string): Thing | undefined => {
    const thing = things.get(id);
    if (!thing) broken.add(`There is no #${id}`);
    return thing;
  };
  const checkWords = (
    words: string | undefined,
    { isStyled = true, areOwnNumbersFine = false } = {},
  ) => {
    if (words === undefined) return;
    for (const [, id = "", field = ""] of words.matchAll(REFERENCE)) {
      const thing = find(id);
      if (thing && field !== NAME && !thing.facts.some(({ name }) => name === field))
        unknown.add(`#${id} has no ${field}`);
    }
    const own = words.replace(REFERENCE, "");
    if (/[{}]|#\d/.test(own)) broken.add(`Not a reference the app can fill in: ${words}`);
    for (const { name } of input.things)
      if (name.length > 3 && own.includes(name))
        clumsy.add(`Write a thing's name by reference, not typed: ${words}`);
    if (!areOwnNumbersFine)
      for (const [number] of plain(own).matchAll(/\d{2,}/g))
        if (!given.includes(number)) ownNumbers.push([number, words]);
    if (isStyled && input.language === "ja" && STIFF.test(own)) clumsy.add(`Too stiff: ${words}`);
  };
  const checkDeed = (deed: Deed | undefined) => {
    switch (deed?.does) {
      case "open":
        find(deed.thing);
        break;
      case "page":
        if (find(deed.thing)?.hasPage === false) broken.add(`#${deed.thing} has no page`);
        break;
      case "route":
        for (const id of deed.things)
          if (find(id)?.hasPlace === false) broken.add(`#${id} has no place`);
        break;
      case "remove":
        deed.things.forEach(find);
        break;
      case "move": {
        const moved = deed.groups.flatMap((group) => group.things);
        moved.forEach(find);
        for (const { to } of deed.groups)
          if (to.includes("{#"))
            broken.add(`A group's name is kept as it is written, so it holds no reference: ${to}`);
        if (new Set(moved).size < moved.length) broken.add("One thing is moved into two groups");
        break;
      }
      case "plan": {
        const day = deed.at.slice(0, 10);
        const time = Date.parse(`${day}T00:00:00Z`);
        if (Number.isNaN(time) || new Date(time).toISOString().slice(0, 10) !== day)
          broken.add(`There is no such day: ${deed.at}`);
        if (deed.thing) find(deed.thing);
        checkWords(deed.title, { isStyled: false });
        break;
      }
      case "todo":
        if (deed.thing) find(deed.thing);
        checkWords(deed.title, { isStyled: false });
        break;
      case "say":
        checkWords(deed.words, { isStyled: false });
        break;
      case undefined:
    }
  };
  const checkPart = (part: Part, depth: number): void => {
    if (depth > DEEPEST) broken.add(`Nested more than ${DEEPEST} deep`);
    switch (part.part) {
      case "text":
      case "badge":
        checkWords(part.text);
        break;
      case "photo":
        find(part.of);
        break;
      case "map":
        for (const id of part.of)
          if (find(id)?.hasPlace === false) broken.add(`#${id} has no place`);
        break;
      case "button":
        checkWords(part.text);
        checkDeed(part.deed);
        break;
      case "choices":
        for (const option of part.options) checkWords(option, { areOwnNumbersFine: true });
        break;
      case "icon":
      case "meter":
      case "line":
        break;
      case "row":
        if (part.shares && part.shares.length !== part.children.length)
          broken.add("A row's shares and children differ in number");
        for (const child of part.children) checkPart(child, depth + 1);
        break;
      case "card":
        if (cards.has(part.id)) broken.add(`Two cards have the id ${part.id}`);
        cards.add(part.id);
        checkDeed(part.deed);
        for (const child of part.children) checkPart(child, depth + 1);
        break;
      case "column":
      case "grid":
      case "scroll":
        for (const child of part.children) checkPart(child, depth + 1);
    }
  };

  checkWords(screen.say);
  checkWords(screen.note);
  if (screen.focus) find(screen.focus);
  if (screen.view) checkPart(screen.view, 1);
  for (const { text, deed } of screen.buttons) {
    checkWords(text);
    checkDeed(deed);
  }
  const all = screen.view ? withParts(screen.view) : [];
  const deeds = [
    ...screen.buttons.map(({ deed }) => deed),
    ...all.flatMap((each) => ("deed" in each && each.deed ? [each.deed] : [])),
  ];
  // A day or an hour that a press would put in the calendar is Claude's to suggest.
  for (const deed of deeds)
    if (deed.does === "plan")
      for (const number of deed.at.match(/\d+/g) ?? []) suggested.add(number);
  for (const [number, words] of ownNumbers)
    if (!suggested.has(number))
      clumsy.add(
        `${number} is in nothing you were given. Leave it out unless you counted it: ${words}`,
      );
  for (const id of leftOut(deeds, all))
    clumsy.add(`#${id} stands in a group, but the move leaves it out`);
  const picked = all.filter(
    (each) =>
      each.part === "card" &&
      each.look === "picked" &&
      withParts(each).some(({ part }) => part === "photo"),
  );
  if (!screen.focus && picked.length === 1) clumsy.add("One is picked, so it is also the focus");
  return { broken: [...broken], unknown: [...unknown], clumsy: [...clumsy] };
}

/** What stands in the groups of a screen that sorts things, and would not go where it stands. */
function leftOut(deeds: Deed[], parts: Part[]): string[] {
  const inCards = parts.flatMap((part) => (part.part === "card" ? withParts(part) : []));
  const shown = inCards.flatMap((part) => {
    if (part.part === "photo") return [part.of];
    return part.part === "text"
      ? [...part.text.matchAll(REFERENCE)].flatMap(([, id, field]) =>
          id && field === NAME ? [id] : [],
        )
      : [];
  });
  return deeds.flatMap((deed) => {
    if (deed.does !== "move" || deed.groups.length < 2) return [];
    const moved = new Set(deed.groups.flatMap(({ things }) => things));
    return shown.filter((id) => !moved.has(id));
  });
}

function withParts(part: Part): Part[] {
  return "children" in part ? [part, ...part.children.flatMap(withParts)] : [part];
}

/** Half-width, and without the commas between thousands. */
const plain = (words: string) => words.normalize("NFKC").replace(/(?<=\d),(?=\d{3})/g, "");
