// What Claude's `run` and `show` reach on the iPhone: everything the person keeps, as cards. The iPhone runs it without the word `export`, in a place that has nothing else. What must not get out is never given to it, since a script can reach all that is here.
/** What Claude did can't be done. Its message tells Claude what to do instead. */
export class Unusable extends Error {}
const no = (why) => {
  throw new Unusable(why);
};
const MOST_LETTERS = 12_000,
  MOST_MEMORY = 200;
/** Anything can be thrown, also what can't be put in words. */
const wordsOf = (error) => {
  try {
    return String(error?.message ?? error);
  } catch {
    return "言葉にできないものが投げられました";
  }
};
const cut = (words, most = MOST_LETTERS) =>
  words.length > most ? `${words.slice(0, most)}\n(長いので切りました)` : words;
const copy = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

const LATE = "run が終わった後です。終わるのを await で待ってください";
const DAY = /^\d{4}(-\d{2}(-\d{2})?)?$/,
  MOMENT = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/;
function typeOf(value) {
  if (Array.isArray(value)) return "一覧";
  if (typeof value === "number") return "数";
  if (typeof value === "boolean") return "オンオフ";
  if (typeof value === "string")
    return MOMENT.test(value) ? "日時" : /^\d{4}-\d{2}-\d{2}$/.test(value) ? "日付" : "文字";
  return value?.カード === undefined ? "金額" : "カード";
}

/**
 * Opens what the iPhone gives, in which ids are long. Claude is told short ones, and what is drawn has the long ones again.
 * `distanceOf` takes two long ids, and knows the places that are not told here.
 */
