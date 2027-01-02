// Works out a screen from what Claude wrote, the data, and what was pressed so far. Nothing of Claude's is run as code: expressions go through the small reader below.
/** What was written can't be read or shown. Its message tells Claude what to mend. */
export class Unreadable extends Error {}
const BAD = (why) => {
  throw new Unreadable(why);
};

function tokens(source) {
  const found = [],
    pattern =
      /\s*(?:(\d+(?:\.\d+)?)|'([^']*)'|"([^"]*)"|(\$?[A-Za-z_][A-Za-z0-9_]*)|(==|!=|<=|>=|[-+*/%<>()[\],.]))/y;
  while (source.slice(pattern.lastIndex).trim()) {
    const at = pattern.lastIndex,
      m = pattern.exec(source);
    if (!m) BAD(`can't read "${source.slice(at)}" in ${source}`);
    found.push(
      m[1] !== undefined
        ? { n: Number(m[1]) }
        : m[2] !== undefined || m[3] !== undefined
          ? { s: m[2] ?? m[3] }
          : m[4]
            ? { w: m[4] }
            : { o: m[5] },
    );
  }
  return found;
}
const OVER = ["sum", "count", "max", "min", "names", "best"];
// What was read is kept only as long as the data it was read for.
const kept = new WeakMap();
const keptFor = (data) =>
  kept.get(data) ?? kept.set(data, { cache: new Map(), steps: 0, all: 0, parts: 0 }).get(data);
/** How much was worked out for this data so far. */
export const stepsFor = (data) => keptFor(data).all;
const MOST_STEPS = 500_000,
  MOST_VALUES = 5000,
  MOST_PARTS = 5000,
  MOST_LETTERS = 20_000,
  MOST_NESTED = 50,
  /** What writing one value into words takes, set against a step of working it out. */
  STEPS_TO_WRITE = 20;
function spend(data, steps) {
  const spent = keptFor(data);
  spent.all += steps;
  if ((spent.steps += steps) > MOST_STEPS)
    BAD("too much to work out; go over fewer tables at once");
}
const short = (words) => (words.length > MOST_LETTERS ? BAD("too many words in one place") : words);
export function read(source, { data }) {
  const { cache } = keptFor(data);
  if (typeof source === "number" || typeof source === "boolean") return ["lit", source];
  if (typeof source !== "string") BAD(`not an expression: ${JSON.stringify(source)}`);
  if (cache.has(source)) return cache.get(source);
  if (source.length > 2000) BAD("an expression is too long");
  const all = tokens(source);
  let at = 0,
    nested = 0;
  if (
    all.some(
      ({ o }) =>
        (nested += o === "(" || o === "[" ? 1 : o === ")" || o === "]" ? -1 : 0) > MOST_NESTED,
    )
  )
    BAD("an expression is nested too deep");
  const is = (o) => all[at]?.o === o;
  const need = (o) => {
    if (!is(o)) BAD(`expected ${o} in ${source}`);
    at++;
  };
  const chain = (next, ops) => () => {
    let left = next();
    while (all[at] && ops.includes(all[at].o ?? all[at].w)) {
      const op = all[at].o ?? all[at].w;
      at++;
      left = ["op", op, left, next()];
    }
    return left;
  };
  const atom = () => {
    const t = all[at++];
    if (!t) BAD(`${source} ends too early`);
    if (t.n !== undefined) return ["lit", t.n];
    if (t.s !== undefined) return ["lit", t.s];
    if (t.o === "-") return ["op", "-", ["lit", 0], dotted()];
    if (t.o === "(") {
      const inside = any();
      need(")");
      return inside;
    }
    if (t.o === "[") {
      const list = [];
      while (!is("]")) {
        list.push(any());
        if (is(",")) at++;
      }
      at++;
      return ["list", list];
    }
    if (!t.w) BAD(`unexpected ${t.o} in ${source}`);
    if (t.w === "not") return ["not", compare()];
    if (["true", "false", "null"].includes(t.w))
      return ["lit", { true: true, false: false, null: null }[t.w]];
    if (t.w[0] === "$") {
      const keys = [];
      if (is("[")) {
        at++;
        while (!is("]")) {
          keys.push(any());
          if (is(",")) at++;
        }
        at++;
      }
      return ["state", t.w.slice(1), keys];
    }
    if (is("(")) {
      at++;
      const args = [];
      while (!is(")")) {
        if (all[at]?.w && all[at + 1]?.w === "in") {
          args.push(["in", all[at].w, all[at + 2]?.w]);
          at += 3;
        } else args.push(any());
        if (is(",")) at++;
        else if (!is(")")) BAD(`expected , or ) in ${source}`);
      }
      at++;
      return ["call", t.w, args];
    }
    return ["name", t.w];
  };
  const dotted = () => {
    let it = atom();
    while (is(".")) {
      at++;
      it = ["field", it, all[at++]?.w];
    }
    return it;
  };
  const times = chain(dotted, ["*", "/", "%"]),
    plus = chain(times, ["+", "-"]),
    compare = chain(plus, ["==", "!=", "<", "<=", ">", ">="]),
    and = chain(compare, ["and"]),
    any = chain(and, ["or"]);
  const tree = any();
  if (at < all.length) BAD(`something is left over in ${source}`);
  cache.set(source, tree);
  return tree;
}

