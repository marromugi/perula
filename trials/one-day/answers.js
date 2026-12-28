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
  { id: "receipt", idea: "レシートを渡す", picture: "receipt", words: /レシート|家計簿に/, bits: [
    "2,880円だね。ハルと使ってる家計簿でいい? ビールはハルの、って前に決めてたから、そう分けてみた。",
    { state: { book: "ours", ...Object.fromEntries(goods.map(([id, , , who]) => [id, who])) }, view: col("medium", { part: "chips", key: "book", options: [["ours", "ふたりの家計簿"], ["mine", "自分の家計簿"]] },
      list(...goods.map(([id, name, price]) => row(col("none", T(name), T(yen(price), "small quiet")), { ...fix({ part: "who", key: id }), if: (s) => s.book === "ours" }))),
      { ...row(T((s) => `私 ${yen(parts(s).me)}`, "title"), T((s) => `ハル ${yen(parts(s).haru)}`, "title")), if: (s) => s.book === "ours" },
      { ...T(yen(2880), "title"), if: (s) => s.book === "mine" },
      press("家計簿に入れる", (s) => s.book === "ours" ? ["ふたりの家計簿に入れました", `私 ${yen(parts(s).me)}・ハル ${yen(parts(s).haru)}`] : ["自分の家計簿に入れました", yen(2880)])) }],
    next: ["今月あといくら?", ["あと 22,500円。外食が先月より少ないぶん、余裕あるよ。"]] },
  { id: "shops", idea: "行きたい店を見せて", words: /店|カフェ|ごはん/, bits: ["ハルと見てるリストはこの 3 つ。", { state: {}, view: list(place("hinata", "カフェ・歩いて 5 分"), place("aoba", "ごはん・駅の向こう"), place("glass", "体験・車で 12 分")) }] },
  { id: "today", idea: "今日のこと", words: /今日|振り返/, bits: [
    "けっこう動いた日だったね。",
    { state: {}, view: { part: "time", items: [["10:05", "珈琲ひなた", "50 分"], ["11:20", "青果店", "15 分・1,240円"], ["13:05", "麺処あおば", "40 分・2,300円"], ["14:10", "運転", "35 分"], ["14:45", "灯台の岬", "1 時間 30 分"]] } },
    "うちでは、ハルがこれをやってくれてた。",
    { state: {}, view: list(col("small", row(fix(photo("lamp")), T("廊下の電球を替えた")), reacts("lamp")), col("small", row(fix(photo("drain")), T("排水口の掃除")), reacts("drain"))) }],
    keeps: "今日のひとことに残しました" },
  { id: "routine", idea: "毎週木曜にゴミ出し教えて", words: /毎週|毎日|毎月|ゴミ/, bits: [
    "木曜の夜でいいかな。",
    { state: { days: ["木"], hour: 21 }, view: col("medium", { part: "chips", key: "days", many: true, options: DAYS.map((day) => [day, day]) }, { part: "stepper", key: "hour", min: 5, max: 23, unit: ":00" },
      press("これで頼む", (s) => { trashAt = `毎週${DAYS.filter((day) => s.days.includes(day)).join("・")} ${s.hour}:00`; return ["ゴミ出しを知らせます", trashAt, () => { trashAt = null; }]; }, { when: (s) => s.days.length > 0 })) }],
    next: ["ほかに頼んでることは?", ["いま頼まれてるのはこれだよ。", { state: { trash: true, book: true, water: true }, view: list(...[["trash", "ゴミ出し", () => trashAt], ...routines].map(([id, name, when]) => ({ ...row(col("none", T(name), T(when, "small quiet")), fix({ part: "switch", key: id, text: name })), if: () => id !== "trash" || trashAt !== null }))) }]] },
];