export function open(given, distanceOf) {
  let memories = copy(given.memories ?? []),
    made = 0;
  const long = new Map(given.cards.map(({ id }, index) => [`c${index + 1}`, id]));
  const short = new Map([...long].map(([mine, theirs]) => [theirs, mine]));
  const points = (value) => {
    if (Array.isArray(value)) return value.map(points);
    if (typeof value?.カード !== "string") return value;
    return { カード: short.get(value.カード) ?? null };
  };
  const cards = given.cards.map(({ id, kind, name, in: home, shown = [], fields }) => ({
    id: short.get(id),
    kind,
    name,
    in: short.get(home) ?? null,
    also: shown.flatMap((note) => short.get(note) ?? []),
    fields: Object.fromEntries(Object.entries(fields).map(([key, value]) => [key, points(value)])),
  }));
  const byId = new Map(cards.map((card) => [card.id, card]));
  const columns = new Map(given.cards.map((card) => [short.get(card.id), card.columns ?? []]));
  const about = (memory) => (memory.about === "me" ? "me" : (short.get(memory.about) ?? null));

  const get = (id) => byId.get(id) ?? no(`${JSON.stringify(id)} というカードはありません`);
  const isIn = (card, note) => {
    const seen = new Set();
    const next = [card];
    for (let at = next.pop(); at; at = next.pop()) {
      for (const id of [at.in, ...at.also]) {
        if (id === note) return true;
        if (id === null || seen.has(id)) continue;
        seen.add(id);
        next.push(byId.get(id));
      }
    }
    return false;
  };
  const isPart = (day, value) =>
    DAY.test(day) && typeof value === "string" && ["-", "T"].includes(value[day.length]);
  const compared = (value, wanted) => {
    // An amount is only like one in the same currency, or like a number, which names none.
    if (typeof value?.額 === "number") {
      if (typeof wanted === "number") return [value.額, wanted];
      return value.通貨 === wanted?.通貨 ? [value.額, wanted.額] : [];
    }
    const [is, want] = [value?.カード ?? value, wanted?.カード ?? wanted];
    return typeof is === typeof want ? [is, want] : [];
  };
  const fits = (value, wanted) => {
    if (Array.isArray(value)) return value.some((one) => fits(one, wanted));
    if (Array.isArray(wanted)) return wanted.some((one) => fits(value, one));
    if (wanted === null || wanted === undefined) return value === undefined;
    if (value === undefined) return false;
    if (typeof wanted !== "object" || wanted.額 !== undefined || wanted.カード !== undefined) {
      const [is, want] = compared(value, wanted);
      return is !== undefined && (is === want || (isPart(want, is) && is.startsWith(want)));
    }
    if (Object.keys(wanted).some((key) => key !== "from" && key !== "to"))
      no("絞り込みは、値か、値の配列か、{from, to} です");
    const isFrom = ([is, from]) => is !== undefined && is >= from;
    // The whole of the last day, month, or year is in it.
    const isUpTo = ([is, to]) =>
      is !== undefined && (is <= to || (isPart(to, is) && is.startsWith(to)));
    const [from, to] = [wanted.from ?? undefined, wanted.to ?? undefined];
    return (
      (from === undefined || isFrom(compared(value, from))) &&
      (to === undefined || isUpTo(compared(value, to)))
    );
  };
  /** The words a person sees on a card. */
  const wordsOn = (value) => {
    if (typeof value?.カード === "string") return byId.get(value.カード)?.name ?? "";
    if (typeof value !== "object" || value === null) return String(value ?? "");
    return Object.values(value).map(wordsOn).join("\n");
  };
  const known = new Set(cards.flatMap(({ fields }) => Object.keys(fields)));
  const checkField = (field) =>
    known.has(field) ||
    no(`「${field}」という項目を持つカードはありません。項目は ${[...known].join("、")}`);

  /** What one script can use. It puts what it changes in `changes`, until it is done. */
  const perulaFor = (changes, isDone) => ({
    find({ kind, in: note, text, ...where } = {}) {
      if (note !== undefined) get(note);
      const kinds = new Set(cards.map((card) => card.kind));
      for (const field of Object.keys(where)) if (field !== "name") checkField(field);
      const wanted = kind === undefined ? undefined : [kind].flat();
      if (wanted && !wanted.some((one) => kinds.has(one)))
        no(`種類「${wanted.join("、")}」のカードはありません。種類は ${[...kinds].join("、")}`);
      return copy(
        cards.filter(
          (card) =>
            (!wanted || wanted.includes(card.kind)) &&
            (note === undefined || isIn(card, note)) &&
            (text === undefined ||
              [card.name ?? "", ...Object.values(card.fields).map(wordsOn)].some((words) =>
                words.toLowerCase().includes(String(text).toLowerCase()),
              )) &&
            Object.entries(where).every(([key, want]) =>
              fits(key === "name" ? card.name : card.fields[key], want),
            ),
        ),
      );
    },
    get: (id) => copy(get(id)),
    total(list, field) {
      if (!Array.isArray(list)) no("total の 1 つ目は、カードの配列です");
      checkField(field);
      const sums = {};
      for (const { fields } of list) {
        const value = fields?.[field];
        const [amount, unit] = typeof value === "number" ? [value, ""] : [value?.額, value?.通貨];
        if (typeof amount === "number") sums[unit] = (sums[unit] ?? 0) + amount;
      }
      return sums;
    },
    distance: (one, other) =>
      distanceOf(...[one, other].map((id) => long.get(get(id).id))) ??
      no(`${one} か ${other} は、場所の分からないカードです`),
    visits({ from, to } = {}) {
      if (!given.visits) no("行った所を見ることは、本人がまだ許していません");
      return given.visits
        .filter((visit) => fits(visit.from, { from, to }))
        .map(({ card, ...visit }) => ({ ...visit, card: short.get(card) ?? null }));
    },
    memories: () => memories.map((memory) => ({ ...memory, about: about(memory) })),
    remember({ id, about: whose, text, ...rest } = {}) {
      if (isDone()) no(LATE);
      if (Object.keys(rest).length > 0 || typeof text !== "string" || !text.trim())
        no("remember には {about, text} か {id, text} を渡してください");
      if (text.length > MOST_MEMORY) no(`覚えることは ${MOST_MEMORY} 文字までです`);
      const words = text.trim();
      if (id !== undefined) {
        const old =
          memories.find((memory) => memory.id === id) ?? no(`${id} という覚えはありません`);
        old.text = words;
        changes.push({ does: "remember", id, about: old.about, text: words });
        return { id, about: about(old), text: words };
      }
      const theirs = whose === "me" ? "me" : long.get(get(whose).id);
      const same = memories.find((memory) => memory.about === theirs && memory.text === words);
      if (same) return { id: same.id, about: whose, text: words };
      do made += 1;
      while (memories.some((one) => one.id === `new${made}`));
      const memory = { id: `new${made}`, about: theirs, text: words };
      memories.push(memory);
      changes.push({ does: "remember", ...memory });
      return { id: memory.id, about: whose, text: words };
    },
    forget(id) {
      if (isDone()) no(LATE);
      if (!memories.some((memory) => memory.id === id)) no(`${id} という覚えはありません`);
      memories = memories.filter((memory) => memory.id !== id);
      changes.push({ does: "forget", id });
      return { forgot: id };
    },
  });

  let last = Promise.resolve();
  /** Runs what Claude wrote, one script after another. All of its changes are given back, or none. */
  const run = (code) => (last = last.then(() => runOne(code)));
  async function runOne(code) {
    const before = [copy(memories), made],
      changes = [],
      logs = [];
    let isDone = false;
    const say = (value) =>
      typeof value === "string" ? value : (JSON.stringify(value) ?? "undefined");
    const console = { log: (...values) => logs.push(values.map(say).join(" ")) };
    const told = () => (logs.length > 0 ? `\nlog:\n${logs.join("\n")}` : "");
    try {
      const Script = (async () => {}).constructor;
      const value = await new Script("perula", "console", code)(
        perulaFor(changes, () => isDone),
        console,
      );
      return { failed: false, output: cut(`${JSON.stringify(value) ?? "null"}${told()}`), changes };
    } catch (error) {
      [memories, made] = before;
      return { failed: true, output: cut(`誤り: ${wordsOf(error)}${told()}`), changes: [] };
    } finally {
      isDone = true;
    }
  }

  /** What there is, in few enough words to go along with every question. */
  function overview() {
    const isNote = (card) => card?.kind === "ノート";
    const inside = Map.groupBy(cards, (card) => (isNote(byId.get(card.in)) ? card.in : null));
    const seen = new Set();
    const label = ({ id, name }) => (name ? `${id}「${name}」` : id);
    const told = (whose) => {
      const all = memories.filter((memory) => about(memory) === whose).map(({ text }) => text);
      return all.length > 0 ? ` 覚えていること: ${all.join("、")}` : "";
    };
    const lines = (note, deep) => {
      if (seen.has(note.id)) return [];
      seen.add(note.id);
      const here = inside.get(note.id) ?? [];
      const own = columns.get(note.id).map(({ name, type }) => `${name}(${type})`);
      const count = here.filter((card) => !isNote(card)).length;
      return [
        `${"  ".repeat(deep)}- ${label(note)} ${count} 枚${note.fields.日付 ? ` 日付 ${note.fields.日付}` : ""}${own.length > 0 ? ` 欄: ${own.join("、")}` : ""}${told(note.id)}`,
        ...here.filter(isNote).flatMap((child) => lines(child, deep + 1)),
      ];
    };
    // Those in a circle are in none that stands at the top.
    const notes = [...(inside.get(null) ?? []), ...cards].filter(isNote);
    const kinds = [...Map.groupBy(cards, ({ kind }) => kind)].map(([kind, all]) => {
      const fields = new Map(
        all.flatMap((card) =>
          Object.entries(card.fields).map(([key, value]) => [key, typeOf(value)]),
        ),
      );
      return `- ${kind} ${all.length} 枚: ${[...fields].map(([key, type]) => `${key}(${type})`).join("、")}`;
    });
    const others = cards.filter((card) => !isNote(card) && told(card.id));
    // Each has room of its own, so that much of one never takes the place of another.
    return [
      cut(`本人(me)${told("me")}`, 5000),
      cut(["ノート:", ...notes.flatMap((note) => lines(note, 0))].join("\n"), 7000),
      cut(["種類と、使われている項目:", ...kinds].join("\n"), 4000),
      ...(others.length > 0
        ? [
            cut(
              [
                "ほかに覚えていること:",
                ...others.map((card) => `- ${label(card)}${told(card.id)}`),
              ].join("\n"),
              3000,
            ),
          ]
        : []),
    ].join("\n");
  }

  const isWords = (value) => typeof value === "string" && value.trim() !== "";
  const list = (value, each) => Array.isArray(value) && value.length > 0 && value.every(each);
  const whenOf = ({ fields }) => fields.始まる時 ?? fields.始まり ?? fields.日付 ?? "";
  const PARTS = {
    words: ({ text }) => isWords(text) && { text },
    cards({ ids, fields = [] }) {
      if (!list(ids, isWords) || !Array.isArray(fields)) return false;
      const all = [...new Set(ids)].map(get);
      for (const field of fields)
        if (!all.some((card) => Object.hasOwn(card.fields, field)))
          no(`「${field}」という項目は、どのカードにもありません`);
      const sorted = all.every(whenOf)
        ? all.toSorted(
            (one, other) => (whenOf(one) > whenOf(other)) - (whenOf(one) < whenOf(other)),
          )
        : all;
      return {
        cards: sorted.map(({ id, name, fields: values }) => ({
          id: long.get(id),
          name: name ?? "",
          facts: fields.flatMap((field) =>
            values[field] === undefined ? [] : { name: field, value: named(values[field]) },
          ),
        })),
      };
    },
    times: ({ items }) =>
      list(items, (it) => /^([01]?\d|2[0-3]):[0-5]\d$/.test(it?.at) && isWords(it.label)) && {
        items: items.map(({ at, label, note }) => ({ at, label, ...(isWords(note) && { note }) })),
      },
    bars: ({ items, unit }) =>
      list(items, (it) => isWords(it?.label) && Number.isFinite(it.value) && it.value >= 0) && {
        items: items.map(({ label, value }) => ({ label, value })),
        ...(isWords(unit) && { unit }),
      },
    check: ({ items }) => list(items, isWords) && { items },
    choice: ({ options }) =>
      list(options, isWords) && options.length > 1 && options.length <= 6 && { options },
    memories: ({ ids }) =>
      list(ids, isWords) && {
        memories: ids.map((id) => {
          const memory =
            memories.find((one) => one.id === id) ?? no(`${id} という覚えはありません`);
          return { id, text: memory.text, of: byId.get(about(memory))?.name ?? null };
        }),
      },
  };
  const named = (value) => {
    if (Array.isArray(value)) return value.map(named);
    return value?.カード === undefined ? value : (byId.get(value.カード)?.name ?? null);
  };

  /** Looks up what Claude only pointed at, or says why it can't be shown. */
  function show(input) {
    try {
      const blocks = input?.blocks;
      if (!Array.isArray(blocks) || blocks.length === 0) no("blocks が要ります");
      if (blocks.length > 12) no("blocks は 12 個までです");
      if (blocks.every((block) => block?.type === "words"))
        no("言葉だけなら、show を使わずに書いてください");
      return {
        blocks: blocks.map((block, index) => {
          const at = `blocks[${index}]`;
          if (!Object.hasOwn(PARTS, block?.type))
            no(`${at}: 「${block?.type}」という部品はありません`);
          const drawn = PARTS[block.type](block);
          return drawn ? { type: block.type, ...drawn } : no(`${at}: ${block.type} の形が違います`);
        }),
      };
    } catch (error) {
      if (!(error instanceof Unusable)) throw error;
      return { failed: error.message };
    }
  }
  return { run, show, overview };
}