const DAY = 86_400_000;
/** The days since 1970 of a day or a time in words, such as 2026-12-24T18:00, or nothing where there is none. */
const dayOf = (x) => {
  if (x === null || x === undefined || x === "") return null;
  const day = Date.parse(`${String(x).slice(0, 10)}T00:00:00Z`);
  return Number.isNaN(day) ? BAD(`${JSON.stringify(x)} is no day`) : day / DAY;
};
const dated = (day) => new Date(day * DAY).toISOString().slice(0, 10);
const list = (x) => (Array.isArray(x) ? x : x === null || x === undefined || x === "" ? [] : [x]);
const number = (x) =>
  typeof x === "number" && Number.isFinite(x)
    ? x
    : typeof x === "boolean"
      ? Number(x)
      : x === null || x === ""
        ? 0
        : BAD(`${JSON.stringify(x)} is no number`);
/** Prices that were divided and added up again are this near to whole ones. */
const NEAR = 1e-6;
const same = (a, b) =>
  Array.isArray(a) && Array.isArray(b)
    ? a.length === b.length && a.every((x, i) => x === b[i])
    : typeof a === "number" && typeof b === "number"
      ? Math.abs(a - b) < NEAR
      : a === b;
const shown = (n, digits) =>
  n.toLocaleString("ja-JP", { maximumFractionDigits: digits, signDisplay: "negative" });
/** Whole parts that add up to the whole, the largest remainders first. */
export function shares(total, weights) {
  const all = weights.reduce((a, b) => a + b, 0);
  if (!all) return weights.map(() => 0);
  const exact = weights.map((w) => (total * w) / all),
    out = exact.map(Math.floor);
  let left = Math.round(total - out.reduce((a, b) => a + b, 0));
  for (const i of exact
    .map((x, i) => [x - out[i], i])
    .sort((a, b) => b[0] - a[0] || a[1] - b[1])
    .map((x) => x[1]))
    if (left > 0) {
      out[i]++;
      left--;
    }
  return out;
}

