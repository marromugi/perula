import { fieldsFor } from './perula.mjs';

const DAYS = ['月', '火', '水', '木', '金', '土', '日'];

export const SHOW = {
  name: 'show',
  description: `言葉と部品を並べて返事をする。見た方が早いもの、選ぶもの、直すものがある時だけ使う。出すと返事はそこで終わるので、調べることは先に済ませる。
blocks に並べた順に出る。題は付けない。
{type:"words", text} 言葉。部品の前か後に、ひとこと
使える部品:
{type:"cards", ids:[...], fields?:[見せる項目]} カードを並べる。名前、写真、日付の書き方、絵文字、開く操作は iPhone が付ける。日時のあるカードは早い順に並ぶ
{type:"places", names:[...]} perula.nearby() で見つけた店を並べる。歩く時間は iPhone が付ける
{type:"times", items:[{at:"10:05", label:"珈琲店", note?:"11:00 まで"}]} 1 日の流れ。at は時刻だけ。何日もある予定は cards を使う
{type:"bars", items:[{label, value}], unit?} 量を比べる
{type:"weather", from, to} 天気。from と to は日付
{type:"check", items:["…"]} 印を付けられる一覧
{type:"choice", options:["…"], many?:true} 選んでもらう。押すと、その言葉が返事になる
{type:"edit", id, fields:[...]} いまあるカードの項目を、その場で直せる欄にする。ノートの日付や予算は、ノートの id で直す
{type:"new", kind, name, in?, fields} 新しいカードを、本人が直してから入れる欄
{type:"split", in: ノートの id, items:[{name, amount, who:"me"|"both"|人の id}]} 誰の分かを 1 つずつ直せる一覧。合計は iPhone が出す
{type:"routine", title, days:["木"], time:"21:00"} 定期的に知らせる頼みごとを、本人が直してから頼む欄
{type:"memories", ids:[...]} 覚えていること。1 つずつ忘れさせられる
{type:"location"} 「現在地を使う」ボタン。押すと iOS が許可を聞く
edit、new、split、routine は、本人が押した時に iPhone が保存する。出しただけでは何も変わっていない。`,
  input_schema: { type: 'object', properties: { blocks: { type: 'array', items: { type: 'object', properties: { type: { type: 'string' } }, required: ['type'] } } }, required: ['blocks'] },
};

const strings = (value) => Array.isArray(value) && value.length > 0 && value.every((item) => typeof item === 'string' && item !== '');
const day = (value) => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value);
const when = (card) => card.fields.日時 ?? card.fields.日付 ?? card.fields.期限 ?? '9999';

/** iPhone の役目。形を確かめ、名前と値を引き、並べる。 */
export function drawScreen(input, world) {
  if (!Array.isArray(input.blocks) || input.blocks.length === 0) throw new Error('blocks が要ります');
  if (input.blocks.every((block) => block?.type === 'words')) throw new Error('言葉だけなら、show を使わずに書いてください');
  const card = (id) => world.cards.find((c) => c.id === id) ?? (() => { throw new Error(`${JSON.stringify(id)} というカードはありません`); })();
  const check = (names, on) => { const known = fieldsFor(world, on); for (const name of names) if (name !== 'name' && !known[name]) throw new Error(`「${name}」という項目はありません`); };
  const DRAW = {
    words: (b) => typeof b.text === 'string' && b.text.trim() !== '' ? b : null,
    cards(b) {
      if (!strings(b.ids)) return null;
      const cards = b.ids.map(card);
      for (const c of cards) check(b.fields ?? [], c);
      const sorted = cards.every((c) => when(c) === '9999') ? cards : cards.toSorted((x, y) => when(x).localeCompare(when(y)));
      return { ...b, ids: sorted.map((c) => c.id), names: sorted.map((c) => c.name) };
    },
    places(b) {
      if (!strings(b.names)) return null;
      const places = b.names.map((name) => world.around.find((p) => p.name === name) ?? (() => { throw new Error(`${name} は、近くの店にありません`); })());
      return { ...b, minutes: world.location === 'using' ? places.map((p) => p.minutes) : null };
    },
    times: (b) => Array.isArray(b.items) && b.items.length > 0 && b.items.every((x) => /^\d{1,2}:\d{2}$/.test(x?.at) && typeof x.label === 'string') ? b : null,
    bars: (b) => Array.isArray(b.items) && b.items.length > 0 && b.items.every((x) => typeof x?.label === 'string' && typeof x.value === 'number') ? b : null,
    weather: (b) => day(b.from) && day(b.to) ? { ...b, days: Object.entries(world.weather).filter(([d]) => d >= b.from && d <= b.to) } : null,
    check: (b) => strings(b.items) ? b : null,
    choice: (b) => strings(b.options) && b.options.length > 1 ? b : null,
    edit(b) { if (!strings(b.fields)) return null; const c = card(b.id); check(b.fields, c); return { ...b, name: c.name, values: b.fields.map((name) => c.fields[name] ?? null) }; },
    new(b) { if (typeof b.kind !== 'string' || typeof b.name !== 'string') return null; if (b.in) card(b.in); check(Object.keys(b.fields ?? {}), { kind: b.kind, in: b.in ?? null, also: [] }); return b; },
    split(b) {
      if (!Array.isArray(b.items) || b.items.length === 0 || !b.items.every((x) => typeof x?.name === 'string' && typeof x.amount === 'number' && ['me', 'both', ...(card(b.in).people ?? [])].includes(x.who))) return null;
      const sum = (who) => b.items.reduce((all, x) => all + (x.who === who ? x.amount : x.who === 'both' ? x.amount / 2 : 0), 0);
      return { ...b, sums: Object.fromEntries(['me', ...card(b.in).people].map((who) => [who, sum(who)])) };
    },
    routine: (b) => typeof b.title === 'string' && strings(b.days) && b.days.every((d) => DAYS.includes(d)) && /^\d{2}:\d{2}$/.test(b.time) ? b : null,
    memories(b) { if (!strings(b.ids)) return null; return { ...b, texts: b.ids.map((id) => world.memories.find((m) => m.id === id)?.text ?? (() => { throw new Error(`${id} という覚えはありません`); })()) }; },
    location(b) { if (world.location === 'denied') throw new Error('位置は許可しないになっています。どのあたりで探すかを言葉で聞いてください'); return b; },
  };
  return { blocks: input.blocks.map((block, i) => {
    if (!Object.hasOwn(DRAW, block?.type)) throw new Error(`blocks[${i}]: 「${block?.type}」という部品はありません`);
    const drawn = DRAW[block.type](block);
    if (!drawn) throw new Error(`blocks[${i}]: ${block.type} の形が違います`);
    return drawn;
  }) };
}
