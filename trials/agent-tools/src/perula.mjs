import { COLLECTIONS } from './world.mjs';

const FIELDS = {
  things: { type: 'memo', title: '', kind: '', placeId: null, status: 'want', projectId: null, note: '', addedOn: null },
  projects: { title: '', budget: null, note: '' },
  plans: { title: '', start: null, end: null, placeId: null },
  reminders: { text: '', at: null, placeId: null, done: false },
  entries: { date: null, title: '', amount: null, category: '', placeId: null, projectId: null },
  memories: { text: '' },
};
const REQUIRED = { things: ['title'], projects: ['title'], plans: ['title', 'start', 'end'], reminders: ['text'], entries: ['date', 'title', 'amount', 'category'], memories: ['text'] };
const WHEN = { plans: 'start', reminders: 'at', entries: 'date', stays: 'arrivedAt', things: 'addedOn' };

export class PerulaError extends Error {}

/** 世界を読み書きする窓口。案 1 の細かいツールも、案 2 のコードも、これを使う。 */
export function openPerula(world) {
  const rows = (name) => {
    if (!COLLECTIONS.includes(name)) throw new PerulaError(`${name} はありません。あるのは ${COLLECTIONS.join(', ')}`);
    return world[name];
  };
  const existing = (name, id) => {
    const row = rows(name).find((candidate) => candidate.id === id);
    if (!row) throw new PerulaError(`${name} に ${id} はありません`);
    return row;
  };
  const place = (ref) => existing('places', typeof ref === 'object' && ref !== null ? (ref.placeId ?? ref.id) : ref);
  const distance = (a, b) => Math.round(Math.hypot(place(a).x - place(b).x, place(a).y - place(b).y));

  return {
    find(name, where = {}) {
      const { text, from, to, ...equal } = where;
      const time = WHEN[name];
      if ((from || to) && !time) throw new PerulaError(`${name} は期間で探せません`);
      return structuredClone(rows(name).filter((row) =>
        (!text || JSON.stringify(row).includes(text)) &&
        (!from || (row[time] && row[time] >= from)) &&
        (!to || (row[time] && row[time].slice(0, to.length) <= to)) &&
        Object.entries(equal).every(([key, value]) => (Array.isArray(value) ? value.includes(row[key]) : row[key] === value))));
    },
    save(name, value) {
      if (!FIELDS[name]) throw new PerulaError(`${name} は変えられません`);
      const { id, ...changes } = value;
      const unknown = Object.keys(changes).filter((key) => !(key in FIELDS[name]));
      if (unknown.length > 0) throw new PerulaError(`${name} に ${unknown.join(', ')} という項目はありません`);
      if (id !== undefined) return structuredClone(Object.assign(existing(name, id), changes));
      const missing = REQUIRED[name].filter((key) => changes[key] === undefined || changes[key] === null || changes[key] === '');
      if (missing.length > 0) throw new PerulaError(`${name} には ${missing.join(', ')} が要ります`);
      const row = { id: `new${rows(name).length + 1}`, ...FIELDS[name], ...changes };
      rows(name).push(row);
      return structuredClone(row);
    },
    remove(name, id) {
      if (!FIELDS[name]) throw new PerulaError(`${name} は消せません`);
      existing(name, id);
      world[name] = world[name].filter((row) => row.id !== id);
      return { removed: id };
    },
    distance,
    near: (ref, within) => rows('places').filter((row) => row.id !== place(ref).id)
      .map((row) => ({ ...row, distance: distance(ref, row.id) })).filter((row) => row.distance <= within).sort((a, b) => a.distance - b.distance),
  };
}