export function value(tree, world, names) {
  if (!Array.isArray(tree)) BAD("an expression lacks a part");
  spend(world.data, 1);
  const go = (t) => value(t, world, names),
    [kind, a, b, c] = tree;
  switch (kind) {
    case "lit":
      return a;
    case "list":
      return a.map(go);
    case "not":
      return !go(a);
    case "name":
      return Object.hasOwn(names, a)
        ? names[a]
        : Object.hasOwn(world.data, a)
          ? Array.isArray(world.data[a])
            ? BAD(`${a} is a table; use it as "x in ${a}"`)
            : world.data[a]
          : BAD(`nothing is called ${a}`);
    case "field": {
      const row = go(a);
      if (row === null || typeof row !== "object" || !Object.hasOwn(row, b)) BAD(`no field ${b}`);
      return row[b];
    }
    case "state":
      return at(world, a, b.map(go));
    case "op": {
      if (a === "and") return Boolean(go(b)) && Boolean(go(c));
      if (a === "or") return Boolean(go(b)) || Boolean(go(c));
      const x = go(b),
        y = go(c);
      if (a === "==") return same(x, y);
      if (a === "!=") return !same(x, y);
      if (a === "+" && (typeof x === "string" || typeof y === "string"))
        return short(
          [x, y]
            .map((z) =>
              z !== null && typeof z === "object"
                ? BAD("a row or a list can't be joined to words")
                : (z ?? ""),
            )
            .join(""),
        );
      const [m, n] = [number(x), number(y)];
      return {
        "+": m + n,
        "-": m - n,
        "*": m * n,
        "/": n === 0 ? 0 : m / n,
        "%": n === 0 ? 0 : ((m % n) + n) % n,
        "<": m < n - NEAR,
        "<=": m <= n + NEAR,
        ">": m > n + NEAR,
        ">=": m >= n - NEAR,
      }[a];
    }
    case "in":
      return BAD(`"${a} in ${b}" stands where it can't`);
    case "call":
      return call(a, b, world, names);
  }
}
/** Whether it asks for something of the row called `name` that the row doesn't have. */
const asksForNone = (tree, name, row) =>
  Array.isArray(tree) &&
  (tree[0] === "field" && tree[1]?.[0] === "name" && tree[1][1] === name
    ? (row[tree[2]] ?? "") === ""
    : tree.some((part) => asksForNone(part, name, row)));
