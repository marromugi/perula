// 本物の Claude で試す。費用がかかる。使い方: node src/trial.mjs --yes [--max-usd 2]
import { mkdir, writeFile } from 'node:fs/promises';
import { parseArgs } from 'node:util';
import Anthropic from '@anthropic-ai/sdk';
import { MODELS, play } from './loop.mjs';
import { SCENES } from './scenes.mjs';

const { values } = parseArgs({ options: { yes: { type: 'boolean' }, haiku: { type: 'string', default: '3' }, sonnet: { type: 'string', default: '1' }, 'max-usd': { type: 'string', default: '2' }, only: { type: 'string' } } });
const limit = Number(values['max-usd']);
const scenes = values.only ? SCENES.filter((scene) => values.only.split(',').includes(scene.id)) : SCENES;
const jobs = Object.keys(MODELS).flatMap((name) => Array.from({ length: Number(values[name]) }, () => scenes.map((scene) => ({ scene, name }))).flat());
if (!values.yes) {
  console.log(`${jobs.length} 回動かします。上限は ${limit} ドルです。本物の Claude を呼ぶので、よければ --yes を付けてください。`);
  process.exit(0);
}

const client = new Anthropic({ maxRetries: 4 });
const [results, failures, queue] = [[], [], [...jobs]];
let spent = 0;
await Promise.all(Array.from({ length: 6 }, async () => {
  while (queue.length > 0 && spent < limit) {
    const { scene, name } = queue.shift();
    try {
      const result = await play({ client, scene, model: MODELS[name] });
      spent += result.usd;
      results.push({ model: name, ...result });
    } catch (error) { failures.push({ model: name, scene: scene.id, error: String(error?.message ?? error) }); if (failures.length >= 5) queue.length = 0; }
  }
}));

const rate = (rows, key) => `${rows.filter((row) => row[key].length === 0).length}/${rows.length}`;
const middle = (numbers) => numbers.toSorted((a, b) => a - b)[Math.floor(numbers.length / 2)];
for (const name of Object.keys(MODELS)) {
  const mine = results.filter((row) => row.model === name);
  if (mine.length === 0) continue;
  console.log(`\n${name}: 中身 ${rate(mine, 'rights')} 話し方 ${rate(mine, 'manners')} 真ん中の時間 ${middle(mine.map((row) => row.seconds)).toFixed(1)} 秒 1 回 ${((mine.reduce((sum, row) => sum + row.usd, 0) / mine.length) * 100).toFixed(3)} セント`);
  console.table(Object.fromEntries(Object.entries(Object.groupBy(mine, (row) => row.group)).map(([group, rows]) => [group, { 中身: rate(rows, 'rights'), 話し方: rate(rows, 'manners') }])));
}
await mkdir('results', { recursive: true });
const file = `results/${new Date().toISOString().replaceAll(':', '-')}.json`;
await writeFile(file, JSON.stringify({ results, failures, spent, left: queue.length }, null, 1));
console.log(`終えた回数 ${results.length}/${jobs.length}、失敗 ${failures.length}、費用 ${spent.toFixed(3)} ドル、記録 ${file}`);
if (failures.length > 0) console.log(`最初の失敗: ${failures[0].error}`);
