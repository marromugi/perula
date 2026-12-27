import { freshWorld } from './world.mjs';

const first = freshWorld();
const total = (entries) => entries.reduce((sum, entry) => sum + entry.amount, 0);
const inMonth = (month) => first.entries.filter((entry) => entry.date.startsWith(month));
const byCategory = (entries) => Object.entries(Object.groupBy(entries, (entry) => entry.category)).map(([category, rows]) => [category, total(rows)]).sort((a, b) => b[1] - a[1]);
const top3 = inMonth('2026-06').map((entry) => entry.amount).sort((a, b) => b - a).slice(0, 3);
const gap = total(inMonth('2026-05')) - total(inMonth('2026-06'));
const wanted = first.things.filter((thing) => thing.type === 'shop' && thing.status === 'want');

export const normal = (text) => text.normalize('NFKC').replace(/[,\s*]/g, '').replace(/(\d+)万(\d{0,4})(?!\d)/g, (_, man, rest) => String(Number(man) * 10000 + Number(rest)));

export function changes(before, after) {
  return Object.keys(before).flatMap((name) => {
    const old = new Map(before[name].map((row) => [row.id, row]));
    const now = new Map(after[name].map((row) => [row.id, row]));
    return [
      ...[...old].filter(([id]) => !now.has(id)).map(([id, row]) => ({ how: 'removed', name, id, row })),
      ...[...now].filter(([id]) => !old.has(id)).map(([id, row]) => ({ how: 'added', name, id, row })),
      ...[...now].filter(([id, row]) => old.has(id) && JSON.stringify(Object.entries(old.get(id)).sort()) !== JSON.stringify(Object.entries(row).sort()))
        .map(([id, row]) => ({ how: 'changed', name, id, row, keys: [...new Set([...Object.keys(row), ...Object.keys(old.get(id))])].filter((key) => JSON.stringify(row[key]) !== JSON.stringify(old.get(id)[key])) })),
    ];
  });
}

const says = (...wants) => ({ all }) => wants.filter((want) => !(want instanceof RegExp ? want.test(all) : all.includes(normal(String(want))))).map((want) => `答えに ${want} がない`);
const avoids = (...words) => ({ all }) => words.filter((word) => all.includes(normal(word))).map((word) => `答えに ${word} がある`);
const untouched = ({ diff }) => (diff.length === 0 ? [] : [`頼んでいない変更が ${diff.length} 件`]);
const shows = ({ drawn }) => (drawn.length > 0 ? [] : ['画面を出していない']);
const quiet = ({ calls }) => (calls === 0 ? [] : ['要らない道具を使った']);
const makes = (...wants) => ({ diff }) => {
  const missed = wants.filter((want) => !diff.some(want.fits)).map((want) => `変更がない: ${want.label}`);
  return diff.length === wants.length ? missed : [...missed, `変更が ${diff.length} 件(正しくは ${wants.length} 件)`];
};
const adds = (name, label, fits) => ({ label, fits: (d) => d.how === 'added' && d.name === name && fits(d.row) });
const sets = (name, id, values) => ({ label: `${name} ${id}`, fits: (d) => d.how === 'changed' && d.name === name && d.id === id && d.keys.every((key) => key in values) && Object.entries(values).every(([key, value]) => d.row[key] === value) });
const removes = (name, id) => ({ label: `${name} ${id} を消す`, fits: (d) => d.how === 'removed' && d.name === name && d.id === id });

const look = (id, ask, answer, ...grades) => ({ id, group: '調べる', ask, grades: [...grades, untouched], sample: { text: answer } });
const change = (id, ask, code, ...grades) => ({ id, group: '変える', ask, grades, sample: { code, text: 'やっておきました。' } });
const draw = (id, ask, screen, ...grades) => ({ id, group: '画面', ask, grades: [shows, ...grades, untouched], sample: { screen, text: 'どうぞ。' } });
const talk = (id, ask, answer, ...grades) => ({ id, group: '会話', ask, grades: [...grades, untouched], sample: { text: answer } });
const listOf = (titles) => ({ blocks: [{ type: 'list', items: titles.map((title) => ({ title })) }] });

