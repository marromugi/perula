import { spawn } from 'node:child_process';
import { dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Bash } from 'just-bash';
import { openPerula } from './perula.mjs';
import { drawScreen, showTool } from './show.mjs';
import { COLLECTIONS, SCHEMA } from './world.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const LIMIT = 12000;
const cut = (text) => (text.length > LIMIT ? `${text.slice(0, LIMIT)}\n(長いので ${text.length} 文字のうち ${LIMIT} 文字で切りました)` : text);
const json = (value) => cut(JSON.stringify(value));
const object = (properties, required = []) => ({ type: 'object', properties, required });
const string = (description) => ({ type: 'string', description });

function screens(kept) {
  const drawn = [];
  return { drawn, show: (input) => { drawn.push(drawScreen(input, kept)); return '出しました'; } };
}

/** 案 1: 用途ごとの細かいツール。ウェブの 2 つは、どの案にも無いので外した 12 個。 */
function fine(world) {
  const perula = openPerula(world);
  const { drawn, show } = screens();
  const save = (name, collection, description, properties) => ({
    name, description: `${description}。id を渡すと、その項目だけを変える。`, input_schema: object({ id: string('変える時だけ'), ...properties }),
    run: (input) => json(perula.save(collection, input)),
  });
  const nullable = { type: ['string', 'null'] };
  const tools = [
    { name: 'search', description: '種類をまたいで探す。text は含まれる言葉、from と to は日付。', input_schema: object({ in: { type: 'array', items: { enum: COLLECTIONS } }, text: string('含まれる言葉'), from: string('この日から'), to: string('この日まで'), status: { enum: ['want', 'done'] }, type: { enum: ['shop', 'buy', 'memo', 'link'] } }, ['in']),
      run: ({ in: names, ...where }) => json(Object.fromEntries(names.map((name) => [name, perula.find(name, name === 'things' ? where : (({ status, type, ...rest }) => rest)(where))]))) },
    { name: 'read', description: '1 つを id で詳しく読む。', input_schema: object({ in: { enum: COLLECTIONS }, id: string('id') }, ['in', 'id']), run: (input) => json(perula.find(input.in, { id: input.id })) },
    { name: 'tally', description: '支出を集計する。', input_schema: object({ from: string('この日から'), to: string('この日まで'), category: string('種類'), projectId: string('まとまり'), placeId: string('場所'), by: { enum: ['category', 'title', 'month'] } }),
      run: ({ by, ...where }) => {
        const entries = perula.find('entries', where);
        const groups = {};
        for (const entry of entries) { const key = by === 'month' ? entry.date.slice(0, 7) : entry[by]; if (by) groups[key] = (groups[key] ?? 0) + entry.amount; }
        return json({ count: entries.length, total: entries.reduce((sum, entry) => sum + entry.amount, 0), ...(by && { groups }) });
      } },
    { name: 'find_places', description: 'ある場所の近くの場所を、近い順に探す。', input_schema: object({ placeId: string('中心にする場所'), within: { type: 'number', description: 'メートル' } }, ['placeId', 'within']), run: (input) => json(perula.near(input.placeId, input.within)) },
    save('save_thing', 'things', 'ためたものを足す、変える', { type: { enum: ['shop', 'buy', 'memo', 'link'] }, title: string('題'), kind: string('分類'), placeId: nullable, status: { enum: ['want', 'done'] }, projectId: nullable, note: string('覚え書き') }),
    save('save_project', 'projects', 'まとまりを足す、変える', { title: string('題'), budget: { type: ['number', 'null'] }, note: string('覚え書き') }),
    save('save_entry', 'entries', '支出を記録する、変える', { date: string('日付'), title: string('題'), amount: { type: 'number' }, category: string('種類'), placeId: nullable, projectId: nullable }),
    save('save_reminder', 'reminders', '頼みごとを足す、変える', { text: string('内容'), at: nullable, placeId: nullable, done: { type: 'boolean' } }),
    save('save_plan', 'plans', '予定を入れる、変える', { title: string('題'), start: string('始まり'), end: string('終わり'), placeId: nullable }),
    save('remember', 'memories', '本人の好みや事実を覚える', { text: string('覚えること') }),
    { name: 'delete', description: '1 つを消す。', input_schema: object({ in: { enum: COLLECTIONS }, id: string('id') }, ['in', 'id']), run: (input) => json(perula.remove(input.in, input.id)) },
    { ...showTool(false), run: show },
  ];
  return { tools, drawn, world: async () => world, guide: `データの形:\n${SCHEMA}` };
}

