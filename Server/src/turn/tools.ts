import type Anthropic from "@anthropic-ai/sdk";
import { DOINGS } from "../contract";
import { ICONS } from "./screens.mjs";

const block = (type: string, properties: Record<string, unknown>, ...required: string[]) => ({
  type: "object",
  properties: { type: { const: type }, ...properties },
  required: ["type", ...required],
});
const words = { type: "string" };
const manyWords = { type: "array", items: words };
const rows = (properties: Record<string, unknown>, ...required: string[]) => ({
  type: "array",
  items: { type: "object", properties, required },
});

const FOUND = `found: ウェブで調べて分かったことを、決まった形で見せる。店や品物を 2 つ以上すすめる時、比べる時、手順を答える時は、文で並べずにこれを使う。kind は、聞かれたことと、見つかった中身で決める。合う形が無ければ screen で組むか、言葉で答える。前に words でひとこと、答えの要点を言う
  places: 店や場所。items は {name, why, address, area, url}。area は県と市区町村で、分かれば必ず付ける。本人の言葉に合わせ、日本語なら「石川県金沢市」、英語なら「Kanazawa, Ishikawa」と書く。address が無い店は、iPhone が name と area で地図を探し、確かな時だけ出す。name は支店の名前まで書く。address は番地まで分かった時だけ。付けると地図にも出るので、検索の結果に無ければ、店のページを read_page で読んで確かめる。それでも分からない店は、空のまま一緒に出す。住所が分からないことを理由に、すすめる店を減らさない
  goods: 品物、本、映画など。items は {name, price, why, url}。price は「4,980円」のように
  events: 日にちの決まった催し。items は {name, date: 2027-01-09, time: 始まる時刻 07:00, why, address, url}。time は分かる時だけ
  compare: 2 つを比べる。options は 2 つの名前、rows は {label, values: 2 つの値, best: 良い方の 0 か 1}。差が無ければ best を付けない。3 つ以上なら places か goods
  answer: 営業時間や値段のように、答えが 1 つの短い言葉の時。about は何のことか、value は答えだけ、note は補い。本人のカードのことで、まだカードに無ければ、card にその id を付ける
  steps: 手順。steps は 1 つずつの文
  why は、すすめる理由や条件を 40 文字くらいで。url は、それを読んだページのアドレスを、出てきたとおりに。compare、answer、steps は urls に
`;
/** What a screen has besides, where the iPhone draws what was found. */
const SCREEN_FOUND = `
ウェブで見つけたもの: tables に {"p":{"rows":[{"name":"みなと食堂","why":"席が多い","url":"https://…"}]}} と、そのまま書ける。行は 30 件まで、name は要る。ほかの名前は英字。アドレスは url に入れ、出てきたとおりに書く
  {"t":"scroll","of":"p","as":"i","look":"cards","child":{"t":"stack","children":[…]}} は、横に送るカード。stack は部品を縦に重ねる。list の child にもできる
  photo{page: "i.url", name: "{i.name}", shape} はそのページの写真。source{page: "i.url"} はページへのリンク。map{of, as, where, address: "i.address", area: "i.area"} は住所を地図に出す。住所が空なら、name と area(県と市区町村)で探す
  button の do は {"add":"もの","name":"{i.name}","link":"{i.url}","place":"{i.address}"} か {"add":"予定","name":"{i.name}","at":"{i.at}","link":"{i.url}"} にもできる。at は 2027-01-09T07:00
  text の strong に条件を書くと、その時だけ太くなる`;

