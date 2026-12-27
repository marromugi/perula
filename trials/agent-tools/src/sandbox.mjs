// Claude が書いたコードを動かす側。親から { world, kept, code } を受け取り、結果を返して終わる。
import vm from 'node:vm';
import { openPerula } from './perula.mjs';

const chunks = [];
for await (const chunk of process.stdin) chunks.push(chunk);
const { world, kept, code } = JSON.parse(Buffer.concat(chunks).toString());

const logs = [];
const context = vm.createContext({
  perula: { ...openPerula(world), keep: (name, value) => { kept[name] = structuredClone(value); } },
  console: { log: (...values) => logs.push(values.map((v) => (typeof v === 'string' ? v : JSON.stringify(v))).join(' ')) },
});
let answer;
try {
  const value = await vm.runInContext(`(async () => {${code}\n})()`, context, { timeout: 2000 });
  answer = { ok: true, value: value ?? null, logs, world, kept };
} catch (error) {
  answer = { ok: false, error: String(error?.message ?? error), logs };
}
process.stdout.write(JSON.stringify(answer));