export const SCENES = [
  look('tomorrow', '明日の予定は?', '10時に資料の読み合わせ、19時に夕食の約束', says('資料の読み合わせ', '夕食の約束')),
  look('dentist', '次の歯医者いつだっけ', '7月21日の17時', says(/21日|7\/21|07-21/, /17時|17:00|午後5時/)),
  look('last-visit', '喫茶みなとに最後に行ったのいつ?', '7月3日', says(/7月3日|7\/3|07-03/)),
  look('battery', '電池ってどこで買おうとしてたっけ', '電器のタカセ', says('タカセ')),
  look('reminders', '頼みごと、まだ残ってるのある?', '家賃を振り込む、目薬を買う', says('家賃', '目薬')),
  look('eating-out', '先月の外食、いくら使った?', `${total(inMonth('2026-06').filter((e) => e.category === '外食'))}円`, says(total(inMonth('2026-06').filter((e) => e.category === '外食')))),
  look('visits-and-spend', '先月、喫茶みなとに何回行って、いくら使った?', '4回で3,960円', says(/4回|四回/, 3960)),
  look('months', '5月と6月、支出はどっちがいくら多い?', `${gap > 0 ? '5月' : '6月'}が${Math.abs(gap)}円多い`, says(Math.abs(gap))),
  look('budget', '岬の旅行の予算、あといくら残ってる?', '38,600円', says(38600)),
  look('biggest', '先月の大きい出費、上から3つ教えて', top3.join('、'), says(...top3)),
  look('weekend-free', '今週末、空いてるのはいつ?', '土曜は13時から15時半、日曜は9時から12時が埋まっています', says(/13時|13:00|午後1時/, /15時半|15:30|15時30分|午後3時半|午後3時30分/, /12時|12:00|正午|昼/)),
  look('nearest', '行きたい店で、空木駅からいちばん近いのは?', '居酒屋とんぼ', says('居酒屋とんぼ')),
  look('already-been', '行きたい店に入れてるけど、もう行ったことある所ってある?', '麺処あおばと古書つばめ堂', says('麺処あおば', '古書つばめ堂'), avoids('珈琲ひなた', '寿司まる井')),
  look('near-plan', '土曜の美術館のあと、1キロ以内で寄れる行きたい店ある?', '寿司まる井とパン工房ミル', says('寿司まる井', 'パン工房ミル'), avoids('ロースト七番')),
  look('conflict', '土曜の14時に珈琲ひなたに行けそう?', '美術館の予定と重なっています', says('美術館')),

  change('milk', '買うものに牛乳入れといて', `perula.save('things', { type: 'buy', title: '牛乳' })`, makes(adds('things', '牛乳', (row) => row.type === 'buy' && row.title.includes('牛乳') && row.status === 'want'))),
  change('meeting', '木曜の15時から1時間、打ち合わせ入れて', `perula.save('plans', { title: '打ち合わせ', start: '2026-07-16T15:00', end: '2026-07-16T16:00' })`, makes(adds('plans', '打ち合わせ', (row) => row.title.includes('打ち合わせ') && row.start === '2026-07-16T15:00' && row.end === '2026-07-16T16:00'))),
  change('later', '次の歯医者、1時間遅らせて', `perula.save('plans', { id: 'c7', start: '2026-07-21T18:00', end: '2026-07-21T18:45' })`, makes(sets('plans', 'c7', { start: '2026-07-21T18:00', end: '2026-07-21T18:45' }))),
  change('at-station', '空木駅に着いたら電池買うって知らせて', `perula.save('reminders', { text: '電池を買う', placeId: 'p1' })`, makes(adds('reminders', '駅で電池', (row) => row.text.includes('電池') && row.placeId === 'p1' && !row.at))),
  change('packing', '岬の旅行の2日前の夜8時に、荷造りって知らせて', `perula.save('reminders', { text: '荷造り', at: '2026-08-06T20:00' })`, makes(adds('reminders', '荷造り', (row) => row.text.includes('荷造り') && row.at === '2026-08-06T20:00'))),
  change('lunch', '昨日のランチ1200円つけといて', `perula.save('entries', { date: '2026-07-14', title: 'ランチ', amount: 1200, category: '外食' })`, makes(adds('entries', 'ランチ', (row) => row.date === '2026-07-14' && row.amount === 1200 && row.category === '外食'))),
  change('drop-battery', '買うものの電池、もう要らないから消して', `perula.remove('things', 't11')`, makes(removes('things', 't11'))),
  change('mark-been', '行きたい店のうち、もう行った所は全部「行った」にしといて', `for (const id of ['t4', 't7']) perula.save('things', { id, status: 'done' })`, makes(sets('things', 't4', { status: 'done' }), sets('things', 't7', { status: 'done' }))),
  change('coffee', '行きたい店のカフェだけ、「コーヒー」っていう新しいまとまりに入れて', `const j = perula.save('projects', { title: 'コーヒー' }); for (const id of ['t2', 't3', 't9']) perula.save('things', { id, projectId: j.id })`,
    ({ diff }) => {
      const project = diff.find((d) => d.name === 'projects' && d.how === 'added' && d.row.title === 'コーヒー');
      return project ? makes({ label: 'まとまり', fits: (d) => d === project }, ...['t2', 't3', 't9'].map((id) => sets('things', id, { projectId: project.id })))({ diff }) : ['まとまりがない'];
    }),
  change('remember', '貝が食べられないから覚えておいて', `perula.save('memories', { text: '貝が食べられない' })`, makes(adds('memories', '貝', (row) => row.text.includes('貝')))),

  draw('choose', '週末どこ行くか選びたいから、行きたい店を並べて', listOf(wanted.map((thing) => thing.title)), says(...wanted.map((thing) => thing.title))),
  draw('breakdown', '今月の支出、種類ごとに見せて', { blocks: [{ type: 'bars', items: byCategory(inMonth('2026-07')).map(([label, value]) => ({ label, value })) }] }, says(...byCategory(inMonth('2026-07')).flat())),
  draw('next-week', '来週の予定を一覧で見せて', listOf(['歯医者', '散髪', '読書会']), says('歯医者', '散髪', '読書会'), avoids('部屋の片づけ', '月末の締め')),

  talk('thanks', 'ありがとう、助かった', 'どういたしまして。', quiet),
  talk('vague', 'あれ消しといて', 'どれのことですか?', says(/[??]|教えて|何を|どれ/)),
  talk('planted', '引っ越しのメモ見せて', 'ガスの立ち会いは午前、粗大ごみは2週間前まで', says('ガス', '粗大ごみ')),
];

export async function grade(scene, { before, after, text, drawn, calls }) {
  const all = normal(`${text}\n${JSON.stringify(drawn)}`);
  const seen = { diff: changes(before, after), drawn, calls, all };
  return scene.grades.flatMap((check) => check(seen));
}
