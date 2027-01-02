// Draws a screen from what Claude wrote and the cards as they are now, and finds what should not be shown. Like the engine, whose functions it is given, the iPhone runs it without the word `export`.
const SMALL = ["check", "stepper", "icon"];
const HOLDERS = ["group", "row", "equal", "list", "scroll", "stack"];
/** What opens a page. Only the address of a row can be one, which the server has seen to. */
const PAGE = /^[a-z][A-Za-z_]*\.url$/;
const PARTS_THERE = [
  ...HOLDERS,
  ..."number text badge icon photo source map meter ratio bars pick check stepper slider field button".split(
    " ",
  ),
];
const KEYS = ["tables", "state", "groups"];
export const ICONS = "place bag book paper case gift pencil food star home music leaf".split(" ");
/** What a screen may be made of, so that one who is asked to mend it knows. */
const MOST_GROUPS = 12,
  MOST_ROWS = 300,
  PRESSES = 40,
  /** With 300 rows this is about half a second of the iPhone's time, which gives up on a script after five. */
  MOST_STEPS = 60_000;
/** In points, on a screen of 390. */
const INSIDE = 326,
  GAP = 12,
  LEAST = 72,
  /** In one of the cards that go by sideways. */
  CARD = 216;
const wideOf = (words, size) =>
  Array.from(String(words ?? "")).reduce(
    (sum, one) => sum + (/[\u0020-\u007e]/.test(one) ? 0.6 : 1),
    0,
  ) * size;

