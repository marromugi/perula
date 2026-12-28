import { FIELDS, KINDS } from './world.mjs';

export class PerulaError extends Error {}
const SHAPE = {
  日付: (v) => typeof v === 'string' && /^\d{4}(-\d{2}(-\d{2})?)?$/.test(v),
  日時: (v) => typeof v === 'string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(v),
  金額: (v) => typeof v === 'number' || (typeof v?.額 === 'number' && typeof v?.通貨 === 'string'),
  数: (v) => typeof v === 'number', 文字: (v) => typeof v === 'string', オンオフ: (v) => typeof v === 'boolean',
  カード: (v, has) => typeof v === 'string' && has(v),
  欄: (v) => Array.isArray(v) && v.every((c) => typeof c?.name === 'string' && ['日付', '日時', '金額', '数', '文字', 'オンオフ', 'カード'].includes(c?.type)),
};
const HINT = { 日付: '2026-07-15 の形', 日時: '2026-07-15T10:00 の形', 金額: '数か {額, 通貨}', 数: '数', 文字: '文字', オンオフ: 'true か false', カード: '実在するカードの id', 欄: '[{name, type: 日付|日時|金額|数|文字|オンオフ|カード, perPerson?}]' };

/** 項目の型を知るための一覧。ノートの欄は、そのノートと中のノートで使える。 */
export function fieldsFor(world, card) {
  const found = { ...Object.fromEntries(Object.entries(FIELDS).map(([name, type]) => [name, { type }])) };
  const homes = [card.in, ...(card.also ?? []), card.kind === 'ノート' ? card.id : null];
  for (let home of homes) {
    while (home) {
      const note = world.cards.find((c) => c.id === home);
      for (const c of note?.fields.欄 ?? []) found[c.name] = { type: c.type, perPerson: c.perPerson === true };
      home = note?.in;
    }
  }
  return found;
}