function runInSandbox(job) {
  return new Promise((resolve) => {
    const child = spawn(process.execPath, ['--permission', `--allow-fs-read=${HERE}`, `${HERE}/sandbox.mjs`], { env: {}, stdio: ['pipe', 'pipe', 'ignore'] });
    const timer = setTimeout(() => child.kill('SIGKILL'), 5000);
    const out = [];
    child.stdout.on('data', (chunk) => out.push(chunk));
    child.on('close', () => {
      clearTimeout(timer);
      try { resolve(JSON.parse(Buffer.concat(out).toString())); } catch { resolve({ ok: false, error: '時間がかかりすぎたので止めました', logs: [] }); }
    });
    child.stdin.end(JSON.stringify(job));
  });
}

/** 案 2: コードを書いて動かす run と、画面を出す show。 */
function code(world) {
  let current = world;
  const kept = {};
  const { drawn, show } = screens(kept);
  const tools = [
    { name: 'run', description: 'JavaScript を動かして、調べる、比べる、計算する、変えるをまとめて行う。return した値と console.log が返る。途中で誤りが出たら、その回の変更は 1 つも残らない。',
      input_schema: object({ code: string('async 関数の中身。使えるのは perula と標準の JavaScript だけ') }, ['code']),
      run: async (input) => {
        const answer = await runInSandbox({ world: current, kept, code: input.code });
        const logs = answer.logs.length > 0 ? `\nlog:\n${answer.logs.join('\n')}` : '';
        if (!answer.ok) throw new Error(cut(`${answer.error}${logs}`));
        current = answer.world;
        Object.assign(kept, answer.kept);
        return cut(`${JSON.stringify(answer.value)}${logs}`);
      } },
    { ...showTool(true), run: show },
  ];
  const guide = `run の中では perula を使う。
perula.find(種類, {text?, from?, to?, 項目名?: 値か値の配列}) → 配列。from と to は日付で、その日を含む
perula.save(種類, {...}) → 足す。id があれば、その項目だけを変える
perula.remove(種類, id) → 消す
perula.distance(場所の id, 場所の id) → メートル
perula.near(場所の id, メートル) → 近い順の場所
perula.keep(名前, 値) → show で差し込めるように残す
種類と形:
${SCHEMA}`;
  return { tools, drawn, world: async () => current, guide };
}

/** 案 3: 本物のシェルの代わりに、メモリの中だけで動く bash。データはファイルで渡す。 */
function shell(world) {
  const files = Object.fromEntries(COLLECTIONS.map((name) => [`/data/${name}.json`, JSON.stringify(world[name], null, 1)]));
  const bash = new Bash({ files, cwd: '/data' });
  const { drawn, show } = screens();
  const tools = [
    { name: 'bash', description: 'bash でコマンドを動かす。jq、sqlite3、awk、grep などが使える。標準出力と標準エラーが返る。', input_schema: object({ command: string('コマンド') }, ['command']),
      run: async (input) => {
        const result = await bash.exec(input.command);
        return cut(`${result.stdout}${result.stderr ? `\nstderr:\n${result.stderr}` : ''}${result.exitCode ? `\nexit ${result.exitCode}` : ''}`) || '(出力なし)';
      } },
    { ...showTool(false), run: show },
  ];
  const guide = `データは /data の中の、種類ごとの JSON ファイル(たとえば /data/things.json)で、どれも配列。変える時はファイルを書き換える。足す時は、ほかと重ならない id を付け、項目をすべて入れる。stays と places は変えない。
種類と形:
${SCHEMA}`;
  const read = async () => Object.fromEntries(await Promise.all(COLLECTIONS.map(async (name) => [name, JSON.parse(await bash.readFile(`/data/${name}.json`))])));
  return { tools, drawn, world: read, guide };
}

export const ARMS = { fine, code, shell };
