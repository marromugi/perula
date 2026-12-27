const TYPES = {
  text: (b) => typeof b.text === 'string',
  list: (b) => Array.isArray(b.items) && b.items.length > 0 && b.items.every((i) => typeof i?.title === 'string'),
  table: (b) => Array.isArray(b.columns) && Array.isArray(b.rows) && b.rows.every((r) => Array.isArray(r) && r.length === b.columns.length),
  bars: (b) => Array.isArray(b.items) && b.items.length > 0 && b.items.every((i) => typeof i?.label === 'string' && typeof i?.value === 'number'),
  buttons: (b) => Array.isArray(b.items) && b.items.length > 0 && b.items.every((i) => typeof i?.label === 'string'),
};
const SHAPES = `{type:"text", text} / {type:"list", items:[{title, detail?, button?}]} / {type:"table", columns:[...], rows:[[...]]} / {type:"bars", items:[{label, value}]} / {type:"buttons", items:[{label, say?}]}`;

export const showTool = (canBind) => ({
  name: 'show',
  description: `返事の下に画面を出す。選ぶ、比べる、一覧や内訳を見る時に使う。一言で済む返事には使わない。blocks の形: ${SHAPES}。button と say は、押すと本人の言葉として送られる文。${canBind ? 'run の中で perula.keep(名前, 値) で残した値は、items や rows などのどこにでも {"$from": "名前"} と書いて差し込める。' : ''}形が違えば誤りを返すので、直して出し直す。`,
  input_schema: { type: 'object', properties: { title: { type: 'string' }, blocks: { type: 'array', items: { type: 'object' } } }, required: ['blocks'] },
});

function bind(value, kept) {
  if (Array.isArray(value)) return value.map((item) => bind(item, kept));
  if (value === null || typeof value !== 'object') return value;
  if (typeof value.$from !== 'string') return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, bind(item, kept)]));
  if (!(value.$from in kept)) throw new Error(`${value.$from} は残されていません`);
  return kept[value.$from];
}

export function drawScreen(input, kept = {}) {
  const screen = bind(input, kept);
  if (!Array.isArray(screen.blocks) || screen.blocks.length === 0) throw new Error('blocks が要ります');
  for (const [index, block] of screen.blocks.entries()) {
    if (!TYPES[block?.type]) throw new Error(`blocks[${index}] の type が違います。形: ${SHAPES}`);
    if (!TYPES[block.type](block)) throw new Error(`blocks[${index}] (${block.type}) の形が違います。形: ${SHAPES}`);
  }
  return screen;
}
