import { fieldsFor } from './perula.mjs';

export const SHOW = {
  name: 'show',
  description: `返事の下に画面を出す。並べる、比べる、選ぶ、直す時に使う。一言で済む返事には使わない。カードは id だけを渡す。名前、日付の書き方、並び順、開く操作は iPhone が付ける。画面に出したことは、文で繰り返さない。
blocks:
{type:"cards", ids:[...], as?:"list"|"table"|"calendar", fields?:[見せる項目], pick?:"one"|"many"} カードを並べる。本人が選ぶなら pick
{type:"edit", id, fields:[直せる項目]} いまあるカードの項目を、その場で直せる欄にする。直すと iPhone が保存する
{type:"new", kind, name?, in?, fields:{項目: 初めの値か null}} 新しいカードを、本人が確かめて足す欄
{type:"bars", items:[{label, value}], unit?} 量を比べる
{type:"text", text}
ids と items には、run で perula.keep(名前, 値) した値を {"$from":"名前"} で差し込める。`,
  input_schema: { type: 'object', properties: { title: { type: 'string' }, blocks: { type: 'array', items: { type: 'object' } } }, required: ['blocks'] },
};

const bind = (value, kept) => {
  if (Array.isArray(value)) return value.map((item) => bind(item, kept));
  if (value === null || typeof value !== 'object') return value;
  if (typeof value.$from === 'string') { if (!(value.$from in kept)) throw new Error(`${value.$from} は残されていません`); return kept[value.$from]; }
  return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, bind(item, kept)]));
};
const when = (card) => card.fields.日時 ?? card.fields.日付 ?? card.fields.期限 ?? '9999';

/** iPhone の役目。形を確かめ、名前と値を引き、並べる。 */
export function drawScreen(input, { world, kept }) {
  const screen = bind(input, kept);
  if (!Array.isArray(screen.blocks) || screen.blocks.length === 0) throw new Error('blocks が要ります');
  const card = (id) => world.cards.find((c) => c.id === id) ?? (() => { throw new Error(`${JSON.stringify(id)} というカードはありません。ids には id の文字だけを入れてください`); })();
  const check = (names, on) => { const known = fieldsFor(world, on); for (const name of names) if (name !== 'name' && !known[name]) throw new Error(`「${name}」という項目はありません`); };
  const drawn = screen.blocks.map((block, i) => {
    if (block?.type === 'text' && typeof block.text === 'string') return block;
    if (block?.type === 'bars' && Array.isArray(block.items) && block.items.length > 0 && block.items.every((x) => typeof x?.label === 'string' && typeof x?.value === 'number')) return { ...block, items: block.items.toSorted((a, b) => b.value - a.value) };
    if (block?.type === 'cards' && Array.isArray(block.ids) && block.ids.length > 0) {
      const cards = block.ids.map(card);
      for (const c of cards) check(block.fields ?? [], c);
      const sorted = cards.every((c) => when(c) === '9999') ? cards : cards.toSorted((a, b) => when(a).localeCompare(when(b)));
      return { ...block, ids: sorted.map((c) => c.id), names: sorted.map((c) => c.name) };
    }
    if (block?.type === 'edit' && Array.isArray(block.fields) && block.fields.length > 0) { const c = card(block.id); check(block.fields, c); return { ...block, names: [c.name], values: block.fields.map((name) => c.fields[name] ?? null) }; }
    if (block?.type === 'new' && block.fields && typeof block.fields === 'object') { check(Object.keys(block.fields), { kind: block.kind, in: block.in ?? null, also: [] }); return block; }
    throw new Error(`blocks[${i}] の形が違います`);
  });
  return { ...screen, blocks: drawn };
}
