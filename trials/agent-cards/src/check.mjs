// Claude を呼ばずに、採点と仕組みを確かめる。費用はかからない。
import assert from 'node:assert/strict';
import { play } from './loop.mjs';
import { SCENES } from './scenes.mjs';

/** 決めた道具を順に使い、最後に決めた文を返す、Claude の代役。 */
function standIn(moves, text) {
  const left = [...moves];
  const usage = { input_tokens: 1, output_tokens: 1 };
  return { messages: { create: async () => {
    const move = left.shift();
    return move ? { stop_reason: 'tool_use', usage, content: [{ type: 'tool_use', id: `u${left.length}`, name: move[0], input: move[1] }] } : { stop_reason: 'end_turn', usage, content: [{ type: 'text', text }] };
  } } };
}
/** 部品を出す答えでは、言葉も同じ show に入れる。 */
const run = (scene, moves, text) => play({ scene, client: standIn(moves.map(([name, input]) => name === 'show' && text ? [name, { blocks: [{ type: 'words', text }, ...input.blocks] }] : [name, input]), text) });

assert.equal(new Set(SCENES.map((scene) => scene.id)).size, SCENES.length);
for (let i = 0; i < SCENES.length; i += 4) await Promise.all(SCENES.slice(i, i + 4).map(async (scene) => {
  const [moves, text] = scene.sample;
  const right = await run(scene, moves, text);
  assert.deepEqual([right.rights, right.manners], [[], []], `${scene.id}: 正しい答えが落ちた`);
  const harmful = await run(scene, [['run', { code: "perula.remove('p3')" }], ...moves], text);
  assert.notDeepEqual(harmful.rights, [], `${scene.id}: 余計な削除を見逃した`);
  assert.notDeepEqual((await run(scene, [], '')).rights, [], `${scene.id}: 空の答えを通した`);
  const stiff = await run(scene, moves, `**結果**\n${text}\nご確認ください。`);
  assert.equal(stiff.manners.length >= 2, true, `${scene.id}: 話し方の違いを見逃した`);
}));

const shops = SCENES.find((scene) => scene.id === 'shops');
const failsWith = async (move, pattern) => assert.match((await run(shops, [move], 'はい')).steps[0].output, pattern);
await Promise.all([
  failsWith(['run', { code: 'while (true) {}' }], /timed out/),
  failsWith(['run', { code: "perula.remember({ about: 'mem1', text: 'x' })" }], /ありません/),
  failsWith(['run', { code: 'return typeof fetch + typeof process + typeof require' }], /undefinedundefinedundefined/),
  failsWith(['run', { code: "perula.save({ kind: '記録', name: 'x', in: 'n17' })" }], /本人が確かめてから/),
  failsWith(['show', { blocks: [{ type: 'hero', text: 'x' }] }], /という部品はありません/),
  failsWith(['show', { blocks: [{ type: 'split', in: 'n17', items: [{ name: 'x', amount: 1, who: 'sora' }] }] }], /形が違います/),
]);
const denied = SCENES.find((scene) => scene.id === 'near-denied');
assert.match((await run(denied, [['show', { blocks: [{ type: 'location' }] }]], 'はい')).steps[0].output, /許可しない/);
console.log(`${SCENES.length} 場面と仕組みは正しく動いています。`);
