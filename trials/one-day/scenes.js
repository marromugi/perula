import { start } from "./parts.js";
const T = (text, look = "", more) => ({ part: "text", text, ...(look && { look }), ...more });
const col = (gap, ...children) => ({ part: "column", gap, children }), row = (...children) => ({ part: "row", children });
const card = (...children) => ({ part: "card", children }), list = (...children) => ({ part: "list", children });
const photo = (of, shape = "wide") => ({ part: "photo", of, shape });
const fix = (node) => ({ ...node, grow: 0 });
const press = (text, set, more) => ({ part: "button", text, set, ...more });
const yes = (key, is) => ({ key, ...(is !== undefined && { is }) }), no = (key) => ({ key, not: true });
const faces = (...of) => ({ part: "faces", of });
const line = (of, words, end) => row(fix(photo(of, "tiny")), col("none", T(`{${of}}`), T(words, "small quiet")), ...(end ? [fix(end)] : []));

/** iPhone が持っているもの。画面には印だけが渡り、名前はここから入る。 */
const things = {
  hinata: "珈琲ひなた", aoba: "麺処あおば", glass: "岬のガラス工房", expo: "海と灯台の版画展", lamp: "廊下の電球", drain: "排水口の掃除", milk: "牛乳",
  river: "川辺のホール", garden: "丘の庭園", aqua: "みさき水族館", cinema: "港の映画館", light: "灯台", trip: "岬の旅行", school: "冬の遠足", sea: "初日の海", rice: "焦がした炊き込みごはん",
};
const kinds = [["food", "食料品", 18400, [["スーパー", 5400, "今日"], ["青果店", 6200, "9日"], ["スーパー", 6800, "4日"]]], ["out", "外食", 9600, [["麺処あおば", 2300, "14日"], ["寿司まる井", 4200, "10日"], ["珈琲ひなた", 3100, "5日"]]], ["home", "日用品", 5200, [["薬局", 1900, "12日"], ["雑貨店", 3300, "6日"]]], ["move", "交通", 4300, [["電車", 1800, "13日"], ["バス", 2500, "7日"]]]];
const spent = kinds.reduce((sum, kind) => sum + kind[2], 0);
const plans = { aqua: ["10:00", "12:45", "14:15"], glass: ["10:00", "12:30", "14:00"], cinema: ["10:15", "13:00", "14:30"] };
const swap = (id) => ({ ...col("none", T("後の予定も、こう動くよ", "small quiet"), { part: "timeline", items: [[plans[id][0], `{${id}}`], [plans[id][1], "お昼 {aoba}", "12:30"], [plans[id][2], "浜辺を歩く", "14:00"]].map(([at, text, was]) => ({ at, text, ...(was && was !== at && { was }) })) }), when: yes("to", id) });
const spots = [["aqua", "歩いて 8 分・17時まで"], ["glass", "車で 12 分・16時まで"], ["cinema", "歩いて 15 分・20時まで"]];
const settle = (key, text, done) => [press(text, { [key]: true }, { when: no(key) }), { part: "done", text: done, undo: key, when: yes(key) }];
const thanks = col("small", { part: "say", hint: "ひとこと送る", key: "thanks", when: no("thanks") }, { part: "done", text: "ハルに届くよ。「{=thanks}」", undo: "thanks", when: yes("thanks") });
const hush = { ...press("今夜は静かにする", { hush: true }, { look: "plain" }), when: no("hush") };
const calm = { ...col("small", T("おやすみ", "big"), T("今夜は何も出さないね。ハルには伝わらないよ", "quiet"), press("やっぱり見る", { hush: false }, { look: "plain" })), when: yes("hush") };