const SCREEN = `screen: 部品で組む画面。集計や比較、選びながら変わるものを、1 つにまとめて見せたい時に使う。「画面にして」「1 つにまとめて」と頼まれたら、cards ではなくこれで組む。カードを並べるだけで足りるなら使わない。計算と検査は iPhone がする。だめな所があると理由が返るので、そこだけ直してもう一度出す。2 回直してもだめなら、ほかの部品か言葉で答える
{"type":"screen","tables":{"r":{"find":{"in":"c1"},"take":{"yen":"金額","day":"日付","kind":"費目"}}},"state":{},"groups":[{"children":[{"t":"number","label":"今月使ったお金","value":"{num(sum(i in r, i.yen, month(i.day) == month(today)))}","unit":"円","huge":true},{"t":"ratio","of":"r","as":"i","name":"i.kind","value":"i.yen","unit":"円"}]},{"title":"最近のレシート","card":true,"children":[{"t":"list","of":"r","as":"i","sort":"i.day","desc":true,"child":{"t":"row","children":[{"t":"text","text":"{date(i.day)}","size":"small"},{"t":"text","text":"{i.name}","fill":true},{"t":"number","value":"{num(i.yen)}","unit":"円"}]}}]}]}
tables: 名前は英字。find は perula.find と同じ絞り方、take は {英字の名前: カードの項目名}。行は {id, name, take の名前}。金額は数になる
state: 本人が変えるもの。{"near":{"start":0.5},"ok":{"per":"r","start":false}}。per は 1 行ごと
式: 文の中では {…}、value、where、sort、when、if ではそのまま。数や名前を手で書かず、必ず式で出す
  行は i.yen、1 枚は find(r, 'c4').name、state は $near か $ok[i.id]、今日は today
  + - * /  == != < <= > >=  and or not  if(条件, a, b) round(x) max(a, b) min(a, b)
  sum(i in r, 値, 条件) count(i in r, 条件) max(i in r, 値, 条件) min(…) names(i in r, i.name, 条件) best(i in r, 点数) は一番高い行の id、len(r)
  scale(i in r, i.yen, x.id) は全体の中の 0 から 1 の位置。単位の違うものを比べる時に使う
  num(x, 小数の桁) date(日付) は 12/24、month(日付) week(日付) days(日付, 日付)
groups: まとまりの一覧。{title?, card?, children}。まとまりの中にまとまりは入れない
並べる: {"t":"row","children":[…]} は 4 つまでで、ちょうど 1 つに "fill":true。{"t":"equal","children":[…]} は同じ幅で 2 つか 3 つ。{"t":"list","of","as","where","sort","desc","child"} は 1 件ずつ縦に。{"t":"scroll", list と同じ} は横に
見せる: text{text, size: title|body|small, tone: normal|quiet|accent|warn} number{label, value, unit, huge} badge{text, tone} icon{name: ${ICONS.join("|")}} photo{of: カードの id の式, shape: wide|square|tiny} map{of, as, where, by} meter{value: 0 から 1} ratio と bars{of, as, name, value, where, sort, unit} は name ごとに足して描く。ratio は割合、bars は移り変わり
変える: 全部に "bind":"near" か "ok[i.id]" が要る。check stepper{min, max, step, unit} slider{min, max, step, left, right} pick{options: [{id, name}] か from: 表の名前, many, look: chips|menu} field{kind: text|number, hint}
押す: {"t":"button","text","look":"main|quiet","do":{"say":"本人の次の言葉。{…} も使える"},"when":条件,"why":"押せない時の理由"}
check、stepper、icon は row の中だけ。huge の数字と main のボタンは 1 つまで。row の中に row は入れない。equal のボタンは 2 つなら 8 文字、3 つなら 5 文字まで`;

/** What a look that was kept is filled with again. */
const KEPT = `
keep: screen に "keep":{"name":"点で比べる","when":"いくつかの候補から、点を付けて選ぶ時"} を付けると、その見せ方が残る。name は 20 文字、when は 80 文字まで。残したものを直す時は id も付ける
form: 残した見せ方を、今回の中身で出す。{"type":"form","id":"f1","tables":{…}}。tables の書き方は screen と同じで、「残した見せ方」に書いてある名前と項目を全部そろえる
forms: 残した見せ方の一覧。1 つずつ消せる。ids を付けなければ全部`;

/** One of the forms of what was found. */
const form = (kind: string, properties: Record<string, unknown>, ...required: string[]) =>
  block("found", { kind: { const: kind }, ...properties }, "kind", ...required);
const place = { name: words, why: words, address: words, url: words };
const FORMS = [
  form("places", { items: rows({ ...place, area: words }, "name", "why") }, "items"),
  form(
    "goods",
    { items: rows({ name: words, price: words, why: words, url: words }, "name", "why") },
    "items",
  ),
  form("events", { items: rows({ ...place, date: words, time: words }, "name", "date") }, "items"),
  form(
    "compare",
    {
      options: manyWords,
      rows: rows({ label: words, values: manyWords, best: { type: "integer" } }, "label", "values"),
      urls: manyWords,
    },
    "options",
    "rows",
  ),
  form(
    "answer",
    { about: words, value: words, note: words, card: words, urls: manyWords },
    "about",
    "value",
  ),
  form("steps", { steps: manyWords, urls: manyWords }, "steps"),
];

/** Both are carried out by the iPhone, in cards.mjs. `drawsFound` is whether it draws what was found on the web,
 * and `keepsForms` whether it keeps the looks of screens. */