/** Whether the row would be gone over if what it lacks were filled in. */
function might(tree, name, row, world, names) {
  const go = (part) => might(part, name, row, world, names);
  if (tree[0] === "op" && tree[1] === "and") return go(tree[2]) && go(tree[3]);
  if (tree[0] === "op" && tree[1] === "or") return go(tree[2]) || go(tree[3]);
  return asksForNone(tree, name, row) || Boolean(value(tree, world, names));
}
/** Works an expression out, and tells by their ids which rows went into it, and which are left out only for what they lack. */
export function traced(source, { data, state }) {
  const [counted, lacking] = [new Set(), new Set()];
  const world = {
    data,
    state,
    saw(row, isIn, isBlank) {
      if (isBlank) lacking.add(row.id);
      else if (isIn) counted.add(row.id);
    },
  };
  const result = value(read(source, world), world, {});
  for (const id of counted) lacking.delete(id);
  return { value: result, counted: [...counted], lacking: [...lacking] };
}
function rowsOf([, name, table], world, names) {
  if (!Object.hasOwn(world.data, table) || !Array.isArray(world.data[table]))
    BAD(`no table called ${table}`);
  spend(world.data, world.data[table].length);
  return world.data[table].map((row) => [row, { ...names, [name]: row }]);
}
function call(name, args, world, names) {
  if (name === "if")
    return value(value(args[0], world, names) ? args[1] : (args[2] ?? ["lit", ""]), world, names);
  if (name === "share") {
    const [total, over, weight, id] = args;
    if (over?.[0] !== "in" || !weight || !id) BAD("share is share(total, x in table, weight, id)");
    const rows = rowsOf(over, world, names),
      parts = shares(
        number(value(total, world, names)),
        rows.map(([, inside]) => Math.max(0, number(value(weight, world, inside)))),
      );
    const found = rows.findIndex(([row]) => row.id === value(id, world, names));
    return found < 0 ? BAD("share: no such id") : parts[found];
  }
  if (
    ["len", "count"].includes(name) &&
    args[0]?.[0] === "name" &&
    !Object.hasOwn(names, args[0][1]) &&
    Array.isArray(world.data[args[0][1]])
  ) {
    const all = world.data[args[0][1]];
    if (world.saw) for (const row of all) world.saw(row, true, false);
    return all.length;
  }
  if (name === "scale") {
    const [over, what, id] = args;
    if (over?.[0] !== "in" || !what || !id) BAD("scale is scale(x in table, what, id)");
    const rows = rowsOf(over, world, names),
      all = rows.map(([, inside]) => number(value(what, world, inside))),
      found = rows.findIndex(([row]) => row.id === value(id, world, names)),
      [low, high] = [Math.min(...all), Math.max(...all)];
    return found < 0
      ? BAD("scale: no such id")
      : high === low
        ? 0
        : (all[found] - low) / (high - low);
  }
  if (args[0]?.[0] === "in") {
    if (!OVER.includes(name)) BAD(`${name} doesn't go over a table`);
    const rows = rowsOf(args[0], world, names),
      where = name === "count" ? args[1] : args[2];
    const kept = where ? rows.filter(([, inside]) => value(where, world, inside)) : rows;
    if (world.saw) {
      const [as, isIn] = [args[0][1], new Set(kept.map(([row]) => row))];
      for (const [row, inside] of rows)
        world.saw(
          row,
          isIn.has(row),
          isIn.has(row)
            ? name !== "count" && asksForNone(args[1], as, row)
            : might(where, as, row, world, inside),
        );
    }
    if (name === "count") return kept.length;
    if (!args[1]) BAD(`${name} needs what to take of each row`);
    const got = kept.map(([, inside]) => value(args[1], world, inside));
    if (name === "names") return short(got.join("、"));
    if (name === "sum") return got.reduce((a, b) => a + number(b), 0);
    if (name === "best")
      return kept.length
        ? kept[got.map(number).reduce((top, x, i, all) => (x > all[top] ? i : top), 0)][0].id
        : null;
    return got.length ? Math[name](...got.map(number)) : 0;
  }
  if (name === "find") {
    const table = args[0]?.[1],
      id = value(args[1], world, names);
    return world.data[table]?.find?.((row) => row.id === id) ?? BAD(`find: no ${id} in ${table}`);
  }
  const v = args.map((x) => value(x, world, names));
  const clock = (m) => {
    const t = ((Math.round(number(m)) % 1440) + 1440) % 1440;
    return `${Math.floor(t / 60)}:${String(t % 60).padStart(2, "0")}`;
  };
  if (name === "yen" || name === "num") spend(world.data, STEPS_TO_WRITE);
  const own = {
    has: () => list(v[0]).includes(v[1]),
    len: () => list(v[0]).length,
    pos: () => list(v[0]).indexOf(v[1]) + 1,
    round: () => Math.round(number(v[0])),
    up: () => Math.ceil(number(v[0]) / (v[1] ?? 1) - 1e-9) * (v[1] ?? 1),
    down: () => Math.floor(number(v[0]) / (v[1] ?? 1) + 1e-9) * (v[1] ?? 1),
    max: () => Math.max(...v.map(number)),
    min: () => Math.min(...v.map(number)),
    abs: () => Math.abs(number(v[0])),
    yen: () => `${shown(Math.round(number(v[0])), 0)}円`,
    num: () => shown(number(v[0]), Math.min(20, Math.max(0, Math.round(number(v[1] ?? 1))))),
    time: () => clock(v[0]),
    month: () => String(v[0] ?? "").slice(0, 7),
    week: () => {
      const day = dayOf(v[0]);
      return day === null ? "" : dated(day - ((new Date(day * DAY).getUTCDay() + 6) % 7));
    },
    days: () => {
      const [from, to] = [dayOf(v[0]), dayOf(v[1])];
      return from === null || to === null ? 0 : to - from;
    },
    date: () => {
      const day = dayOf(v[0]);
      return day === null ? "" : dated(day).slice(5).split("-").map(Number).join("/");
    },
  };
  return Object.hasOwn(own, name) ? own[name]() : BAD(`no function called ${name}`);
}