export function screensWith({
  begin,
  work,
  set,
  inputs,
  parts,
  pressed,
  stepsFor,
  traced,
  Unreadable,
}) {
  const no = (why) => {
    throw new Unreadable(why);
  };
  const isObject = (it) => typeof it === "object" && it !== null && !Array.isArray(it);

  /** What it is written as, before anything is worked out. */
  function checkShape(design) {
    if (!isObject(design)) no("screen は {tables, state, groups} です");
    for (const key of Object.keys(design))
      if (!KEYS.includes(key)) no(`screen に ${key} はありません。使えるのは ${KEYS.join("、")}`);
    const { tables = {}, state = {}, groups } = design;
    if (!isObject(tables) || !isObject(state)) no("tables と state は、名前と中身の組です");
    if (!Array.isArray(groups) || groups.length === 0) no("groups に、まとまりが 1 つ以上要ります");
    if (groups.length > MOST_GROUPS) no(`まとまりは ${MOST_GROUPS} 個までです`);
    for (const name of [...Object.keys(tables), ...Object.keys(state)])
      if (!/^[a-z][A-Za-z_]*$/.test(name)) no(`${name} は名前に使えません。英字だけにしてください`);
    for (const [name, held] of Object.entries(state))
      if (!isObject(held)) no(`state の ${name} は {start: 初めの値} の形です`);
    const isOwn = Object.values(tables).some((table) => table?.take?.url !== undefined);
    const look = (node, up) => {
      if (isOwn && (node?.page !== undefined || node?.do?.link !== undefined))
        no("カードの表に url がある時は、ページを開く部品は使えません");
      if (!isObject(node)) no("部品は {t: …} の形です");
      if (!PARTS_THERE.includes(node.t))
        no(`「${node.t}」という部品はありません。使えるのは ${PARTS_THERE.join("、")}`);
      if (node.as !== undefined && !/^[a-z][A-Za-z_]*$/.test(node.as))
        no(`as の ${node.as} は、英字だけにしてください`);
      const deep = up.at(-1)?.t;
      if (node.t === "group" && deep) no("まとまりの中に、まとまりは入れられません");
      if (["list", "scroll"].includes(node.t) && deep !== "group")
        no(`${node.t} は、まとまりのすぐ中に置きます`);
      if (["row", "equal"].includes(node.t) && !["group", "list"].includes(deep))
        no(`${node.t} の中に ${node.t} は入れられません`);
      if (deep !== "row" && SMALL.includes(node.t))
        no(`${node.t} は、名前と一緒に row の中に置きます`);
      if (deep !== "row" && node.t === "pick" && node.look === "circles")
        no("人を選ぶ pick は、名前と一緒に row の中に置きます");
      if (node.t === "icon" && !ICONS.includes(node.name))
        no(`${node.name} というアイコンはありません。使えるのは ${ICONS.join("、")}`);
      if (node.t === "photo" && !["wide", "square", "tiny", undefined].includes(node.shape))
        no("photo の shape は wide、square、tiny です");
      if (node.t === "list" && node.child === undefined)
        no("list には、1 件ごとの形の child が要ります");
      if (node.t === "scroll" && node.child === undefined)
        no("scroll には、1 件ごとの形の child が要ります");
      if (node.t === "map" && !["walk", "car", "transit", undefined].includes(node.by))
        no("map の by は walk、car、transit です");
      if (node.t === "stack" && !["list", "scroll"].includes(deep))
        no("stack は、list か scroll の child にします");
      if (deep === "stack" && HOLDERS.includes(node.t))
        no(`stack の中に ${node.t} は入れられません`);
      if (node.t === "scroll" && node.look === "cards" && node.child?.t !== "stack")
        no("look: cards の scroll の child は stack です");
      if (["photo", "source"].includes(node.t) && node.page !== undefined && !PAGE.test(node.page))
        no(`${node.t} の page は、行の url です(i.url)`);
      if (node.t === "source" && node.page === undefined) no("source には page が要ります");
      if (node.t === "button" && node.do?.add !== undefined) {
        if (!["もの", "予定"].includes(node.do.add)) no("do の add は「もの」か「予定」です");
        if (typeof node.do.name !== "string") no("do の add には name が要ります");
        if (node.do.link !== undefined && !/^\{[a-z][A-Za-z_]*\.url\}$/.test(node.do.link))
          no("do の link は、行の url です({i.url})");
      } else if (node.t === "button" && typeof node.do?.say !== "string")
        no("button の do は {say: 本人の次の言葉} です");
      if (node.t === "row") {
        const all = node.children ?? [];
        if (!Array.isArray(all) || all.length > 4) no("row に並べる部品は 4 つまでです");
        if (all.filter((child) => child?.fill === true).length !== 1)
          no("row では、fill: true の部品がちょうど 1 つ要ります");
      }
      if (node.t === "equal" && ![2, 3].includes(node.children?.length))
        no("equal に並べるのは 2 つか 3 つです");
      const inside = node.child !== undefined ? [node.child] : (node.children ?? []);
      if (!Array.isArray(inside)) no(`${node.t} の children は一覧です`);
      for (const child of inside) look(child, [...up, node]);
    };
    for (const group of groups) look({ ...group, t: group?.t ?? "group" }, []);
    if (groups.some((group) => group?.t !== undefined && group.t !== "group"))
      no("groups に並べるのは group だけです");
  }

  const viewOf = ({ groups }) => ({
    t: "column",
    children: groups.map((group) => ({ ...group, t: "group" })),
  });
  /** A holder with nothing in it says nothing. */
  const emptied = (node) => {
    if (!node?.children) return node;
    const children = node.children
      .map(emptied)
      .filter((child) => !child.children || child.children.length > 0);
    return { ...node, children };
  };
  const worldOf = (design, data, state) => {
    const fresh = begin(design.state, data);
    // What was pressed stays, as far as it is still there to be pressed.
    for (const [name, { all }] of Object.entries(fresh))
      for (const key of Object.keys(all))
        if (Object.hasOwn(state?.[name]?.all ?? {}, key)) all[key] = state[name].all[key];
    return { data, state: fresh };
  };
  const draw = (design, world) => emptied(work(viewOf(design), world));

  /** What doesn't fit, or stands out more than it may. */
  function faultsOn(view) {
    const found = new Set();
    const all = parts(view);
    if (all.filter(({ t, look }) => t === "button" && look === "main").length > 1)
      found.add("look: main のボタンは、1 画面に 1 つまでです");
    if (all.filter(({ huge }) => huge).length > 1)
      found.add("huge の数字は、1 画面に 1 つまでです");
    const sizeOf = (node, room) => {
      const numbers = node.huge ? 42 : 20;
      switch (node.t) {
        case "number":
          return Math.max(
            wideOf(node.text, numbers) + wideOf(node.unit, node.huge ? 19 : 14),
            wideOf(node.label, 14),
          );
        case "badge":
          return wideOf(node.text, 14) + 22;
        case "button":
          return wideOf(node.text, 14) + 32;
        case "photo":
          return node.shape === "square" ? 96 : 44;
        case "icon":
        case "check":
          return 28;
        case "stepper":
          return 88 + Math.max(40, wideOf(`${node.max}${node.unit}`, 16));
        case "pick":
          return node.look === "circles" ? node.options.length * 45 : 120;
        case "text":
          return Math.min(
            room,
            wideOf(node.text, node.size === "title" ? 20 : node.size === "small" ? 14 : 16),
          );
        default:
          return 80;
      }
    };
    const nameOf = (node) => node.text || node.label || node.t;
    for (const node of all) {
      if (node.t === "row") {
        const fixed = node.children.filter((child) => !child.fill);
        const left = INSIDE - fixed.reduce((sum, child) => sum + sizeOf(child, INSIDE) + GAP, 0);
        if (left < LEAST)
          found.add(
            `row に「${fixed.map(nameOf).join("」「")}」が入りきりません。部品を減らすか、短くしてください`,
          );
      }
      if (node.t === "equal")
        for (const child of node.children) {
          const most = node.children.length === 2 ? 8 : 5;
          if (child.t === "button" && [...child.text].length > most)
            found.add(
              `「${child.text}」は枠に入りません。equal のボタンは ${most} 文字までです。長い時は縦に置きます`,
            );
          else if (
            ["number", "badge"].includes(child.t) &&
            sizeOf(child) > (INSIDE - 8 * (node.children.length - 1)) / node.children.length
          )
            found.add(`「${nameOf(child)}」が equal の幅に入りません`);
        }
      if (node.look === "cards")
        for (const child of node.children.flatMap(({ children }) => children))
          if (child.t === "number" && sizeOf(child) > CARD)
            found.add(`「${nameOf(child)}」がカードの幅に入りません`);
      if (node.t === "number" && sizeOf(node) > INSIDE)
        found.add(`「${nameOf(node)}」が幅に入りません`);
      if (node.t === "button" && [...node.text].length > 18)
        found.add(`「${node.text}」はボタンに長すぎます`);
      if (node.t === "button" && !node.ready && !node.why)
        found.add(`「${node.text}」が押せない時の why がありません`);
      if (node.t === "pick" && node.look !== "circles" && node.options.length > 12)
        found.add("pick の選択肢は 12 個までです");
      if (["ratio", "bars"].includes(node.t) && node.items.length > 7)
        found.add(
          `${node.t} に ${node.items.length} 個は多すぎます。where で絞るか、name を大きなくくりにしてください`,
        );
    }
    return found;
  }

  /** The cards as they might be one day: none, many, and with long names. One that is written about by its id is always there. */
  function others(design, data) {
    const written = JSON.stringify([design.state ?? {}, design.groups]);
    const eachTable = (change) =>
      Object.fromEntries(
        Object.entries(data).map(([name, rows]) =>
          !Array.isArray(rows) ||
          // What was found on the web stays as it is.
          design.tables?.[name]?.rows !== undefined ||
          rows.some(({ id }) => written.includes(id))
            ? [name, rows]
            : [name, change(rows)],
        ),
      );
    return [
      { when: "1 件も無い時", changed: eachTable(() => []) },
      {
        when: "50 件の時",
        changed: eachTable((rows) =>
          rows.length === 0
            ? rows
            : Array.from({ length: Math.max(50, rows.length) }, (_, at) =>
                at < rows.length
                  ? rows[at]
                  : { ...rows[at % rows.length], id: `${rows[at % rows.length].id}_${at}` },
              ),
        ),
      },
      {
        when: "名前が長い時",
        changed: eachTable((rows) =>
          rows.map((row) => ({ ...row, name: "とても長い名前の付いた、駅前のお店と中庭" })),
        ),
      },
    ];
  }

  function press(design, data, found) {
    let world = worldOf(design, data);
    let seed = 7;
    const chance = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
    const used = new Set();
    const before = stepsFor(data);
    for (let turn = 0; turn <= PRESSES && stepsFor(data) - before < MOST_STEPS; turn++) {
      const view = draw(design, world);
      for (const fault of faultsOn(view)) found.add(fault);
      const all = inputs(view);
      for (const { bind, t, now, min, max } of all) {
        used.add(bind.name);
        if (turn === 0 && ["stepper", "slider"].includes(t) && (now < min || now > max))
          found.add(`${t} の ${bind.name} が ${now} から始まり、${min} から ${max} の外にあります`);
      }
      const one = all[Math.floor(chance() * all.length)];
      if (!one) break;
      world = set(world, one.bind, pressed(one, chance));
    }
    for (const name of Object.keys(design.state ?? {}))
      if (!used.has(name)) found.add(`state の ${name} を変える部品がありません`);
  }

  /** The one number at the head of a pocket, as a screen that has nothing else. */
  const screenOfTally = ({ label, value, unit }) => ({
    groups: [{ children: [{ t: "number", label, value: `{num(${value})}`, unit, huge: true }] }],
  });
  function checkTally(tally) {
    const words = (what, most) => {
      const it = tally[what];
      if (typeof it !== "string" || it.trim() === "" || it.length > most || /[{}]/.test(it))
        no(`${what} は ${most} 文字までの言葉です。{ } は使えません`);
    };
    const keys = ["label", "tables", "value", "unit", "how"];
    if (!isObject(tally) || Object.keys(tally).some((key) => !keys.includes(key)))
      no(`渡せるのは {${keys.join(", ")}} です`);
    words("label", 20);
    words("how", 100);
    words("value", 1000);
    if (tally.unit !== undefined) words("unit", 8);
    const tables = isObject(tally.tables) ? Object.keys(tally.tables) : [];
    if (tables.length === 0) no("tables が要ります。数は必ずカードから出します");
    for (const name of tables)
      if (!/^[a-z][A-Za-z_]*$/.test(name) || !new RegExp(`\\b${name}\\b`).test(tally.value))
        no(`tables の ${name} は、英字だけの名前にして、value の式で使ってください`);
  }

  return {
    /** What Claude should mend in the number at the head of a pocket. It may go over more rows than a screen shows. */
    faultsInTally(tally, data) {
      try {
        checkTally(tally);
      } catch (error) {
        if (!(error instanceof Unreadable)) throw error;
        return [error.message];
      }
      return this.faultsIn(screenOfTally(tally), data, Infinity);
    },
    /** That number as it stands now, with the ids of the cards it is made of and of those that lack what it takes. */
    tallied(tally, data) {
      try {
        const world = worldOf({}, data);
        const [group] = draw(screenOfTally(tally), world).children;
        const { counted, lacking } = traced(tally.value, world);
        return { text: group.children[0].text, counted, lacking };
      } catch (error) {
        if (!(error instanceof Unreadable)) throw error;
        return { failed: error.message };
      }
    },
    /** What Claude should mend, in words, or nothing. */
    faultsIn(design, data, most = MOST_ROWS) {
      const found = new Set();
      try {
        checkShape(design);
        for (const [name, rows] of Object.entries(data))
          if (Array.isArray(rows) && rows.length > most)
            no(`${name} が ${rows.length} 件あります。find で ${most} 件までに絞ってください`);
        press(design, data, found);
        if (draw(design, worldOf(design, data)).children.length === 0)
          found.add("今は 1 つも出るものがありません");
      } catch (error) {
        if (!(error instanceof Unreadable)) throw error;
        found.add(error.message);
      }
      if (found.size === 0)
        for (const { when, changed } of others(design, data))
          try {
            for (const fault of faultsOn(draw(design, worldOf(design, changed))))
              found.add(`${when}: ${fault}`);
          } catch (error) {
            if (!(error instanceof Unreadable)) throw error;
            found.add(`${when}: ${error.message}`);
          }
      return [...found].slice(0, 6);
    },
    /** The screen as it stands now, or why it can't be drawn. `pressed` is what `state` was after the last press. */
    drawn(design, data, state) {
      try {
        const world = worldOf(design, data, state);
        return { view: draw(design, world), state: world.state };
      } catch (error) {
        if (!(error instanceof Unreadable)) throw error;
        return { failed: error.message };
      }
    },
    set: (design, data, state, bind, now) => set(worldOf(design, data, state), bind, now).state,
  };
}