const scenes = [
  { id: "tidy", tab: "片付け", at: "土 8:10", hue: ["#f7b7c9", "#ffcfa8"], about: "昨日の夜に渡した 4 件が、もう片付いています。迷った 1 件だけ聞きます。",
    back: [[1, "投稿を読んで、店の名前と場所を確かめた"], [1, "2 件を「行きたい店」と「岬の旅行」に入れた"], [1, "同じ店の投稿が 2 つあったので、1 枚に重ねた。元の投稿は残した"], [2, "共有ノートで、ハルも同じ店を入れていたことを見せた"]],
    me: [col("large", col("small", T("昨日の、片付けておいたよ", "big"), T("ひとつだけ迷ってる", "quiet")),
        { ...card(col("medium", line("glass", "旅行のついで? それとも習いごと?"), { part: "choices", key: "glass", options: [["trip", "旅行に入れる"], ["learn", "習いごと"], ["later", "あとで"]] })), when: no("glass") },
        { part: "done", text: "{glass}、{=glass}だね。次から似たものはそうするよ", undo: "glass", when: yes("glass") },
        list(line("hinata", "行きたい店・投稿 2 つを 1 枚に", faces("me", "haru")), line("aoba", "岬の旅行"), T("{hinata}は、ハルも気になってたみたい", "small live"))),
      col("large", { part: "card", flush: true, children: [col("small", photo("hinata", "hero"), T("{hinata}", "title"), T("ハルも別の投稿で残してたよ。今日は晴れて 12 度", "small quiet"))] },
        T("ほかの 2 件は「岬の旅行」に入れておいた", "quiet"), press("片付けたものを見る", { open: true }, { look: "plain", when: no("open") }), { ...list(line("aoba", "岬の旅行"), line("glass", "まだ迷ってる")), when: yes("open") })],
    haru: [col("large", T("おはよう", "big"), T("今日は、見せるものはないよ", "quiet"))] },
  { id: "print", tab: "お便り", at: "金 18:40", hue: ["#ffdf9e", "#bfe3d0"], about: "写真 1 枚から、行事、持ち物、期限に分けます。家族に見せるかは自分で押します。",
    back: [[1, "写真を読んで、3 つに分けた"], [1, "行事の日の天気を添えた。近づいたら新しくする"], [2, "提出が月曜なので、日曜の夜に 1 回だけ知らせる用意をした"]],
    me: [col("large", T("お便り、3 つに分けたよ", "big"),
      card(col("small", T("{school}", "title"), T("1月22日(金) 8:20 集合"), { part: "weather", days: [["木", "cloud", "8°"], ["金", "sun", "10°"], ["土", "rain", "7°"]] })),
      list(row({ part: "check", text: "お弁当", key: "a" }), row({ part: "check", text: "水筒", key: "b" }), row({ part: "check", text: "レジャーシート", key: "c" })),
      row(col("none", T("参加票を出す"), T("月曜まで", "small live")), fix({ part: "badge", text: "日曜の夜に知らせる" })),
      ...settle("share", "家族のノートに出す", "ハルにも見えるようにしたよ"))],
    haru: [col("large", { ...T("今日は、見せるものはないよ", "quiet"), when: no("share") }, { ...col("medium", T("{school}の予定が入ったよ", "big"), T("22日(金) 8:20 集合。10 度まで上がりそう", "quiet")), when: yes("share") })] },
  { id: "expo", tab: "展示と天気", at: "金 20:00", hue: ["#a9d3f5", "#f7c5b0"], about: "保存したきりだった展示が、来週の日曜で終わります。天気と合わせて、1 回だけ出します。",
    back: [[1, "会期の終わりと、週末の天気を見ていた"], [2, "雨の日曜に合いそうなので、週末の前に 1 回だけ見せた"], [1, "見送ったら、もう言わない"]],
    me: [col("large", { part: "card", flush: true, children: [col("small", photo("expo", "hero"), T("{expo}", "title"), T("24日(日)で終わるよ", "small live"))] },
      { part: "weather", days: [["土", "sun", "12°"], ["日", "rain", "7°"]] }, T("日曜は雨。屋内だから、ちょうどいいかも"),
      col("small", ...settle("go", "日曜に行くつもり", "予定に「行くつもり」で入れたよ"), press("今回はいいや", { skip: true }, { look: "plain", when: no("skip") }), { ...T("わかった。もう言わないね", "quiet"), when: yes("skip") })),
      col("large", col("none", T("あと 2 回の週末", "small quiet"), T("{expo}", "big")), { part: "timeline", items: [{ at: "17日", text: "雨。屋内にちょうどいい" }, { at: "24日", text: "最終日。混むかも" }] }, photo("expo"), ...settle("go", "17日に行くつもり", "予定に「行くつもり」で入れたよ"))] },
  { id: "money", tab: "家計簿", at: "土 13:05", hue: ["#c9e6b8", "#ffe2a6"], about: "レシートを渡すと、月の残りまで進みます。棒を押すと中が見え、予算もその場で直せます。",
    back: [[1, "レシートを読んで「食料品」に入れた"], [1, "旅行の食事は、旅行に置いたまま家計簿にも並べた"], [2, "減り方が早くても、注意はしない。聞かれたら答える"]],
    calc: (s) => { const limit = s.limit ?? 60000; return { left: Math.abs(limit - spent).toLocaleString("ja-JP"), over: limit < spent ? "はみ出し" : "今月の残り", used: Math.min(1, spent / limit) }; },
    me: [col("large", col("none", T("{=over}", "quiet"), T("{=left}円", "huge"), T("スーパー 5,400円、入れておいたよ", "small quiet")), { part: "meter", value: "=used" },
        card({ part: "bars", key: "kind", items: kinds.map(([id, name, value]) => ({ id, name, value })) }),
        ...kinds.map(([id, , , rows]) => ({ ...list(...rows.map(([name, yen, day]) => row(col("none", T(name), T(day, "small quiet")), fix(T(`${yen.toLocaleString("ja-JP")}円`))))), when: yes("kind", id) })),
        row(T("予算", "", { grow: 0 }), { part: "stepper", key: "limit", from: 60000, step: 5000, min: 20000, unit: "円" })),
      col("large", T("スーパー 5,400円、入れておいたよ", "big"), T("食料品・今月の残り {=left}円", "quiet"))] },
  { id: "night", tab: "夜の振り返り", at: "土 21:30", hue: ["#c5b8f2", "#ffc79e"], about: "してもらったことを、そっと見せます。お礼は自分の言葉で。送ってから「ハルの画面」に変えると届いています。",
    back: [[1, "済んだ印を、2 人のノートでそろえた"], [2, "してもらったことだけを選んだ。自分がしたことの数は出さない"], [2, "ハルには、送った言葉だけが届く。読んだかどうかは伝えない"]],
    me: [col("large", { ...col("large", { part: "card", flush: true, children: [col("small", photo("lamp", "hero"), T("ハルが、{lamp}を替えてくれてたよ", "title"), T("火曜に頼んでたもの", "small quiet"))] }, line("drain", "頼んでないけど、やってくれてた"), thanks, hush), when: no("hush") }, calm),
      col("large", { ...col("large", T("廊下、明るくなったね", "huge"), T("ハルが電球を替えてくれてた。{drain}も", "quiet"), thanks, hush), when: no("hush") }, calm),
      col("large", { ...col("large", T("今日、してもらったこと", "big"), { part: "grid", columns: 2, children: ["lamp", "drain"].map((id) => ({ part: "card", flush: true, children: [col("small", photo(id, "square"), T(`{${id}}`, "small"))] })) }, thanks, hush), when: no("hush") }, calm)],
    haru: [col("large", { ...col("medium", T("「{=thanks}」", "huge"), T("電球のこと、届いてるよ", "quiet")), when: yes("thanks") }, line("milk", "帰りに買ってきてくれてたよ"))] },
  { id: "hall", tab: "結婚式", at: "日 10:20", hue: ["#f5c9dc", "#d9e6b5"], about: "外の LLM が調べて足した結果から、変わった所だけを見せます。比べる材料は、聞けば開きます。",
    back: [[1, "外の LLM が見積もりを 1 件直し、写真を足した"], [1, "前の見積もりを残して、差を出した"], [2, "2 人の画面に、同じ変化を見せた。どちらが好きかは伝えない"]],
    me: [col("large", T("{river}の見積もりが変わったよ", "big"), card(col("small", { part: "change", from: "380万円", to: "412万円" }, T("人数を 60 名から 70 名にした分", "small quiet"))),
        press("ふたつを比べる", { both: true }, { when: no("both") }),
        { ...col("medium", { part: "grid", columns: 2, children: [["river", "412万円", "70 名", "駅から 5 分"], ["garden", "290万円", "60 名まで", "駅から 18 分"]].map(([id, ...facts]) => ({ part: "card", flush: true, pick: { key: "like", is: id }, children: [col("small", photo(id, "square"), T(`{${id}}`), ...facts.map((fact) => T(fact, "small quiet")))] })) }, { ...T("70 名だと、{garden}には入りきらないよ", "small live"), when: yes("like", "garden") }), when: yes("both") }),
      col("large", T("この 1 週間で変わったこと", "big"), { part: "timeline", items: [{ at: "12日", text: "招待が 70 名に" }, { at: "15日", text: "{river}の写真が 4 枚" }, { at: "17日", text: "見積もり 412万円", was: "380万円" }] })] },
  { id: "rain", tab: "旅行の雨", at: "土 9:15", hue: ["#a8c4dd", "#c9d8cf"], about: "聞かれてから動く、会話の場面です。保存してあった屋内の場所から選ぶと、後の予定も動きます。",
    back: [[1, "雨が続く時間と、開いている時間を調べた"], [1, "保存してあった場所から、屋内のものだけを選んだ"], [2, "予定は、押すまで変えない"]],
    me: [col("large", { part: "said", text: "雨だ。灯台どうしよう" }, col("small", T("午後まで降りそう。屋内なら、残してあったのがあるよ", "title"), { part: "weather", days: [["10時", "rain", "9°"], ["12時", "rain", "10°"], ["15時", "cloud", "11°"]] }),
        { part: "scroll", children: spots.map(([id, words]) => ({ part: "card", flush: true, pick: { key: "to", is: id }, children: [col("small", photo(id), T(`{${id}}`), T(words, "small quiet"))] })) },
        ...spots.map(([id]) => swap(id)), { ...col("small", ...settle("move", "これで行く", "3 つの予定を変えたよ")), when: { key: "to" } }),
      col("large", { part: "said", text: "雨だ。灯台どうしよう" }, { part: "card", flush: true, children: [col("small", photo("aqua", "hero"), T("{aqua}は?", "title"), T("歩いて 8 分。17時まで開いてる", "small quiet"))] }, { ...swap("aqua"), when: undefined }, ...settle("move", "ここにする", "3 つの予定を変えたよ"))] },
  { id: "year", tab: "1 年", at: "12/30 20:00", hue: ["#ffc9a3", "#b9d6f2"], about: "それぞれが残したいものを選びます。2 人が選んだものだけで、1 つの画面になります。",
    back: [[1, "行った所と、してもらったことから候補を出した"], [2, "ハルが何を選んだかは、2 人とも選び終わるまで見せない"]],
    me: [col("large", { ...col("large", T("残しておきたいのは?", "big"), { part: "grid", columns: 2, children: ["sea", "rice", "lamp", "hinata"].map((id) => ({ part: "card", flush: true, pick: { key: `y-${id}`, is: true, many: true }, children: [col("small", photo(id, "square"), T(`{${id}}`, "small"))] })) }, press("選び終わった", { year: true })), when: no("year") },
      { ...col("medium", T("ふたりの 1 年", "huge"), photo("sea", "hero"), { part: "grid", columns: 2, children: ["rice", "lamp", "hinata"].map((id) => ({ ...photo(id, "square"), when: yes(`y-${id}`) })) }, T("海は、ハルも選んでたよ", "quiet"), press("選び直す", { year: false }, { look: "plain" })), when: yes("year") })] },
];
start(scenes, things);