export function begin(state = {}, data) {
  const out = {};
  let values = 0;
  for (const [name, { per = [], start = null, from, but = {}, ids }] of Object.entries(state)) {
    const tables = list(per);
    tables.forEach((t) => Array.isArray(data[t]) || BAD(`state ${name}: no table called ${t}`));
    if (ids && !Array.isArray(data[ids])) BAD(`state ${name}: no table called ${ids}`);
    values +=
      tables.reduce((many, t) => many * Math.max(1, data[t].length), 1) *
      (ids ? data[ids].length + 1 : 1);
    if (values > MOST_VALUES) BAD(`state ${name}: too many values`);
    const all = {},
      first = ids ? data[ids].map((r) => r.id) : start;
    const walk = (rest, keys, row) => {
      if (rest.length) return data[rest[0]].forEach((r) => walk(rest.slice(1), [...keys, r.id], r));
      const key = keys.join("|");
      if (from !== undefined && !(row && Object.hasOwn(row, from)))
        BAD(`state ${name}: no field ${from}`);
      all[key] = structuredClone(
        Object.hasOwn(but, key) ? but[key] : from !== undefined ? row[from] : first,
      );
    };
    walk(tables, [], null);
    for (const key of Object.keys(but))
      if (!Object.hasOwn(all, key)) BAD(`state ${name}: "but" names ${key}, which is not there`);
    out[name] = { depth: tables.length, all };
  }
  return out;
}
function at({ state }, name, keys) {
  const it = (Object.hasOwn(state, name) && state[name]) || BAD(`no state called ${name}`);
  if (it.depth !== keys.length)
    BAD(`$${name} takes ${it.depth} keys in [ ], and was given ${keys.length}`);
  const key = keys.join("|");
  return Object.hasOwn(it.all, key) ? it.all[key] : BAD(`$${name} has nothing for ${key}`);
}
export const fill = (text, world, names) =>
  short(
    String(text ?? "").replace(/\{([^{}]+)\}/g, (_, source) => {
      spend(world.data, STEPS_TO_WRITE);
      const v = value(read(source, world), world, names);
      if (
        v === undefined ||
        (typeof v === "number" && !Number.isFinite(v)) ||
        (v !== null && typeof v === "object")
      )
        BAD(`{${source}} can't be shown`);
      return v === null ? "" : typeof v === "number" ? shown(v, 2) : v;
    }),
  );

const HOLDS = ["column", "row", "card", "group", "equal", "scroll", "stack"],
  INPUTS = ["pick", "check", "stepper", "slider", "field", "mover"],
  SHOWS = ["text", "badge", "meter", "line", "icon", "number", "photo"],
  /** Rows put together by a word they share. */
  SUMS = ["ratio", "bars"];
