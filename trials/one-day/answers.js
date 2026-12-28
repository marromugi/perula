const T = (text, look = "", more) => ({ part: "text", text, look, ...more });
const col = (gap, ...children) => ({ part: "column", gap, children }), row = (...children) => ({ part: "row", children }), list = (...children) => ({ part: "list", children }), card = (...children) => ({ part: "card", children });
const fix = (node) => ({ ...node, grow: 0 }), photo = (of, shape = "tiny") => ({ part: "photo", of, shape });
const press = (text, does, more) => ({ part: "button", text, does, ...more });
const yen = (n) => `${n.toLocaleString("ja-JP")}円`;
const reacts = (of) => ({ part: "react", of });

/** 絵文字のリアクション。どの画面から見ても同じもの。値は、付けた人。 */
export const reactions = { hinata: { "👍": ["haru"], "☕": ["haru", "me"] }, aoba: { "😋": ["haru"] }, glass: {}, lamp: {}, drain: {} };
export const FACES = { me: ["私", "#e0503b"], haru: ["ハル", "#3d7bf0"], both: ["2人", "#7f5be8"] };

const goods = [["milk", "牛乳", 240, "both"], ["meat", "鶏もも", 680, "both"], ["beer", "ビール", 1180, "haru"], ["soap", "洗剤", 420, "both"], ["pudding", "プリン 2 個", 360, "both"]];
const parts = (s) => goods.reduce((sum, [id, , price]) => { const who = s.book === "mine" ? "me" : s[id]; return { me: sum.me + (who === "me" ? price : who === "both" ? price / 2 : 0), haru: sum.haru + (who === "haru" ? price : who === "both" ? price / 2 : 0) }; }, { me: 0, haru: 0 });
const DAYS = ["月", "火", "水", "木", "金", "土", "日"];
let trashAt = null;
const routines = [["book", "先月の家計簿をまとめる", "毎月 1 日の朝"], ["water", "ベランダの水やり", "雨でない日の朝"]];
const place = (of, words) => col("small", row(fix(photo(of)), col("none", T({ hinata: "珈琲ひなた", aoba: "麺処あおば", glass: "岬のガラス工房" }[of]), T(words, "small quiet"))), reacts(of));

/** 覚えていること。置き場所で、いつ使うかと誰に見えるかが決まる。 */
export const WHERE = { you: ["あなたのこと", "自分だけ"], ours: ["ふたりの家計簿", "ハルにも見える"], haru: ["ハルのこと", "自分だけ"] };
export const memories = [
  { id: "spicy", where: "you", words: "辛いものは苦手" }, { id: "walk", where: "you", words: "歩くのは 15 分まで" },
  { id: "beer", where: "ours", words: "ビールはハル", who: "haru" }, { id: "daily", where: "ours", words: "日用品は 2 人で分ける" },
  { id: "coffee", where: "haru", words: "コーヒーは浅煎りが好き" },
];
const known = (id) => memories.find((one) => one.id === id && !one.isForgotten);
const relearn = (who) => ["ビール、前はハルのだったけど、これからも変える?", { state: { keep: "once" }, view: col("medium", { part: "radio", key: "keep", options: [["once", "今回だけ"], ["on", "これからも"]] }, press("決める", (s) => {
  if (s.keep === "once") return ["今回だけにしました", "次もビールはハルで分けます"];
  const beer = known("beer"), was = { ...beer }; Object.assign(beer, { who, words: `ビールは${FACES[who][0]}` });
  return ["覚えました", `${beer.words}・ふたりの家計簿で使います`, () => Object.assign(beer, was)];
})) }];

