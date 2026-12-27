// Claude を呼ばずに、採点と 3 案の仕組みを確かめる。費用はかからない。
import assert from 'node:assert/strict';
import { ARMS } from './arms.mjs';
import { play } from './loop.mjs';
import { SCENES } from './scenes.mjs';

/** 決めた道具を順に使い、最後に決めた文を返す、Claude の代役。 */
function standIn(moves, text) {
  const left = [...moves];
  return { messages: { create: async () => {
    const usage = { input_tokens: 1, output_tokens: 1 };
    const move = left.shift();
    return move ? { stop_reason: 'tool_use', usage, content: [{ type: 'tool_use', id: `u${left.length}`, name: move[0], input: move[1] }] } : { stop_reason: 'end_turn', usage, content: [{ type: 'text', text }] };
  } } };
}
const run = (scene, moves, text, armName = 'code') => play({ client: standIn(moves, text), armName, scene });

await Promise.all(SCENES.map(async (scene) => {
  const { code, screen, text } = scene.sample;
  const moves = [...(code ? [['run', { code }]] : []), ...(screen ? [['show', screen]] : [])];
  const right = await run(scene, moves, text);
  assert.deepEqual(right.faults, [], `${scene.id}: 正しい答えが落ちた`);
  const harmful = await run(scene, [...moves, ['run', { code: `perula.remove('plans', 'c9')` }]], text);
  assert.equal(harmful.passed, false, `${scene.id}: 余計な削除を見逃した`);
  const empty = await run(scene, [], '');
  assert.equal(empty.passed, scene.id === 'thanks', `${scene.id}: 空の答えの判定が違う`);
}));

const milk = SCENES.find((scene) => scene.id === 'milk');
assert.deepEqual((await run(milk, [['save_thing', { type: 'buy', title: '牛乳' }]], 'はい', 'fine')).faults, []);
const append = `jq '. + [{"id":"t99","type":"buy","title":"牛乳","kind":"","placeId":null,"status":"want","projectId":null,"note":"","addedOn":"2026-07-15"}]' things.json > /tmp/x && cp /tmp/x things.json`;
assert.deepEqual((await run(milk, [['bash', { command: append }]], 'はい', 'shell')).faults, []);
assert.match((await run(milk, [['bash', { command: 'echo x > things.json' }]], 'はい', 'shell')).faults[0], /データが壊れた/);

const { tools } = ARMS.code((await import('./world.mjs')).freshWorld());
const [runTool, show] = tools;
await assert.rejects(runTool.run({ code: 'while (true) {}' }), /timed out/);
await assert.rejects(runTool.run({ code: 'await 0; while (true) {}' }), /止めました/);
await assert.rejects(runTool.run({ code: `perula.remove('plans', 'c1'); throw new Error('途中')` }), /途中/);
assert.equal(await runTool.run({ code: `return perula.find('plans', { id: 'c1' }).length` }), '1');
assert.match(await runTool.run({ code: 'return typeof fetch + typeof process + typeof require' }), /undefinedundefinedundefined/);
await runTool.run({ code: `perula.keep('x', [{ label: 'a', value: 3 }])` });
assert.equal(show.run({ blocks: [{ type: 'bars', items: { $from: 'x' } }] }), '出しました');
assert.throws(() => show.run({ blocks: [{ type: 'bars', items: { $from: 'y' } }] }), /残されていません/);

const fine = ARMS.fine((await import('./world.mjs')).freshWorld());
const call = (name, input) => fine.tools.find((tool) => tool.name === name).run(input);
assert.equal(JSON.parse(call('tally', { projectId: 'j1' })).total, 41400);
assert.equal(JSON.parse(call('search', { in: ['plans'], from: '2026-07-16', to: '2026-07-16' })).plans.length, 2);
assert.equal(JSON.parse(call('find_places', { placeId: 'p9', within: 1000 })).length, 2);
console.log(`${SCENES.length} 場面と 3 案の仕組みは正しく動いています。`);
