import { spawn } from 'node:child_process';
import { dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { shapes } from './perula.mjs';
import { NOW, freshWorld } from './world.mjs';

/** 100 万トークンあたりのドル。 */
export const HAIKU = { id: 'claude-haiku-5-5', input: 0.1, output: 0.5 };
const HERE = dirname(fileURLToPath(import.meta.url));
const ROUNDS = 12;

const RUN = {
  name: 'run',
  description: 'JavaScript を動かして、調べる、計算する、変えるをまとめて行う。return した値と console.log が返る。途中で誤りが出たら、その回の変更は 1 つも残らない。',
  input_schema: { type: 'object', properties: { code: { type: 'string', description: 'async 関数の中身。使えるのは perula と標準の JavaScript だけ' } }, required: ['code'] },
};

function overview(world) {
  const name = (id) => (id ? world.cards.find((card) => card.id === id).fields.名前 : 'どこにも入っていない');
  const notes = world.cards.filter(({ fields }) => fields.種類 === 'ノート').map(({ id, fields: { 種類, 名前, ...rest } }) => `- ノート「${名前}」(${id})${Object.keys(rest).length > 0 ? ` ${JSON.stringify(rest)}` : ''}`);
  return [...notes, ...shapes(world).filter(({ kind }) => kind !== 'ノート').map(({ home, kind, count, fields }) => `- ${name(home)}${home ? `(${home})` : ''} の「${kind}」${count} 枚。項目: ${Object.entries(fields).map(([field, type]) => `${field}(${type})`).join('、') || 'なし'}`)].join('\n');
}

const system = (world) => `あなたは、本人の身の回りのことを手伝う iPhone アプリのエージェント。いまは ${NOW}(水曜日、日本時間)。
ためたものは、すべてカード。カードは項目と値を持つ。種類も項目も決まっていないので、使い方に合わせて決めてよい。

run の中で使える perula:
perula.find({in?: id, 項目: 値, …}) → カードの配列。in は中の中まで見る
perula.get(id) / perula.path(id) 入っている所を、近い順に / perula.pointing(id) そのカードを指しているカード
perula.put({id?, 種類, 名前, 入っている所: {カード: id}, 項目: 値, …}) 足すか、id のカードの、渡した項目だけを変える。null で項目を消す
perula.add(id, 項目, 量) 数の項目を増やす。減った時は負の数。使った、買った、返ってきた、など増減は put で書き直さずこれを使う
perula.remove(id)
カードは {id, 種類, 名前, 項目: 値, …} の形。値は 文字、数、true/false、'2026-07-15'、'2026-07-15T10:00'、{額: 980, 通貨: 'JPY'}、{カード: id}、それらの配列。

決めごと
- 新しい使い方は、まずノート(種類は「ノート」)を 1 つ作り、中にカードを入れる。同じ種類のカードは、同じ項目を同じ型で持つ。
- 量のあるもの(材料など)は 1 つずつカードにして、量を数で持つ。
- 答える前に、入っているノートの項目(順番、人数など)も見る。
- 後から計算できる数(合計、残り、次の日)は書かず、もとになる出来事を 1 枚ずつ残して、聞かれた時に計算する。
- 次に会う時、この会話は残っていない。後で要ることは、数や日付の項目としてカードに残す。
- いまある種類と項目に合うものは、それを使う。答えに要ることは、run で調べてから答える。頼まれていない変更はしない。
- 答えは 1 文か 2 文の話し言葉。id は見せない。聞き返さずに、いちばんありそうな意味で進める。

本人は「私」(me)、一緒に暮らしている人は「ハル」(haru)。
いまあるもの:
${overview(world)}`;

function sandbox(job) {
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

/** 1 つの使い方を、言葉ごとに別の会話で通す。残るのはカードだけ。 */
export async function play({ client, use, model = HAIKU }) {
  const before = freshWorld();
  let world = freshWorld();
  const talks = [];
  const started = Date.now();
  let usd = 0;
  for (const say of use.say) {
    const talk = { say, steps: [], answer: '', end: 'rounds' };
    const messages = [{ role: 'user', content: say }];
    const prompt = system(world);
    for (let round = 0; round < ROUNDS; round += 1) {
      const response = await client.messages.create({ model: model.id, max_tokens: 8000, thinking: { type: 'adaptive' }, output_config: { effort: 'medium' }, system: prompt, tools: [RUN], messages });
      usd += (response.usage.input_tokens * model.input + response.usage.output_tokens * model.output) / 1e6;
      talk.end = response.stop_reason;
      if (talk.end !== 'tool_use') { talk.answer = response.content.filter((block) => block.type === 'text').map((block) => block.text).join('').trim(); break; }
      const results = [];
      for (const block of response.content.filter((one) => one.type === 'tool_use')) {
        const answer = await sandbox({ world, code: String(block.input.code) });
        if (answer.ok) world = answer.world;
        const content = `${answer.ok ? JSON.stringify(answer.value) : `誤り: ${answer.error}`}${answer.logs.length > 0 ? `\nlog:\n${answer.logs.join('\n')}` : ''}`.slice(0, 12000);
        talk.steps.push({ code: block.input.code, output: content, failed: !answer.ok });
        results.push({ type: 'tool_result', tool_use_id: block.id, content, is_error: !answer.ok });
      }
      messages.push({ role: 'assistant', content: response.content }, { role: 'user', content: results });
    }
    talks.push({ ...talk, cards: world.cards.length });
  }
  const last = talks.at(-1);
  const faults = [];
  if (talks.some((talk) => talk.end !== 'end_turn')) faults.push('途中で終わった');
  if (!use.right(last.answer.normalize('NFKC').replace(/\s/g, ''))) faults.push('答えが違う');
  if (last.cards !== talks.at(-2).cards) faults.push('聞かれただけなのにカードが増減した');
  if (before.cards.some((old) => { const now = world.cards.find((card) => card.id === old.id); return !now || Object.entries(old.fields).some(([name, value]) => JSON.stringify(now.fields[name]) !== JSON.stringify(value)); })) faults.push('関わりのないカードが変わった');
  const made = shapes({ cards: world.cards.filter((card) => !before.cards.some((old) => old.id === card.id)) });
  return { use: use.id, faults, talks, made, usd, seconds: (Date.now() - started) / 1000 };
}