/** iOS の位置情報の許可。ask, once, using, always, denied, rough のどれか。 */
export const location = { now: "ask" };
const SHOPS = [["kinari", "食堂きなり", "定食・17時から", 4], ["aoba", "麺処あおば", "ラーメン・保存してた店", 9], ["tomato", "トマトの庭", "洋食・予約なしで入れる", 13], ["spicy", "赤鍋", "担々麺・辛め", 6, "spicy"], ["walk", "丘のそば屋", "そば・日没まで", 22, "walk"]];
const found = (from) => ({ state: {}, view: col("medium", list(...SHOPS.filter(([, , , , not]) => !not || !known(not)).map(([, name, about, away]) => row(col("none", T(name), T(about, "small quiet")), fix(T(from === "rough" ? "" : `歩いて ${away} 分`, "small quiet"))))), { part: "uses", of: from === "rough" ? ["spicy"] : ["spicy", "walk"] }) });
export function nearby() {
  if (location.now === "ask") return ["いまいる所のまわりで探そうか。", { state: {}, view: col("small", press("現在地を使う", () => ({ ask: "using" })), { part: "button", isLesser: true, text: "場所を選ぶ", does: () => ({ say: elsewhere() }) }) }];
  if (location.now === "denied") return elsewhere();
  if (location.now === "rough") return ["だいたいの場所しか分からないから、歩く時間は出せないけど、このあたり。", found("rough"), { state: {}, view: { part: "button", isLesser: true, text: "今回だけ正確な位置を使う", does: () => ({ ask: "exact" }) } }];
  return ["いま行けるのはこのあたり。", found("here")];
}
const elsewhere = () => ["どのあたりで探す? 駅の名前を書いてもいいよ。", { state: { from: "家" }, view: col("medium", { part: "chips", key: "from", options: [["家", "家のまわり"], ["会社", "会社のまわり"]] }, press("ここで探す", (s) => ({ say: [`${s.from}からだと、このあたり。`, found("place")] }))) }];
export const PROMPTS = {
  using: ["位置情報の使用を許可しますか?", "近くの店を探すのに使います。位置は iPhone の地図検索だけに使い、Claude には送りません。", [["once", "一度だけ許可"], ["using", "アプリの使用中は許可"], ["denied", "許可しない"]]],
  always: ["アプリを使っていない時も許可しますか?", "行った所を、この iPhone の中だけに残します。", [["using", "アプリの使用中のみ"], ["always", "常に許可"]]],
  exact: ["正確な位置を一度だけ許可しますか?", "歩く時間を出すのに使います。", [["exact", "一度だけ許可"], ["rough", "許可しない"]]],
};

const ABOUT = { hinata: "カフェ・歩いて 5 分", aoba: "ごはん・駅の向こう", glass: "体験・車で 12 分" };
/** 付いている絵文字で絞る。付けた事実だけを使い、気持ちは言い当てない。 */
const reacted = (people) => {
  const shops = Object.keys(ABOUT).filter((of) => people.every((who) => Object.values(reactions[of]).some((all) => all.includes(who))));
  return shops.length === 0 ? ["いまはないよ。"] : [`${shops.length} つあったよ。`, { state: {}, view: list(...shops.map((of) => place(of, ABOUT[of]))) }];
};

