// 作り物の世界。いまは 2026-07-15(水)10:00。ここにある使い方は、試す使い方と関わりがない。
export const NOW = '2026-07-15T10:00';
const cards = [];
const add = (id, 種類, 名前, home, fields = {}) => cards.push({ id, fields: { 種類, 名前, ...(home && { 入っている所: { カード: home } }), ...fields } });
add('me', '人', '私');
add('haru', '人', 'ハル');
add('n1', 'ノート', '家計簿');
[['スーパー', 3200, '2026-07-01'], ['定食', 980, '2026-07-03'], ['電車', 640, '2026-07-06']].forEach(([name, 額, 日付], i) => add(`e${i}`, '支払い', name, 'n1', { 払った額: { 額, 通貨: 'JPY' }, 日付 }));
add('n2', 'ノート', '行きたい店');
[['珈琲ひなた', 'カフェ'], ['麺処あおば', 'ごはん']].forEach(([name, 分類], i) => add(`s${i}`, '店', name, 'n2', { 分類 }));
export const freshWorld = () => structuredClone({ cards, next: 1 });