export function openPerula(world) {
  const get = (id) => {
    const card = world.cards.find((c) => c.id === id);
    if (!card) throw new PerulaError(`${id} というカードはありません`);
    return card;
  };
  const has = (id) => world.cards.some((c) => c.id === id);
  const isInside = (card, note) => {
    if (card.also.includes(note)) return true;
    for (let home = card.in; home; home = get(home).in) if (home === note || get(home).also.includes(note)) return true;
    return false;
  };
  const fits = (value, want) => {
    if (Array.isArray(want)) return want.includes(value);
    if (want && typeof want === 'object') return value != null && (want.from === undefined || value >= want.from) && (want.to === undefined || String(value).slice(0, String(want.to).length) <= String(want.to));
    return value === want || (want === null && value === undefined);
  };
  const out = (card) => structuredClone(card);
  return {
    find({ kind, in: note, text, ...where } = {}) {
      if (kind && ![kind].flat().every((k) => KINDS.includes(k))) throw new PerulaError(`種類は ${KINDS.join('、')} のどれかです`);
      if (note) get(note);
      return world.cards.filter((c) => (!kind || [kind].flat().includes(c.kind)) && (!note || isInside(c, note)) &&
        (!text || `${c.name}${JSON.stringify(c.fields)}`.includes(text)) &&
        Object.entries(where).every(([key, want]) => fits(key === 'name' ? c.name : c.fields[key], want))).map(out);
    },
    get: (id) => out(get(id)),
    save({ id, kind, name, in: home, also, onlyMe, fields = {}, ...rest }) {
      if (Object.keys(rest).length > 0) throw new PerulaError(`${Object.keys(rest).join('、')} は fields の中に入れてください`);
      const old = id === undefined ? null : get(id);
      if (!old && (!KINDS.includes(kind) || !name)) throw new PerulaError(`新しいカードには kind(${KINDS.join('、')})と name が要ります`);
      const next = old ? out(old) : { id: `new${world.next}`, kind, name, in: null, also: [], onlyMe: false, fields: {} };
      if (kind) { if (!KINDS.includes(kind)) throw new PerulaError(`種類は ${KINDS.join('、')} のどれかです`); next.kind = kind; }
      if (name) next.name = name;
      if (home !== undefined) next.in = home;
      if (also !== undefined) next.also = also;
      if (onlyMe !== undefined) next.onlyMe = onlyMe;
      for (const note of [next.in, ...next.also].filter(Boolean)) if (get(note).kind !== 'ノート') throw new PerulaError(`${note} はノートではないので、中に入れられません`);
      for (let up = next.in; up; up = get(up).in) if (up === next.id) throw new PerulaError('自分の中には入れられません');
      const known = fieldsFor({ cards: [...world.cards.filter((c) => c.id !== next.id), { ...next, fields: { ...next.fields, ...fields } }] }, next);
      for (const [key, value] of Object.entries(fields)) {
        if (!known[key]) throw new PerulaError(`「${key}」という項目はありません。使えるのは ${Object.keys(known).join('、')}。新しい項目は、ノートの「欄」に足してください`);
        if (value === null) { delete next.fields[key]; continue; }
        if (known[key].perPerson) {
          const mine = typeof value === 'object' ? value.me : value;
          if (typeof value === 'object' && Object.entries(value).some(([who, v]) => who !== 'me' && v !== old?.fields[key]?.[who])) throw new PerulaError(`「${key}」は人ごとの項目で、変えられるのは自分(me)の分だけです`);
          if (!SHAPE[known[key].type](mine, has)) throw new PerulaError(`「${key}」は${HINT[known[key].type]}です`);
          next.fields[key] = { ...next.fields[key], me: mine };
        } else {
          if (!SHAPE[known[key].type](value, has)) throw new PerulaError(`「${key}」は${HINT[known[key].type]}です`);
          next.fields[key] = value;
        }
      }
      if (!old && next.kind === '記録' && next.in && get(next.in).people) throw new PerulaError(`「${get(next.in).name}」は共有のノートなので、記録は本人が確かめてから入ります。お金なら show の split、ほかは new で出してください`);
      if (old) world.cards[world.cards.indexOf(old)] = next; else { world.next += 1; world.cards.push(next); }
      return out(next);
    },
    remove(id) {
      const card = get(id);
      const inside = world.cards.filter((c) => c.in && isInside({ ...c, also: [] }, id));
      if (inside.length > 0) throw new PerulaError(`「${card.name}」には ${inside.length} 枚入っています。先に中身を移すか消してください`);
      world.cards = world.cards.filter((c) => c.id !== id);
      return { removed: card.name };
    },
    total(list, key) {
      const sums = {};
      for (const card of list) {
        const value = card.fields[key];
        if (value === undefined) continue;
        const [amount, unit] = typeof value === 'number' ? [value, 'JPY'] : [value.額, value.通貨];
        sums[unit] = (sums[unit] ?? 0) + amount;
      }
      return sums;
    },
    distance(a, b) {
      const [x, y] = [get(a), get(b)];
      if (!x.at || !y.at) throw new PerulaError('場所の分からないカードです');
      return Math.round(Math.hypot(x.at[0] - y.at[0], x.at[1] - y.at[1]));
    },
    /** 絵文字を付けた人か、絵文字で絞る。 */
    reacted({ by, emoji } = {}) {
      return world.cards.filter((c) => {
        const all = (c.reactions ?? []).filter((r) => emoji === undefined || r.emoji === emoji);
        return all.length > 0 && [by ?? []].flat().every((who) => all.some((r) => r.who === who));
      }).map(out);
    },
    remember({ id, about, text, ...rest }) {
      if (Object.keys(rest).length > 0 || typeof text !== 'string' || text === '') throw new PerulaError('remember には {id?, about, text} を渡してください');
      const old = id === undefined ? null : world.memories.find((m) => m.id === id);
      if (id !== undefined && !old) throw new PerulaError(`${id} という覚えはありません`);
      if (old) { old.text = text; return { ...old }; }
      if (!['ノート', '人', 'もの', '場所'].includes(get(about).kind)) throw new PerulaError('about は me か、ノート、人、もの、場所の id です');
      const made = { id: `mem${world.memories.length + 1}`, about, text };
      world.memories.push(made);
      return { ...made };
    },
    forget(id) {
      if (!world.memories.some((m) => m.id === id)) throw new PerulaError(`${id} という覚えはありません`);
      world.memories = world.memories.filter((m) => m.id !== id);
      return { forgot: id };
    },
    routines: () => structuredClone(world.routines),
    stopRoutine(id) {
      if (!world.routines.some((r) => r.id === id)) throw new PerulaError(`${id} という定期の頼みごとはありません`);
      world.routines = world.routines.filter((r) => r.id !== id);
      return { stopped: id };
    },
    weather(from, to = from) {
      return Object.entries(world.weather).filter(([day]) => day >= from && day <= to).map(([day, [sky, high]]) => ({ day, sky, high }));
    },
    nearby({ within } = {}) {
      if (world.location === 'ask') return { permission: 'まだ聞いていない', places: [] };
      if (world.location === 'denied') return { permission: '許可しない', places: [] };
      if (world.location === 'rough') return { permission: 'だいたいの場所だけ', places: world.around.map(({ minutes, ...place }) => place) };
      return { permission: '許可', places: structuredClone(world.around.filter((place) => within === undefined || place.minutes <= within)) };
    },
    visits: ({ from, to } = {}) => structuredClone(world.stays.filter((s) => (!from || s.from >= from) && (!to || s.from.slice(0, to.length) <= to))),
  };
}
