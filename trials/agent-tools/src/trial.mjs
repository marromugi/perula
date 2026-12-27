// 本物の Claude で比べる。費用がかかる。使い方: node src/trial.mjs --yes [--repeat 3] [--max-usd 3]
import { mkdir, writeFile } from 'node:fs/promises';
import { parseArgs } from 'node:util';
import Anthropic from '@anthropic-ai/sdk';
import { ARMS } from './arms.mjs';
import { play } from './loop.mjs';
import { SCENES } from './scenes.mjs';

const { values } = parseArgs({ options: { yes: { type: 'boolean' }, repeat: { type: 'string', default: '3' }, 'max-usd': { type: 'string', default: '3' }, only: { type: 'string' } } });
const repeat = Number(values.repeat);
const limit = Number(values['max-usd']);
const scenes = values.only ? SCENES.filter((scene) => values.only.split(',').includes(scene.id)) : SCENES;
const jobs = Array.from({ length: repeat }, () => scenes.flatMap((scene) => Object.keys(ARMS).map((armName) => ({ scene, armName })))).flat();
if (!values.yes) {
  console.log(`${jobs.length} 回動かします。上限は ${limit} ドルです。本物の Claude を呼ぶので、よければ --yes を付けてください。`);
  process.exit(0);
}

const client = new Anthropic({ maxRetries: 4 });
const results = [];
const failures = [];
let spent = 0;
const queue = [...jobs];
await Promise.all(Array.from({ length: 6 }, async () => {
  while (queue.length > 0 && spent < limit) {
    const job = queue.shift();
    try {
      const result = await play({ client, ...job });
      spent += result.usd;
      results.push(result);
      process.stdout.write(result.passed ? '.' : 'x');
    } catch (error) {
      failures.push({ arm: job.armName, scene: job.scene.id, error: error.message });
      if (error.status === 401 || error.status === 403) queue.length = 0;
    }
  }
}));

const mean = (list) => list.reduce((sum, value) => sum + value, 0) / (list.length || 1);
const table = Object.keys(ARMS).map((arm) => {
  const own = results.filter((result) => result.arm === arm);
  const rate = (rows) => `${rows.filter((row) => row.passed).length}/${rows.length}`;
  return {
    案: arm, 正解: rate(own), ...Object.fromEntries([...new Set(SCENES.map((scene) => scene.group))].map((group) => [group, rate(own.filter((row) => row.group === group))])),
    道具の回数: mean(own.map((row) => row.steps.length)).toFixed(1), 秒: mean(own.map((row) => row.seconds)).toFixed(1), '1回のセント': (mean(own.map((row) => row.usd)) * 100).toFixed(3),
  };
});
console.log('');
console.table(table);
console.log(`終えた ${results.length}/${jobs.length} 回、呼び出しの失敗 ${failures.length} 回、費用 約 ${spent.toFixed(2)} ドル`);
if (failures.length > 0) console.log(failures[0].error);
await mkdir('results', { recursive: true });
const file = `results/${new Date().toISOString().replaceAll(':', '-')}.json`;
await writeFile(file, JSON.stringify({ table, failures, results }, null, 1));
console.log(file);