/** The parts to draw right now, with every word and value worked out. */
export function work(node, world, names = {}, deep = 0) {
  if (!node || typeof node !== "object" || Array.isArray(node))
    BAD(`not a part: ${JSON.stringify(node)}`);
  const spent = keptFor(world.data);
  if (deep === 0) [spent.steps, spent.parts] = [0, 0];
  if (++spent.parts > MOST_PARTS) BAD("too many parts to draw");
  if (deep > 14) BAD("too deep");
  for (const word of [
    "tone",
    "size",
    "gap",
    "align",
    "look",
    "layout",
    "hint",
    "kind",
    "unit",
    "left",
    "right",
    "shape",
    "by",
  ])
    if (node[word] !== undefined && typeof node[word] !== "string") BAD(`${word} is a word`);
  if (node.grow !== undefined && typeof node.grow !== "number") BAD("grow is a number");
  if (["text", "badge"].includes(node.t) && node.text === undefined) BAD(`${node.t} without text`);
  if (node.t === "number" && node.value === undefined) BAD("number without value");
  if (node.t === "icon" && typeof node.name !== "string") BAD("icon without name");
  const ask = (source) => value(read(source, world), world, names),
    words = (text) => fill(text, world, names);
  if (node.if !== undefined && !ask(node.if)) return null;
  const { t } = node,
    base = {
      t,
      tone: node.tone,
      size: node.size,
      gap: node.gap,
      align: node.align,
      grow: node.grow,
      look: node.look,
      ...(node.fill === true && { fill: true }),
    };
  if (HOLDS.includes(t) && node.of === undefined)
    return {
      ...base,
      ...(node.title !== undefined && { title: words(node.title) }),
      ...(node.card === true && { card: true }),
      picked: node.picked !== undefined && Boolean(ask(node.picked)),
      children: (Array.isArray(node.children)
        ? node.children
        : BAD(`${t} without a list of children`)
      )
        .map((x) => work(x, world, names, deep + 1))
        .filter(Boolean),
    };
  if (["each", "list", "scroll"].includes(t)) {
    const as = node.as ?? BAD(`${t} without as`);
    let rows = rowsOf(["in", as, node.of], world, names);
    if (node.where !== undefined)
      rows = rows.filter(([, inside]) => value(read(node.where, world), world, inside));
    if (node.sort !== undefined) {
      const by = new Map(rows.map((r) => [r, value(read(node.sort, world), world, r[1])]));
      rows.sort((x, y) => {
        const [a, b] = [by.get(x), by.get(y)];
        return (a < b ? -1 : a > b ? 1 : 0) * (node.desc ? -1 : 1);
      });
    }
    return {
      ...base,
      t,
      layout: node.layout ?? "column",
      children: rows
        .map(([row, inside]) => {
          const it = work(node.child, world, inside, deep + 1);
          return it && { ...it, key: row.id };
        })
        .filter(Boolean),
    };
  }
  if (t === "button")
    return {
      ...base,
      text: words(node.text ?? BAD("button without text")),
      ready: node.when === undefined || Boolean(ask(node.when)),
      why: words(node.why),
      does: Object.fromEntries(
        Object.entries(node.do ?? BAD("button without do")).map(([k, v]) => [k, words(v)]),
      ),
    };
  if (SUMS.includes(t)) {
    const as = node.as ?? BAD(`${t} without as`);
    const inside = rowsOf(["in", as, node.of], world, names)
      .map(([, row]) => row)
      .filter((row) => node.where === undefined || value(read(node.where, world), world, row));
    const by = (source, row) =>
      value(read(source ?? BAD(`${t} without by or value`), world), world, row);
    if (node.sort !== undefined) {
      const at = new Map(inside.map((row) => [row, by(node.sort, row)]));
      inside.sort((x, y) => (at.get(x) > at.get(y)) - (at.get(x) < at.get(y)));
    }
    const sums = new Map();
    for (const row of inside) {
      const name = String(by(node.name, row) ?? "");
      sums.set(name, (sums.get(name) ?? 0) + number(by(node.value, row)));
    }
    const items = [...sums].map(([label, sum]) => ({ label, value: sum }));
    if (items.some((one) => one.value < 0)) BAD(`${t}: less than nothing can't be drawn`);
    return {
      ...base,
      unit: node.unit ?? "",
      items:
        t === "ratio"
          ? items.filter((one) => one.value > 0).sort((x, y) => y.value - x.value)
          : items,
    };
  }
  if (t === "map") {
    const as = node.as ?? BAD("map without as");
    const of = rowsOf(["in", as, node.of], world, names)
      .filter(([, row]) => node.where === undefined || value(read(node.where, world), world, row))
      .map(([{ id }]) => id);
    if (node.address === undefined) return { ...base, ids: of, by: node.by };
    // Somewhere that is no card yet, for the iPhone to find.
    const places = rowsOf(["in", as, node.of], world, names)
      .filter(([, row]) => node.where === undefined || value(read(node.where, world), world, row))
      .map(([{ name }, row]) => ({
        name: String(name ?? ""),
        address: String(value(read(node.address, world), world, row) ?? ""),
        ...(node.area !== undefined && {
          area: String(value(read(node.area, world), world, row) ?? ""),
        }),
      }));
    return { ...base, places };
  }
  if (t === "number")
    return {
      ...base,
      label: words(node.label),
      text: words(node.value),
      unit: node.unit ?? "",
      ...(node.huge === true && { huge: true }),
    };
  if (t === "photo" && node.page !== undefined)
    return {
      ...base,
      page: String(ask(node.page) ?? ""),
      name: words(node.name),
      shape: node.shape ?? "square",
    };
  if (t === "photo") return { ...base, id: ask(node.of), shape: node.shape ?? "square" };
  if (t === "source") return { ...base, page: String(ask(node.page) ?? "") };
  if (SHOWS.includes(t))
    return {
      ...base,
      name: node.name,
      ...(node.strong !== undefined && { strong: Boolean(ask(node.strong)) }),
      text: node.text === undefined ? undefined : words(node.text),
      value: t === "meter" ? Math.min(1, Math.max(0, number(ask(node.value)))) : undefined,
    };
  if (INPUTS.includes(t)) {
    const bound = read(
      `$${String(node.bind ?? BAD(`${t} without bind`)).replace(/^\$/, "")}`,
      world,
    );
    if (bound[0] !== "state") BAD(`${node.bind} is no state`);
    const keys = bound[2].map((k) => value(k, world, names)),
      now = at(world, bound[1], keys);
    const limit = (x, or) => (x === undefined ? or : number(ask(x)));
    const options =
      t === "pick"
        ? (node.options === undefined
            ? rowsOf(["in", "", node.from], world, {}).map(([{ id, name }]) => ({ id, name }))
            : Array.isArray(node.options)
              ? node.options
              : BAD(`pick ${node.bind}: options is a list`)
          ).map((o) => (o !== null && typeof o === "object" ? o : { id: o, name: String(o) }))
        : undefined;
    if (options?.some(({ id, name }) => typeof id !== "string" || typeof name !== "string"))
      BAD(
        `pick ${node.bind}: each option needs an id and a name in text. A stepper or a slider sets a number`,
      );
    if (options?.length === 0) BAD(`pick ${node.bind}: nothing to pick from`);
    if (t === "pick" && node.many !== true && Array.isArray(now))
      BAD(`pick ${node.bind}: starts as a list, but only one can be picked`);
    if (t === "pick" && node.many === true && !Array.isArray(now))
      BAD(`pick ${node.bind}: many needs a list to start with`);
    // One who is picked and not shown would drop out of the sums without a word.
    if (t === "pick")
      for (const id of list(now))
        if (!options.some((o) => o.id === id))
          BAD(`pick ${node.bind}: ${id} is picked, but is not among those to pick from`);
    if (["stepper", "slider"].includes(t) && typeof now !== "number")
      BAD(`${t} ${node.bind}: needs a number to start with`);
    const [min, max, step] = [limit(node.min, 0), limit(node.max, 99), limit(node.step, 1)];
    if (["stepper", "slider"].includes(t) && (step <= 0 || max < min))
      BAD(`${t} ${node.bind}: by ${step} from ${min} to ${max} can't be set`);
    if (t === "check" && typeof now !== "boolean")
      BAD(`check ${node.bind}: starts as true or false`);
    if (t === "mover" && !Array.isArray(now)) BAD(`mover ${node.bind}: needs a list of ids`);
    const id = t === "mover" ? ask(node.id) : undefined;
    if (t === "mover" && !now.includes(id)) BAD(`mover ${node.bind}: ${id} is not in the list`);
    return {
      ...base,
      bind: { name: bound[1], key: keys.join("|") },
      now,
      options,
      many: node.many === true,
      text: words(node.text),
      hint: node.hint,
      kind: node.kind,
      unit: node.unit ?? "",
      min,
      max,
      step,
      id,
      left: node.left,
      right: node.right,
    };
  }
  return BAD(`no part called ${t}`);
}
export const set = (world, { name, key }, now) => ({
  ...world,
  state: {
    ...world.state,
    [name]: { ...world.state[name], all: { ...world.state[name].all, [key]: now } },
  },
});
export const inputs = (node) =>
  !node ? [] : [...(node.bind ? [node] : []), ...(node.children ?? []).flatMap(inputs)];
export const parts = (node) => (!node ? [] : [node, ...(node.children ?? []).flatMap(parts)]);
/** Something a person could do to it. */
export function pressed(input, chance = Math.random) {
  const one = (all) => all[Math.floor(chance() * all.length)];
  switch (input.t) {
    case "check":
      return !input.now;
    case "pick": {
      const id = one(input.options).id;
      return !input.many
        ? id
        : input.now.includes(id)
          ? input.now.filter((x) => x !== id)
          : [...input.now, id];
    }
    case "stepper":
    case "slider":
      return Math.min(
        input.max,
        input.min +
          Math.floor(chance() * (Math.floor((input.max - input.min) / input.step) + 1)) *
            input.step,
      );
    case "field":
      return input.kind === "number" ? Math.floor(chance() * 5000) : one(["", "あ"]);
    case "mover": {
      const from = input.now.indexOf(input.id),
        to = from + one([-1, 1]),
        all = [...input.now];
      if (to >= 0 && to < all.length) [all[from], all[to]] = [all[to], all[from]];
      return all;
    }
  }
}
