/** カードは {id, fields}。値は 文字、数、真偽、日付や日時の文字、{額, 通貨}、{カード: id}、それらの配列。種類も項目も決めておかない。 */
export class PerulaError extends Error {}
export const typeOf = (value) => {
  if (Array.isArray(value)) return `${value.length > 0 ? typeOf(value[0]) : '何か'}の一覧`;
  if (typeof value === 'number' && Number.isFinite(value)) return '数';
  if (typeof value === 'boolean') return 'オンオフ';
  if (typeof value === 'string') return /^\d{4}-\d{2}-\d{2}$/.test(value) ? '日付' : /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value) ? '日時' : '文字';
  if (typeof value?.額 === 'number' && typeof value?.通貨 === 'string') return '金額';
  if (typeof value?.カード === 'string') return 'カード';
  throw new PerulaError(`${JSON.stringify(value)} は入れられません。文字、数、true/false、'2026-07-15'、'2026-07-15T10:00'、{額, 通貨}、{カード: id}、それらの配列のどれかです`);
};
const HOME = '入っている所';
const STEP = '増減';
/** 「卵 3個」のように、数を文字にしまったもの。 */
const HIDDEN = /^\D{1,20}?\s*(\d+(\.\d+)?\s*(個|本|枚|冊|g|kg|ml|L|杯|袋)|半分)$/;

/** どの中に、どの種類のカードが、どの項目を持って入っているか。使われている値から毎回求める。 */
export function shapes(world) {
  const groups = new Map();
  for (const { fields } of world.cards.filter((card) => card.fields.種類 !== STEP)) {
    const home = fields[HOME]?.カード ?? null;
    const key = `${home}|${fields.種類}`;
    const group = groups.get(key) ?? { home, kind: fields.種類, count: 0, fields: {} };
    group.count += 1;
    for (const [name, value] of Object.entries(fields)) if (![HOME, '種類', '名前'].includes(name)) group.fields[name] = typeOf(value);
    groups.set(key, group);
  }
  return [...groups.values()];
}

export function openPerula(world) {
  const at = (id) => {
    const card = world.cards.find((one) => one.id === id);
    if (!card) throw new PerulaError(`${id} というカードはありません`);
    return card;
  };
  const refs = (value) => (Array.isArray(value) ? value.flatMap(refs) : value?.カード ? [value.カード] : []);
  const steps = (id, name) => world.cards.filter(({ fields }) => fields.種類 === STEP && fields.もの.カード === id && (name === undefined || fields.名前 === name));
  /** 増えた、減ったを足した、いまの数で返す。 */
  const out = (card) => {
    const now = structuredClone({ id: card.id, ...card.fields });
    for (const { fields } of steps(card.id)) now[fields.名前] = (now[fields.名前] ?? 0) + fields.量;
    return now;
  };
  const homes = (id) => { const all = []; for (let up = at(id).fields[HOME]?.カード; up; up = at(up).fields[HOME]?.カード) all.push(up); return all; };
  return {
    find({ in: home, ...where } = {}) {
      if (home) at(home);
      return world.cards.filter((card) => card.fields.種類 !== STEP && (!home || homes(card.id).includes(home)) && Object.entries(where).every(([name, want]) => JSON.stringify(card.fields[name]) === JSON.stringify(want))).map(out);
    },
    get: (id) => out(at(id)),
    path: (id) => homes(id).map((up) => out(at(up))),
    pointing: (id) => { at(id); return world.cards.filter((card) => card.fields.種類 !== STEP && Object.entries(card.fields).some(([name, value]) => name !== HOME && refs(value).includes(id))).map(out); },
    put({ id, ...fields }) {
      const old = id === undefined ? null : at(id);
      if (!old && (!fields.種類 || !fields.名前)) throw new PerulaError('新しいカードには 種類 と 名前 が要ります');
      const next = { id: id ?? `c${world.next}`, fields: { ...old?.fields } };
      for (const [name, value] of Object.entries(fields)) {
        if (value === null || value === undefined) { delete next.fields[name]; continue; }
        typeOf(value);
        if (Array.isArray(value) && value.some((one) => HIDDEN.test(one))) throw new PerulaError(`「${name}」に数が文字で入っています。後で計算できるよう、1 つずつ別のカードにして、量を数、単位を文字の項目にしてください`);
        // 数え直した時は、それまでの増減はもう足さない。
        if (id !== undefined) world.cards = world.cards.filter((one) => !steps(id, name).includes(one));
        refs(value).forEach(at);
        next.fields[name] = structuredClone(value);
      }
      for (let up = next.fields[HOME]?.カード; up; up = at(up).fields[HOME]?.カード) if (up === next.id) throw new PerulaError('自分の中には入れられません');
      if (next.fields[HOME] && typeOf(next.fields[HOME]) !== 'カード') throw new PerulaError('入っている所 は {カード: id} です');
      const group = shapes({ cards: world.cards.filter((card) => card.id !== next.id) }).find((one) => one.home === (next.fields[HOME]?.カード ?? null) && one.kind === next.fields.種類);
      for (const [name, value] of Object.entries(next.fields)) {
        const known = group?.fields[name];
        if (known && known !== typeOf(value) && !(Array.isArray(value) && value.length === 0)) throw new PerulaError(`「${name}」は、ほかの「${next.fields.種類}」では${known}です。${typeOf(value)}は入れられません`);
      }
      if (old) world.cards[world.cards.indexOf(old)] = next; else { world.next += 1; world.cards.push(next); }
      return out(next);
    },
    /** いまの数に足す。1 回ずつ残るので、2 人が同時に変えても消えない。 */
    add(id, name, 量) {
      const card = at(id);
      if (typeOf(card.fields[name] ?? 0) !== '数' || typeOf(量) !== '数') throw new PerulaError('add は、数の項目に数を足します。減った時は負の数です');
      world.cards.push({ id: `c${world.next}`, fields: { 種類: STEP, 名前: name, もの: { カード: id }, 量 } });
      world.next += 1;
      return out(card);
    },
    remove(id) {
      const card = at(id);
      if (world.cards.some((one) => one.fields[HOME]?.カード === id)) throw new PerulaError(`「${card.fields.名前}」には中身があります。先に中身を移すか消してください`);
      world.cards = world.cards.filter((one) => one !== card);
      return { removed: card.fields.名前 };
    },
  };
}