export const ANSWERS = [
  { id: "print", idea: "お便りを渡す", picture: "print", words: /お便り|プリント|遠足/, bits: [
    "22日の金曜、8:20 に集合だって。晴れそうだけど、朝は寒いよ。",
    { state: { join: "yes" }, view: col("medium", { part: "weather", days: [["木", "cloud", "8°"], ["金", "sun", "10°"], ["土", "rain", "7°"]] },
      list({ part: "check", key: "a", text: "お弁当" }, { part: "check", key: "b", text: "水筒" }, { part: "check", key: "c", text: "レジャーシート" }),
      { part: "radio", key: "join", options: [["yes", "参加する"], ["no", "参加しない"]] },
      press("予定に入れる", () => ["冬の遠足を予定に入れました", "1月22日(金) 8:20"], { when: (s) => s.join === "yes" })) },
    "参加票は月曜までに出すみたい。"] },
  { id: "weekend", idea: "週末どこか行きたい", words: /週末|日曜|どこか/, bits: [
    "日曜は雨だから、屋内がよさそう。前に残してた版画展、24日で終わるよ。",
    { state: {}, view: card(col("medium", row(fix(photo("expo", "square")), col("small", T("海と灯台の版画展"), T("駅から歩いて 6 分・17時まで", "small quiet"))), { part: "weather", days: [["土", "sun", "12°"], ["日", "rain", "7°"]] }, press("日曜の予定に入れる", () => ["海と灯台の版画展を予定に入れました", "1月17日(日)"]))) }],
    next: ["ほかには?", ["雨でも平気なのは、あとはここかな。歩いて行けるのはカフェのほう。", { state: {}, view: list(place("hinata", "歩いて 5 分"), place("glass", "車で 12 分・16時まで")) }]] },
  { id: "receipt", idea: "レシートを渡す", picture: "receipt", words: /レシート|家計簿に/, bits: () => {
    const beer = known("beer"), split = { ...Object.fromEntries(goods.map(([id, , , who]) => [id, who])), beer: beer?.who ?? "both" };
    return [
      beer ? "2,880円だね。ハルと使ってる家計簿でいい? 分け方はこうしてみた。" : "2,880円だね。ハルと使ってる家計簿でいい? 全部 2 人で分けてあるよ。",
      { state: { book: "ours", ...split }, view: col("medium", { part: "chips", key: "book", options: [["ours", "ふたりの家計簿"], ["mine", "自分の家計簿"]] },
        list(...goods.map(([id, name, price]) => row(col("none", T(name), T(yen(price), "small quiet")), { ...fix({ part: "who", key: id }), if: (s) => s.book === "ours" }))),
        { part: "uses", of: ["beer"], if: (s) => s.book === "ours" },
        { ...row(T((s) => `私 ${yen(parts(s).me)}`, "title"), T((s) => `ハル ${yen(parts(s).haru)}`, "title")), if: (s) => s.book === "ours" },
        { ...T(yen(2880), "title"), if: (s) => s.book === "mine" },
        press("家計簿に入れる", (s) => s.book === "mine" ? ["自分の家計簿に入れました", yen(2880)] : ["ふたりの家計簿に入れました", `私 ${yen(parts(s).me)}・ハル ${yen(parts(s).haru)}`, null, beer && known("beer") && s.beer !== beer.who ? relearn(s.beer) : null])) }];
  }, next: ["今月あといくら?", ["あと 22,500円。外食が先月より少ないぶん、余裕あるよ。"]] },
  { id: "near", idea: "近くでごはん食べたい", words: /近く|この辺|ごはん食べ/, bits: () => nearby() },
  { id: "learn", idea: "ハルは牡蠣だめって覚えて", words: /って覚えて|牡蠣/, bits: () => {
    const oyster = memories.find((one) => one.id === "oyster");
    if (oyster && !oyster.isForgotten) return ["それ、もう覚えてるよ。", { state: {}, view: list({ part: "memory", of: "oyster" }) }];
    if (oyster) oyster.isForgotten = false; else memories.push({ id: "oyster", where: "haru", words: "牡蠣は食べられない" });
    return ["覚えたよ。ハルのことだから、自分にだけ見える所に。", { state: {}, view: list({ part: "memory", of: "oyster" }) }];
  }, next: ["何を覚えてる?", () => ANSWERS.find((one) => one.id === "memory").bits()] },
  { id: "memory", idea: "何を覚えてる?", words: /覚えて/, bits: () => ["いま覚えてるのはこれ。", { state: {}, view: col("medium", ...Object.entries(WHERE).flatMap(([where, [name, seen]]) => [T(`${name}(${seen})`, "small quiet"), list(...memories.filter((one) => one.where === where).map((one) => ({ part: "memory", of: one.id })))])) }] },
  { id: "reacted", idea: "ハルが絵文字つけた店は?", words: /絵文字|リアクション/, bits: () => reacted(["haru"]), next: ["2人ともつけたのは?", () => reacted(["haru", "me"])] },
  { id: "shops", idea: "行きたい店を見せて", words: /店|カフェ/, bits: ["ハルと見てるリストはこの 3 つ。", { state: {}, view: list(...Object.keys(ABOUT).map((of) => place(of, ABOUT[of]))) }] },
  { id: "today", idea: "今日のこと", words: /今日|振り返/, bits: () => [
    ...(location.now === "always" ? ["けっこう動いた日だったね。", { state: {}, view: { part: "time", items: [["10:05", "珈琲ひなた", "50 分"], ["11:20", "青果店", "15 分・1,240円"], ["13:05", "麺処あおば", "40 分・2,300円"], ["14:10", "運転", "35 分"], ["14:45", "灯台の岬", "1 時間 30 分"]] } }]
      : ["今日使ったのは 3,540円。", { state: {}, view: col("medium", { part: "time", items: [["11:30", "青果店", "1,240円"], ["13:40", "麺処あおば", "2,300円"]] }, ...(location.now === "denied" ? [] : [{ part: "button", isLesser: true, text: "行った所も残す", does: () => ({ ask: "always" }) }])) }]),
    "うちでは、ハルがこれをやってくれてた。",
    { state: {}, view: list(col("small", row(fix(photo("lamp")), T("廊下の電球を替えた")), reacts("lamp")), col("small", row(fix(photo("drain")), T("排水口の掃除")), reacts("drain"))) }],
    keeps: "今日のひとことに残しました" },
  { id: "routine", idea: "毎週木曜にゴミ出し教えて", words: /毎週|毎日|毎月|ゴミ/, bits: [
    "木曜の夜でいいかな。",
    { state: { days: ["木"], hour: 21 }, view: col("medium", { part: "chips", key: "days", many: true, options: DAYS.map((day) => [day, day]) }, { part: "stepper", key: "hour", min: 5, max: 23, unit: ":00" },
      press("これで頼む", (s) => { trashAt = `毎週${DAYS.filter((day) => s.days.includes(day)).join("・")} ${s.hour}:00`; return ["ゴミ出しを知らせます", trashAt, () => { trashAt = null; }]; }, { when: (s) => s.days.length > 0 })) }],
    next: ["ほかに頼んでることは?", ["いま頼まれてるのはこれだよ。", { state: { trash: true, book: true, water: true }, view: list(...[["trash", "ゴミ出し", () => trashAt], ...routines].map(([id, name, when]) => ({ ...row(col("none", T(name), T(when, "small quiet")), fix({ part: "switch", key: id, text: name })), if: () => id !== "trash" || trashAt !== null }))) }]] },
];
