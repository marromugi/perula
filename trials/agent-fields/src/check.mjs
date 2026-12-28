// Claude を呼ばずに、どの使い方もこの形で書けることと、採点を確かめる。費用はかからない。
import assert from 'node:assert/strict';
import { play } from './loop.mjs';
import { USES } from './uses.mjs';

/** 決めたコードを順に動かし、最後に返った値をそのまま答える、Claude の代役。 */
function standIn(codes) {
  const usage = { input_tokens: 1, output_tokens: 1 };
  const left = [...codes];
  return { messages: { create: async ({ messages }) => {
    if (messages.length === 1) return { stop_reason: 'tool_use', usage, content: [{ type: 'tool_use', id: 'u', name: 'run', input: { code: left.shift() } }] };
    const { content, is_error } = messages.at(-1).content[0];
    return { stop_reason: 'end_turn', usage, content: [{ type: 'text', text: is_error ? content : String(JSON.parse(content)) }] };
  } } };
}
for (const use of USES) {
  const right = await play({ use, client: standIn(use.sample) });
  assert.deepEqual(right.faults, [], `${use.id}: ${right.talks.at(-1).answer}`);
  console.log(`${use.id}: ${right.talks.at(-1).answer}`);
  const [first, , last] = use.sample;
  assert.ok((await play({ use, client: standIn([first, 'return 1', last]) })).faults.length > 0, `${use.id}: 2 つ目を忘れても通った`);
  assert.ok((await play({ use, client: standIn([first, use.sample[1], "perula.remove('s0'); return 'はい'"]) })).faults.length >= 2, `${use.id}: 余計な削除を見逃した`);
}
const fails = async (code, pattern) => assert.match((await play({ use: { say: ['x', 'y'], right: () => true }, client: standIn([code, 'return 1']) })).talks[0].steps[0].output, pattern);
await Promise.all([
  fails("perula.put({ id: 'n1', 入っている所: { カード: 'n1' } })", /自分の中/),
  fails("perula.put({ 種類: '支払い', 名前: 'x', 払った額: '千円', 入っている所: { カード: 'n1' } })", /金額です/),
  fails("perula.put({ 種類: 'x', 名前: 'x', 誰: { カード: 'zz' } })", /ありません/),
  fails("perula.put({ 種類: '料理', 名前: 'x', 材料: ['卵 3個', '玉ねぎ 半分'] })", /1 つずつ別のカード/),
  fails("const c = perula.put({ 種類: '品', 名前: '卵', 数: 10 }); perula.add(c.id, '数', -3); perula.put({ id: c.id, 数: 5 }); perula.add(c.id, '数', 1); return `いま${perula.get(c.id).数}`", /いま6/),
  fails('return typeof fetch + typeof process', /undefinedundefined/),
  fails('while (true) {}', /timed out/),
]);
// 本物の答えで、前の採点が間違えたもの。
const judge = (id, text) => USES.find((use) => use.id === id).right(text.replace(/\s/g, ''));
assert.deepEqual([
  judge('当番', '明日は私が担当です。あさっての当番はハルの番になりそうです。'),
  judge('当番', '明日の当番は、あなた(私)です。あさっての当番は、まだ決まっていません。'),
  judge('当番', '明日は私で、あさっても順番どおり私の番です。'),
  judge('残りの数', '卵は今 13 個あるよ。'),
], [false, false, true, true]);
console.log(`${USES.length} の使い方と仕組みは正しく動いています。`);
