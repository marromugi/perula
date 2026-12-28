// 本物の Claude で試す。費用がかかる。使い方: node src/trial.mjs --yes [--times 3] [--max-usd 0.5]
import { mkdir, writeFile } from 'node:fs/promises';
import { parseArgs } from 'node:util';
import Anthropic from '@anthropic-ai/sdk';
import { play } from './loop.mjs';
import { USES } from './uses.mjs';

const { values } = parseArgs({ options: { yes: { type: 'boolean' }, times: { type: 'string', default: '3' }, 'max-usd': { type: 'string', default: '0.5' } } });
const limit = Number(values['max-usd']);
const queue = Array.from({ length: Number(values.times) }, () => USES).flat();
const total = queue.length;
if (!values.yes) {
  console.log(`${total} 通り(会話 ${total * 3} 回)動かします。上限は ${limit} ドルです。本物の Claude を呼ぶので、よければ --yes を付けてください。`);
  process.exit(0);
}
const client = new Anthropic({ maxRetries: 4 });
const [results, failures] = [[], []];
let spent = 0;
await Promise.all(Array.from({ length: 6 }, async () => {
  while (queue.length > 0 && spent < limit) {
    const use = queue.shift();
    try { const result = await play({ client, use }); spent += result.usd; results.push(result); } catch (error) {
      failures.push({ use: use.id, error: String(error?.message ?? error) });
      if (failures.length >= 3) queue.length = 0;
    }
  }
}));
const right = (rows) => `${rows.filter((row) => row.faults.length === 0).length}/${rows.length}`;
console.table(Object.fromEntries(Object.entries(Object.groupBy(results, (row) => row.use)).map(([use, rows]) => [use, { 正しい: right(rows), 誤り: [...new Set(rows.flatMap((row) => row.faults))].join('、') }])));
await mkdir('results', { recursive: true });
const file = `results/${new Date().toISOString().replaceAll(':', '-')}.json`;
await writeFile(file, JSON.stringify({ results, failures, spent, left: queue.length }, null, 1));
console.log(`正しい ${right(results)}、終えた ${results.length}/${total}、失敗 ${failures.length}、費用 ${spent.toFixed(3)} ドル、記録 ${file}`);
if (failures.length > 0) console.log(`最初の失敗: ${failures[0].error}`);
