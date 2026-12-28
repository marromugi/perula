// What Claude's `run` and `show` reach on the iPhone: everything the person keeps, as cards. The iPhone runs this file as it is, and nothing here goes out by itself.
/** What Claude did can't be done. Its message tells Claude what to do instead. */
export class Unusable extends Error {}
const no = (why) => {
  throw new Unusable(why);
};
const MOST_LETTERS = 12_000,
  MOST_IN_OVERVIEW = 16_000,
  MOST_MEMORY = 200;
const cut = (words, most = MOST_LETTERS) =>
  words.length > most ? `${words.slice(0, most)}\n(長いので切りました)` : words;
const copy = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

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
 * What was in a run that failed is not kept.
 */
export function open(given) {
  let memories = copy(given.memories ?? []),
    changes = [],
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
  const places = new Map(given.cards.map(({ id, at }) => [short.get(id), at]));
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
  const plain = (value) => (typeof value?.額 === "number" ? value.額 : (value?.カード ?? value));
  const fits = (value, wanted) => {
    if (Array.isArray(value)) return value.some((one) => fits(one, wanted));
    if (Array.isArray(wanted)) return wanted.some((one) => fits(value, one));
    if (wanted === null) return value === undefined;
    const [is, want] = [plain(value), plain(wanted)];
    if (typeof want !== "object")
      return is === want || (DAY.test(want) && String(is).startsWith(`${want}T`));
    if (is === undefined || is === null) return false;
    if (Object.keys(want).some((key) => key !== "from" && key !== "to"))
      no("絞り込みは、値か、値の配列か、{from, to} です");
    // The whole of the last day, month, or year is in it.
    const isUpTo = (to) =>
      typeof is === "string" ? is.slice(0, String(to).length) <= String(to) : is <= to;
    return (
      (want.from === undefined || is >= want.from) && (want.to === undefined || isUpTo(want.to))
    );
  };

  const perula = {
    find({ kind, in: note, text, ...where } = {}) {
      if (note !== undefined) get(note);
      const known = new Set(cards.flatMap(({ fields }) => Object.keys(fields)));
      const kinds = new Set(cards.map((card) => card.kind));
      const strange = Object.keys(where).find((key) => key !== "name" && !known.has(key));
      if (strange)
        no(`「${strange}」という項目を持つカードはありません。項目は ${[...known].join("、")}`);
      const wanted = kind === undefined ? undefined : [kind].flat();
      if (wanted && !wanted.some((one) => kinds.has(one)))
        no(`種類「${wanted.join("、")}」のカードはありません。種類は ${[...kinds].join("、")}`);
      return copy(
        cards.filter(
          (card) =>
            (!wanted || wanted.includes(card.kind)) &&
            (note === undefined || isIn(card, note)) &&
            (text === undefined ||
              `${card.name ?? ""}${JSON.stringify(card.fields)}`
                .toLowerCase()
                .includes(String(text).toLowerCase())) &&
            Object.entries(where).every(([key, want]) =>
              fits(key === "name" ? card.name : card.fields[key], want),
            ),
        ),
      );
    },
    get: (id) => copy(get(id)),
    total(list, field) {
      if (!Array.isArray(list)) no("total の 1 つ目は、カードの配列です");
      const sums = {};
      for (const { fields } of list) {
        const value = fields?.[field];
        const [amount, unit] = typeof value === "number" ? [value, ""] : [value?.額, value?.通貨];
        if (typeof amount === "number") sums[unit] = (sums[unit] ?? 0) + amount;
      }
      return sums;
    },
    distance(one, other) {
      const [from, to] = [one, other].map(
        (id) => places.get(get(id).id) ?? no(`${id} は場所の分からないカードです`),
      );
      const [a, b, c, d] = [from[0], to[0], from[1], to[1]].map(
        (degrees) => (degrees * Math.PI) / 180,
      );
      const half =
        Math.sin((b - a) / 2) ** 2 + Math.cos(a) * Math.cos(b) * Math.sin((d - c) / 2) ** 2;
      return Math.round(2 * 6_371_000 * Math.asin(Math.sqrt(half)));
    },
    visits({ from, to } = {}) {
      if (!given.visits) no("行った所を見ることは、本人がまだ許していません");
      return given.visits
        .filter((visit) => fits(visit.from, { ...(from && { from }), ...(to && { to }) }))
        .map(({ card, ...visit }) => ({ ...visit, card: short.get(card) ?? null }));
    },
    memories: () => memories.map((memory) => ({ ...memory, about: about(memory) })),
    remember({ id, about: whose, text, ...rest } = {}) {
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
      const memory = { id: `new${(made += 1)}`, about: theirs, text: words };
      memories.push(memory);
      changes.push({ does: "remember", ...memory });
      return { id: memory.id, about: whose, text: words };
    },
    forget(id) {
      if (!memories.some((memory) => memory.id === id)) no(`${id} という覚えはありません`);
      memories = memories.filter((memory) => memory.id !== id);
      changes.push({ does: "forget", id });
      return { forgot: id };
    },
  };

  /** Runs what Claude wrote. All of its changes are given back, or none. */
  async function run(code) {
    const before = [copy(memories), made],
      logs = [];
    const say = (value) =>
      typeof value === "string" ? value : (JSON.stringify(value) ?? "undefined");
    const console = { log: (...values) => logs.push(values.map(say).join(" ")) };
    const told = () => (logs.length > 0 ? `\nlog:\n${logs.join("\n")}` : "");
    changes = [];
    try {
      const Script = (async () => {}).constructor;
      const value = await new Script("perula", "console", code)(perula, console);
      return { failed: false, output: cut(`${JSON.stringify(value) ?? "null"}${told()}`), changes };
    } catch (error) {
      [memories, made] = before;
      return {
        failed: true,
        output: cut(`誤り: ${error?.message ?? error}${told()}`),
        changes: [],
      };
    }
  }

  /** What there is, in few enough words to go along with every question. */
  function overview() {
    const inside = Map.groupBy(cards, (card) => (byId.has(card.in) ? card.in : null));
    const told = (whose) => {
      const all = memories.filter((memory) => about(memory) === whose).map(({ text }) => text);
      return all.length > 0 ? ` 覚えていること: ${all.join("、")}` : "";
    };
    const lines = (note, deep) => {
      const here = inside.get(note.id) ?? [];
      const own = columns.get(note.id).map(({ name, type }) => `${name}(${type})`);
      const count = here.filter(({ kind }) => kind !== "ノート").length;
      return [
        `${"  ".repeat(deep)}- ${note.id}「${note.name}」${count} 枚${note.fields.日付 ? ` 日付 ${note.fields.日付}` : ""}${own.length > 0 ? ` 欄: ${own.join("、")}` : ""}${told(note.id)}`,
        ...here.filter(({ kind }) => kind === "ノート").flatMap((child) => lines(child, deep + 1)),
      ];
    };
    const notes = (inside.get(null) ?? []).filter(({ kind }) => kind === "ノート");
    const kinds = [...Map.groupBy(cards, ({ kind }) => kind)].map(([kind, all]) => {
      const fields = new Map(
        all.flatMap((card) =>
          Object.entries(card.fields).map(([key, value]) => [key, typeOf(value)]),
        ),
      );
      return `- ${kind} ${all.length} 枚: ${[...fields].map(([key, type]) => `${key}(${type})`).join("、")}`;
    });
    const others = cards.filter((card) => card.kind !== "ノート" && told(card.id));
    return cut(
      [
        `本人(me)${told("me")}`,
        ...others.map((card) => `${card.id}「${card.name}」${told(card.id)}`),
        "ノート:",
        ...notes.flatMap((note) => lines(note, 0)),
        "種類と、使われている項目:",
        ...kinds,
      ].join("\n"),
      MOST_IN_OVERVIEW,
    );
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
        if (!all.some((card) => field in card.fields))
          no(`「${field}」という項目は、どのカードにもありません`);
      const sorted = all.every(whenOf)
        ? all.toSorted((one, other) => (whenOf(one) < whenOf(other) ? -1 : 1))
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