export const toolsFor = (drawsFound = false, keepsForms = false): Anthropic.Tool[] => [
  {
    name: "run",
    description:
      "JavaScript を動かして、調べる、比べる、計算する、変えるをまとめて行う。return した値と console.log が返る。途中で誤りが出たら、その回に変えたことは 1 つも残らない。",
    input_schema: {
      type: "object",
      // Written in this order, so that the person reads what goes on before the script is done.
      properties: {
        kind: {
          type: "string",
          enum: DOINGS.filter((kind) => kind !== "lay"),
          description:
            "この run ですること。look: 探す、read: 中身を読む、plan: 予定を見る、place: 場所や行った所を見る、sum: 計算する、write: 足す・直す・消す、remember: 覚える・忘れる。いくつもあれば、いちばん大事なもの 1 つ",
        },
        doing: {
          type: "string",
          description:
            "いま何をしているかを、code を書く間に本人へ見せる短い文。本人の言葉で、何についてかが分かるように 20 文字くらいで書く。「先週のレシートを探しているよ」「土曜の予定を見ているよ」「3人で割っているよ」。英語なら Looking for last week's receipts のように書く。まだ分からない結果や、道具、カード、id のことは書かない",
        },
        code: {
          type: "string",
          description: "async 関数の中身。使えるのは perula と標準の JavaScript だけ",
        },
      },
      required: ["kind", "doing", "code"],
    },
  },
  {
    name: "show",
    description: `言葉と部品を並べて返事をする。見た方が早いもの、選ぶものがある時だけ使う。出すと返事はそこで終わるので、調べることは先に済ませる。
blocks に並べた順に出る。題は付けない。
words: 言葉。部品の前か後に、ひとこと
cards: カードを並べる。名前、写真、日付の書き方、開く操作は iPhone が付ける。日時のあるカードは早い順に並ぶ。fields は一緒に見せる項目
pockets: ポケットを名前だけで並べる。押すと中が開く。ids はノートか、その中のカード。ノートに入っていない「もの」の id なら、それが入っているポケットが出る。ids を付けなければ全部
times: 1 日の流れ。at は 10:05 のような時刻だけ。何日もある予定は cards を使う
bars: 量を比べる
check: 印を付けられる一覧。印は残らない
choice: 2 つから 6 つの中から選んでもらう。押すと、その言葉が返事になる
map: カードの場所を地図に出す。by を付けると、ids の順に回る道と、かかる時間と、道案内を始めるボタンも出る。1 か所だけなら、今いる所からの道案内になる。at は ids と同じ数の、着くか始まる時刻。決まっていない所は空の文字。予定の時刻は iPhone が付ける。どこにあるか、どう行くかを聞かれた時や、回る順を決めた時に使う。時間や道は iPhone が調べるので、言葉で言わない
memories: 覚えていること。1 つずつ忘れさせられる
${drawsFound ? FOUND : ""}${SCREEN}${drawsFound ? SCREEN_FOUND : ""}${keepsForms ? KEPT : ""}`,
    input_schema: {
      type: "object",
      properties: {
        blocks: {
          type: "array",
          items: {
            anyOf: [
              block("words", { text: words }, "text"),
              block("cards", { ids: manyWords, fields: manyWords }, "ids"),
              block("pockets", { ids: manyWords }),
              block(
                "times",
                { items: rows({ at: words, label: words, note: words }, "at", "label") },
                "items",
              ),
              block(
                "bars",
                {
                  items: rows({ label: words, value: { type: "number" } }, "label", "value"),
                  unit: words,
                },
                "items",
              ),
              block("check", { items: manyWords }, "items"),
              block("choice", { options: manyWords }, "options"),
              block(
                "map",
                {
                  ids: manyWords,
                  at: manyWords,
                  by: { type: "string", enum: ["walk", "car", "transit"] },
                },
                "ids",
              ),
              block("memories", { ids: manyWords }, "ids"),
              block(
                "screen",
                {
                  tables: { type: "object" },
                  state: { type: "object" },
                  groups: { type: "array", items: { type: "object" } },
                  ...(keepsForms && {
                    keep: {
                      type: "object",
                      properties: { id: words, name: words, when: words },
                      required: ["name", "when"],
                    },
                  }),
                },
                "groups",
              ),
              ...(drawsFound ? FORMS : []),
              ...(keepsForms
                ? [
                    block("form", { id: words, tables: { type: "object" } }, "id"),
                    block("forms", { ids: manyWords }),
                  ]
                : []),
            ],
          },
        },
      },
      required: ["blocks"],
    },
  },
];
