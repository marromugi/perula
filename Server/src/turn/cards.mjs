// What Claude's `run` and `show` reach on the iPhone: everything the person keeps, as cards. The iPhone runs it without the word `export`, in a place that has nothing else. What must not get out is never given to it, since a script can reach all that is here.
/** What Claude did can't be done. Its message tells Claude what to do instead. */
export class Unusable extends Error {}
const no = (why) => {
  throw new Unusable(why);
};
const MOST_LETTERS = 12_000,
  MOST_MEMORY = 200,
  MOST_FORMS = 20;
/** Anything can be thrown, also what can't be put in words. */
const wordsOf = (error) => {
  try {
    return String(error?.message ?? error);
  } catch {
    return "言葉にできないものが投げられました";
  }
};
const cut = (words, most = MOST_LETTERS) =>
  words.length > most ? `${words.slice(0, most)}\n(長いので切りました)` : words;
const copy = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

const MOST_CHANGES = 50;
const ADDED = "added ";
const KINDS = new Set([
  "ノート",
  "記録",
  "もの",
  "店",
  "予定",
  "やること",
  "カレンダーの予定",
  "メモ",
]);
// What the iPhone made or read by itself, or keeps in a way of its own. Any other name is the person's to give.
const FIXED = new Set(
  "名前 ノート 予定 やること 作った時 日付 しまった お金 リンク 本文 要約 始まり 終わり 営業時間 行った 行った時 地域 住所 駅 位置 確か 写真 写真の文字 頼んだ言葉 明細 分担 記事 始まる時 について 答え 答えた時".split(
    " ",
  ),
);
const asksForMemos = (kind) => [kind].flat().includes("メモ");
const MEMO_FIELDS = new Set(["文章", "書いた時", "相手が書いた"]);
const isWords = (value) => typeof value === "string" && value.trim() !== "";
const PLANNED = ["やること", "予定"];
/** What draws a part of a pocket's page. A screen and a value stand for one thing each, and these for all of a kind. */
const LAID = {
  date: "日にちと予定",
  check: "やること",
  total: "記録と合計",
  album: "もの(写真)",
  notes: "メモ",
  map: "地図",
};
const SIZES = ["small", "medium", "large"];
/** What a pocket may be told by: the name of each icon, and what it goes with. The app has a picture of each. */
export const POCKET_ICONS = {
  inn: "宿、ホテル、旅館、民泊",
  travel: "旅行、旅の計画、荷造り",
  flight: "飛行機、空港、海外",
  train: "電車、駅、切符",
  car: "車、ドライブ、駐車場",
  boat: "船、島、クルーズ",
  bicycle: "自転車、サイクリング",
  tent: "キャンプ、テント、外遊び",
  mountain: "山、登山、景色",
  sea: "海、ビーチ、夏",
  bath: "お風呂、温泉、サウナ",
  place: "行きたい所、散歩、観光",
  map: "地図、道順、街歩き",
  world: "世界、外国、ことば",
  meal: "ごはん、レストラン、外食",
  noodles: "麺と汁もの、ラーメン、そば",
  fish: "魚、寿司、海鮮",
  burger: "軽い食事、バーガー、昼ごはん",
  pizza: "ピザ、イタリアン",
  cafe: "カフェ、喫茶店、コーヒー",
  cake: "ケーキ、甘いもの、誕生日",
  ice: "アイス、おやつ",
  bread: "パン、パン屋、朝ごはん",
  wine: "ワイン、バー、お酒",
  beer: "ビール、居酒屋、飲み会",
  cooking: "料理、レシピ、作りおき",
  bag: "買いもの、欲しいもの",
  cart: "日用品、スーパー、買い足し",
  shop: "お店、雑貨、市場",
  clothes: "服、コーデ、洋服",
  shoes: "靴、スニーカー",
  handbag: "バッグ、かばん、小物",
  gift: "贈りもの、プレゼント、お祝い",
  jewel: "指輪、宝石、アクセサリー",
  parcel: "荷物、通販、届くもの",
  furniture: "家具、いす、ソファ",
  paper: "レシート、会計、支払い",
  wallet: "家計、毎月のお金",
  savings: "貯金、ためる目標",
  bank: "銀行、役所、手続き",
  work: "仕事、会社、案件",
  laptop: "パソコン、機械、作業",
  calendar: "予定、行事、日程",
  idea: "アイデア、思いつき",
  chart: "記録、数字、変化",
  letter: "手紙、招待状、連絡",
  home: "家、住まい、引っ越し",
  room: "部屋、模様替え",
  laundry: "家事、洗濯、掃除",
  tools: "直す、作る、修理、DIY",
  health: "体のこと、薬、けが",
  hospital: "病院、通院、検査",
  tooth: "歯医者、歯",
  hair: "髪、美容院",
  baby: "子ども、赤ちゃん、育児",
  people: "家族、友だち、集まり",
  dog: "犬、散歩、ペット",
  cat: "猫、ペット",
  leaf: "植物、観葉植物、庭",
  key: "鍵、契約、賃貸",
  book: "本、読書、漫画",
  film: "映画、ドラマ、配信",
  music: "音楽、曲、演奏",
  live: "ライブ、コンサート、フェス",
  ticket: "チケット、展示、催し",
  art: "美術、絵、美術館",
  photo: "写真、カメラ",
  game: "ゲーム、遊び",
  gym: "運動、ジム、体づくり",
  sport: "スポーツ、試合、観戦",
  swim: "泳ぐ、プール",
  study: "勉強、学校、習いごと",
  wedding: "結婚式、式場、披露宴",
  party: "お祝い、パーティー、記念日",
  flower: "花、花屋、ブーケ",
  tree: "自然、公園、紅葉",
  snow: "冬、雪、スキー",
  sun: "夏、晴れの日",
  heart: "好きなもの、推し、お気に入り",
  pencil: "メモ、書きとめ",
  goal: "目標、やりたいこと",
  star: "星、とっておき",
};
/** In the order of the colours the app has. */
export const POCKET_COLORS = ["orange", "pink", "yellow", "leaf", "green", "sky", "blue", "purple"];
/** What each kind that can be added is given. */
const ADDING = {
  もの: ["name", "in", "link", "fields"],
  記録: ["in", "fields"],
  ノート: ["name", "date", "icon", "color"],
  やること: ["name", "in", "about", "link"],
  予定: ["name", "in", "about", "at", "link", "overlap"],
};
/** What a column of each type takes, as Claude is told it. */
const TYPES = { money: "{額, 通貨}", number: "数", moment: "2026-07-15 か 2026-07-15T10:00" };
/** Plans that begin less than this apart may be the same one, or can't both be gone to. */
const NEAR = 60 * 60 * 1000;
const LATE = "run が終わった後です。終わるのを await で待ってください";
const DAY = /^\d{4}(-\d{2}(-\d{2})?)?$/,
  MOMENT = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/;
function typeOf(value) {
  if (Array.isArray(value)) return "一覧";
  if (typeof value === "number") return "数";
  if (typeof value === "boolean") return "オンオフ";
  if (typeof value === "string")
    return MOMENT.test(value) ? "日時" : /^\d{4}-\d{2}-\d{2}$/.test(value) ? "日付" : "文字";
  return value?.カード === undefined ? "金額" : "カード";
}

/**
 * Opens what the iPhone gives, in which ids are long. Claude is told short ones, and what is drawn has the long ones again.
 * `distanceOf` takes two long ids, and knows the places that are not told here. `screens` checks and draws those Claude
 * writes.
 */
export function open(given, distanceOf, screens) {
  /** The looks of screens that were kept, by short ids. What was shown in one is never in it. */
  let forms = (given.forms ?? []).map(({ id, name, when, design }, at) => ({
    id: `f${at + 1}`,
    long: id,
    name,
    when,
    ...JSON.parse(design),
  }));
  let memories = copy(given.memories ?? []),
    made = 0,
    madeForms = 0,
    // The cards as they were before the script that runs, once it changes any.
    unwritten;
  const long = new Map(given.cards.map(({ id }, index) => [`c${index + 1}`, id]));
  const short = new Map([...long].map(([mine, theirs]) => [theirs, mine]));
  const points = (value) => {
    if (Array.isArray(value)) return value.map(points);
    if (typeof value?.カード !== "string") return value;
    return { カード: short.get(value.カード) ?? null };
  };
  const takes = new Map(given.cards.map((card) => [short.get(card.id), card.takes ?? []]));
  // How many there ever were, so that a new one never takes the name of one that is gone.
  let count = given.cards.length;
  const cards = given.cards.map(({ id, kind, name, in: home, shown = [], fields }) => ({
    id: short.get(id),
    kind,
    name,
    in: short.get(home) ?? null,
    also: shown.flatMap((note) => short.get(note) ?? []),
    fields: Object.fromEntries(Object.entries(fields).map(([key, value]) => [key, points(value)])),
  }));
  const byId = new Map(cards.map((card) => [card.id, card]));
  const theirNotes = new Set(
    given.cards.filter((card) => card.isNoteTheirs).map((card) => short.get(card.id)),
  );
  const columns = new Map(given.cards.map((card) => [short.get(card.id), card.columns ?? []]));
  const about = (memory) => (memory.about === "me" ? "me" : (short.get(memory.about) ?? null));

  const get = (id) => byId.get(id) ?? no(`${JSON.stringify(id)} というカードはありません`);
  const isIn = (card, note) => {
    const seen = new Set();
    const next = [card];
    for (let at = next.pop(); at; at = next.pop()) {
      for (const id of [at.in, ...at.also]) {
        if (id === note) return true;
        if (id === null || seen.has(id)) continue;
        seen.add(id);
        next.push(byId.get(id));
      }
    }
    return false;
  };
  const isPart = (day, value) =>
    DAY.test(day) && typeof value === "string" && ["-", "T"].includes(value[day.length]);
  const compared = (value, wanted) => {
    // An amount is only like one in the same currency, or like a number, which names none.
    if (typeof value?.額 === "number") {
      if (typeof wanted === "number") return [value.額, wanted];
      return value.通貨 === wanted?.通貨 ? [value.額, wanted.額] : [];
    }
    const [is, want] = [value?.カード ?? value, wanted?.カード ?? wanted];
    return typeof is === typeof want ? [is, want] : [];
  };
  const fits = (value, wanted) => {
    if (Array.isArray(value)) return value.some((one) => fits(one, wanted));
    if (Array.isArray(wanted)) return wanted.some((one) => fits(value, one));
    if (wanted === null || wanted === undefined) return value === undefined;
    if (value === undefined) return false;
    if (typeof wanted !== "object" || wanted.額 !== undefined || wanted.カード !== undefined) {
      const [is, want] = compared(value, wanted);
      return is !== undefined && (is === want || (isPart(want, is) && is.startsWith(want)));
    }
    if (Object.keys(wanted).some((key) => key !== "from" && key !== "to"))
      no("絞り込みは、値か、値の配列か、{from, to} です");
    const isFrom = ([is, from]) => is !== undefined && is >= from;
    // The whole of the last day, month, or year is in it.
    const isUpTo = ([is, to]) =>
      is !== undefined && (is <= to || (isPart(to, is) && is.startsWith(to)));
    const [from, to] = [wanted.from ?? undefined, wanted.to ?? undefined];
    return (
      (from === undefined || isFrom(compared(value, from))) &&
      (to === undefined || isUpTo(compared(value, to)))
    );
  };
  /** The words a person sees on a card. */
  const wordsOn = (value) => {
    if (typeof value?.カード === "string") return byId.get(value.カード)?.name ?? "";
    if (typeof value !== "object" || value === null) return String(value ?? "");
    return Object.values(value).map(wordsOn).join("\n");
  };
  const known = new Set(cards.flatMap(({ fields }) => Object.keys(fields)));
  const checkField = (field) =>
    known.has(field) ||
    no(`「${field}」という項目を持つカードはありません。項目は ${[...known].join("、")}`);

  /** One the iPhone doesn't have yet. */
  const isAdded = (id) => long.get(id)?.startsWith(ADDED);
  const checkWords = (what, words) =>
    (isWords(words) && words.trim().length <= 100) || no(`${what} は 100 文字までの言葉です`);
  const checkTakes = (note, kind) =>
    get(note).kind !== "ノート"
      ? no(`${note} はノートではありません`)
      : takes.get(note).includes(kind) || no(`${note} に「${kind}」は入れられません`);
  // As exactly as the iPhone keeps them.
  const isAmount = (value) => Number.isFinite(value) && Math.abs(value) < 1e15;
  const checkValue = (field, value) => {
    if (!isWords(field) || field.length > 30) no("項目の名前は 30 文字までです");
    if (value === null || isAmount(value)) return;
    if (isWords(value) && value.length <= 1000) return;
    if (
      Object.keys(value ?? {})
        .sort()
        .join() === "通貨,額" &&
      isAmount(value.額) &&
      /^[A-Z]{3}$/.test(value.通貨)
    )
      return;
    no(`「${field}」に入れられるのは、言葉、数、{額, 通貨}、消す時の null だけです`);
  };
  const isMoment = (at) => {
    if (typeof at !== "string" || !MOMENT.test(at)) return false;
    const day = new Date(`${at}:00Z`);
    return !Number.isNaN(day.valueOf()) && day.toISOString().startsWith(at);
  };
  const isDay = (day) => typeof day === "string" && day.length === 10 && isMoment(`${day}T00:00`);
  const checkDay = (day) => isDay(day) || no("date は 2026-07-15 の形です");
  const isObject = (value) => value?.constructor === Object;
  /** What is written in a record goes under the columns of its note, and is of their types. */
  const checkRecord = (note, fields) => {
    const own = columns.get(note);
    for (const [field, value] of Object.entries(fields)) {
      const { type } =
        own.find(({ name }) => name === field) ??
        no(`「${field}」という欄はありません。欄は ${own.map(({ name }) => name).join("、")}`);
      if (value === null) continue;
      checkValue(field, value);
      const fits =
        type === "money"
          ? typeof value === "object"
          : type === "number"
            ? typeof value === "number"
            : type === "moment"
              ? isDay(value) || isMoment(value)
              : typeof value === "string";
      if (!fits) no(`「${field}」に入れられるのは、${TYPES[type] ?? "言葉"} です`);
    }
  };
  /** What is said of a thing depends on whether it is in a note. */
  const checkFields = (home, fields) => {
    for (const [field, value] of Object.entries(fields)) {
      if (FIXED.has(field)) no(`「${field}」は変えられません`);
      if (field !== "メモ" && (field === "棚") !== (home === null))
        no(
          home === null
            ? `ノートに入っていないものに付けられるのは「メモ」と「棚」だけです`
            : `「棚」は、ノートに入っていないものだけに付けられます`,
        );
      checkValue(field, value);
    }
  };
  const fill = (card, fields) => {
    for (const [field, value] of Object.entries(fields))
      if (value === null) delete card.fields[field];
      else [card.fields[field]] = [copy(value), known.add(field)];
  };
  const write = (changes, change) => {
    if (changes.filter(({ does }) => !["remember", "forget"].includes(does)).length >= MOST_CHANGES)
      no(`一度に変えられるのは ${MOST_CHANGES} 枚までです`);
    unwritten ??= { cards: copy(cards), known: [...known], count, layouts: copy(layouts) };
    changes.push(change);
  };

  const checkLink = (link) =>
    (typeof link === "string" && link.length <= 2000 && /^https?:\/\/[^\s/?#]+\S*$/i.test(link)) ||
    no("link は https:// から始まる、空白の無いアドレスです");
  const checkAt = (at) => isMoment(at) || no("at は 2026-07-15T10:00 の形です");
  const checkAbout = (id) => get(id).kind === "もの" || no("about は「もの」の id です");
  const timeOf = (at) => (isMoment(at) ? Date.parse(`${at}:00Z`) : NaN);
  /** A plan is not put next to another one unseen. */
  const checkFree = (at, overlap, own) => {
    if (overlap === true) return;
    const near = cards.filter(
      ({ id, fields }) =>
        id !== own &&
        fields.答え === undefined &&
        Math.abs(timeOf(fields.始まる時) - timeOf(at)) < NEAR,
    );
    if (near.length > 0)
      no(
        `近い時刻に、もう予定があります: ${near.map(({ id, name, fields }) => `${id}「${name}」${fields.始まる時}`).join("、")}。同じことなら、足さずに perula.change でその予定を直してください。別のことなら、重なることを答えで本人に伝え、overlap: true を付けてください`,
      );
  };
  /** One of the person's plans or things to do, which is still ahead. */
  const checkPlanned = (card) => {
    if (isAdded(card.id))
      no(`${card.id} は足したばかりです。直すことは、足す時にまとめて渡してください`);
    if (card.fields.答え !== undefined) no(`${card.id} はもう済んでいるので、変えられません`);
  };
  /** Notes and records, which are not changed again in the question they were added in. */
  const rework = (changes, card, what) => {
    if (isAdded(card.id))
      no(`${card.id} は足したばかりです。直すことは、足す時にまとめて渡してください`);
    const isNote = card.kind === "ノート";
    const { name, date, away, fields, ...rest } = what;
    if (
      Object.keys(rest).length > 0 ||
      (isNote ? fields !== undefined : [name, date, away].some((one) => one !== undefined))
    )
      no(
        isNote
          ? "ノートの change には {name?, date?, away?} を渡してください"
          : "記録の change には {fields: {欄の名前: 値か null}} を渡してください",
      );
    if (isNote) {
      if ([name, date, away].every((one) => one === undefined)) no("変えることが 1 つもありません");
      if (name !== undefined) checkWords("name", name);
      if ((date !== undefined || away !== undefined) && card.fields.お金 !== undefined)
        no(`${card.id} は記録のノートなので、変えられるのは name だけです`);
      if (date !== undefined && date !== null) checkDay(date);
      if (away !== undefined && typeof away !== "boolean") no("away は true か false です");
    } else {
      if (!isObject(fields) || Object.keys(fields).length === 0)
        no("記録の change には {fields: {欄の名前: 値か null}} を渡してください");
      if (!byId.has(card.in)) no(`${card.id} のノートが見えないので、変えられません`);
      checkRecord(card.in, fields);
    }
    write(changes, {
      does: "change",
      kind: card.kind,
      id: long.get(card.id),
      ...(name !== undefined && { name: name.trim() }),
      ...(date !== undefined && { date }),
      ...(away !== undefined && { away }),
      ...(fields !== undefined && { fields: copy(fields) }),
    });
    if (name !== undefined) card.name = name.trim();
    if (date !== undefined) fill(card, { 日付: date });
    if (away !== undefined) fill(card, { しまった: away });
    if (fields !== undefined) fill(card, fields);
    return copy(card);
  };
  const arrange = (changes, card, { name, at, about: whose, link, overlap, done, ...rest }) => {
    checkPlanned(card);
    if (Object.keys(rest).length > 0)
      no(
        "予定とやることの change には {name?, at?, about?, link?, overlap?, done?} を渡してください",
      );
    if (done !== undefined && (done !== true || card.kind !== "やること"))
      no("done: true を付けられるのは「やること」だけです");
    if ([name, at, whose, link, done].every((one) => one === undefined))
      no("変えることが 1 つもありません");
    if (name !== undefined) checkWords("name", name);
    if (at !== undefined) {
      if (card.kind !== "予定")
        no("やることに時刻は付けられません。決まった時刻のことは「予定」です");
      checkAt(at);
      checkFree(at, overlap, card.id);
    }
    if (whose !== undefined && whose !== null) checkAbout(whose);
    if (link !== undefined && link !== null) checkLink(link);
    write(changes, {
      does: "change",
      kind: card.kind,
      id: long.get(card.id),
      ...(name !== undefined && { name: name.trim() }),
      ...(at !== undefined && { at }),
      ...(whose !== undefined && { about: whose === null ? null : long.get(whose) }),
      ...(link !== undefined && { link }),
      ...(done && { done }),
    });
    if (name !== undefined) card.name = name.trim();
    const now = {
      始まる時: at,
      について: whose && { カード: whose },
      リンク: link,
      ...(done && { 答え: "yes" }),
    };
    for (const [field, value] of Object.entries(now))
      if (value === null) delete card.fields[field];
      else if (value !== undefined) [card.fields[field]] = [value, known.add(field)];
    return copy(card);
  };

  /** A pocket's page: what it shows from the top, and what else it could. */
  const layouts = copy(given.layouts ?? []);
  const layoutOf = (id) => {
    const card = get(id);
    if (isAdded(id)) no(`${id} は足したばかりなので、並べ方はまだ変えられません`);
    const theirs = long.get(outermost(card).id);
    return (
      layouts.find(({ ids }) => ids.includes(theirs)) ??
      no(`${id} のポケットの並べ方は、ここでは変えられません`)
    );
  };
  const toldPart = ({ card, ...part }) => ({ ...part, ...(card && { card: short.get(card) }) });
  const keyOf = (part) => part.id ?? `${part.card} ${part.label}`;
  const SHAPE = "部品は {id か part, size?, card?, label?} の形です";
  const lay = (changes, id, parts) => {
    const layout = layoutOf(id);
    if (!Array.isArray(parts) || parts.length === 0 || parts.length > 30)
      no("lay には (id, [上から順の部品]) を渡してください。1 つ以上、30 までです");
    const now = new Map(layout.parts.map((part) => [keyOf(part), part]));
    const seen = new Set();
    const laid = parts.map((asked) => {
      if (!isObject(asked)) no(SHAPE);
      const { id: own, part, size, card, label, ...rest } = asked;
      if (Object.keys(rest).length > 0) no(SHAPE);
      if (size !== undefined && !SIZES.includes(size)) no(`size は ${SIZES.join("、")} です`);
      const old = now.get(own ?? part);
      if (own !== undefined && !old) no(`${own} という部品は、このポケットにありません`);
      let made = old ?? { id: part, part };
      if (!old && part === "value") {
        const it = get(card);
        if (isAdded(card) || it.kind === "カレンダーの予定") no(`${card} の値は出せません`);
        if (it.fields[label] === undefined) no(`${card} に「${label}」という項目はありません`);
        made = { part, card: long.get(card), label };
      } else if (!old && !layout.more.includes(part))
        no(
          Object.hasOwn(LAID, part ?? "")
            ? `このポケットに「${LAID[part]}」に出すものはありません`
            : `part は、value か、このポケットで足せる ${layout.more.join("、") || "(なし)"} です`,
        );
      const key = keyOf(made);
      if (seen.has(key)) no("同じ部品が 2 つあります");
      seen.add(key);
      return { ...made, size: size ?? old?.size ?? "medium" };
    });
    write(changes, { does: "lay", id: long.get(id), parts: copy(laid) });
    const left = layout.parts.filter((one) => Object.hasOwn(LAID, one.part) && !seen.has(one.id));
    layout.more = [...layout.more.filter((one) => !seen.has(one)), ...left.map((one) => one.part)];
    layout.parts = laid.map((part) => ({ ...part, id: keyOf(part) }));
    return layout.parts.map(toldPart);
  };

  /** How a pocket is told from the others, for this person alone. */
  const checkLook = ({ icon, color }) => {
    if (icon !== undefined && !Object.hasOwn(POCKET_ICONS, icon))
      no(
        `${JSON.stringify(icon)} というアイコンはありません。icon は ${Object.keys(POCKET_ICONS).join("、")} です`,
      );
    if (color !== undefined && !POCKET_COLORS.includes(color))
      no(`color は ${POCKET_COLORS.join("、")} です`);
  };
  const dress = (changes, id, look) => {
    const { icon, color } = look;
    if (icon === undefined && color === undefined) return;
    write(changes, {
      does: "dress",
      id,
      ...(icon !== undefined && { icon }),
      ...(color !== undefined && { color }),
    });
  };

  /**
   * The memos on a thing. They come under the name that articles had, and what was in one is among them. The iPhone goes
   * by what it was told last, so each time it is told all that is new, changed or gone since the question began.
   */
  const memosOn = (id) => {
    const card = get(id);
    if (card.kind !== "もの") no(`メモを付けられるのは「もの」です。${id} は「${card.kind}」です`);
    return { card, memos: card.fields.記事 ?? [] };
  };
  const checkMemo = (text) =>
    (isWords(text) && text.length <= 2000) ||
    no("text は 2000 文字までの言葉です。長い時は分けてください");
  const keepMemos = (changes, card, memos) => {
    const id = long.get(card.id);
    const before = given.cards.find((one) => one.id === id)?.fields.記事 ?? [];
    const was = new Map(before.map((memo) => [memo.id, memo.文章]));
    const left = new Set(memos.map((memo) => memo.id));
    write(changes, {
      does: "write",
      id,
      memos: memos
        .filter((memo) => memo.文章 !== was.get(memo.id))
        .map(({ id: old, 文章: text }) => ({ ...(old !== undefined && { id: old }), text })),
      gone: [...was.keys()].filter((old) => !left.has(old)),
    });
    if (memos.length === 0) delete card.fields.記事;
    else card.fields.記事 = memos;
    known.add("記事");
  };
  const addMemo = (changes, id, text) => {
    const { card, memos } = memosOn(id);
    checkMemo(text);
    if (memos.length >= 100) no("1 つのものに付けられるメモは 100 件までです");
    keepMemos(changes, card, [...memos, { 文章: text }]);
    return card;
  };
  const changeMemo = (changes, id, memo, text) => {
    const { card, memos } = memosOn(id);
    const old = memos.find((one) => one.id !== undefined && one.id === memo);
    if (!old) no(`${JSON.stringify(memo)} は、${id} に付いているメモの id ではありません`);
    if (old.相手が書いた) no("相手が書いたメモは、直すことも消すこともできません");
    if (old.文章 === undefined && old.見出し === undefined)
      no("写真など、言葉のないものは、直すことも消すこともできません");
    if (text === null) {
      keepMemos(
        changes,
        card,
        memos.filter((one) => one !== old),
      );
      return card;
    }
    checkMemo(text);
    const { 見出し: _, ...rest } = old;
    keepMemos(
      changes,
      card,
      memos.map((one) => (one === old ? { ...rest, 文章: text } : one)),
    );
    return card;
  };

  /** Each memo as a card, made anew each time, so that it is as the script left it. */
  const memoCards = () =>
    cards.flatMap((card) =>
      (card.fields.記事 ?? [])
        .map((memo) => ({ ...memo, 文章: memo.文章 ?? memo.見出し }))
        .filter((memo) => memo.文章 !== undefined)
        .map(({ id: memo, 文章, 書いた時, 相手が書いた }) => ({
          kind: "メモ",
          in: card.id,
          also: [],
          ...(memo !== undefined && { memo }),
          fields: {
            文章,
            ...(書いた時 !== undefined && { 書いた時 }),
            ...(相手が書いた && { 相手が書いた }),
          },
        })),
    );

  /** What one script can use. It puts what it changes in `changes`, until it is done. */
  const perulaFor = (changes, isDone) => ({
    find({ kind, in: note, text, ...where } = {}) {
      if (note !== undefined) get(note);
      const kinds = new Set(cards.map((card) => card.kind));
      const wanted = kind === undefined ? undefined : [kind].flat();
      // Whoever doesn't ask for memos counts and lists things, and finds the thing a memo is on by its words.
      const isForMemos = asksForMemos(kind);
      for (const field of Object.keys(where))
        if (field !== "name" && !(isForMemos && MEMO_FIELDS.has(field))) checkField(field);
      // That there is none yet of a kind the app has is an answer, and no mistake.
      if (wanted && !wanted.some((one) => kinds.has(one) || KINDS.has(one)))
        no(`種類「${wanted.join("、")}」のカードはありません。種類は ${[...kinds].join("、")}`);
      return copy(
        (isForMemos ? [...cards, ...memoCards()] : cards).filter(
          (card) =>
            (!wanted || wanted.includes(card.kind)) &&
            (note === undefined || isIn(card, note)) &&
            (text === undefined ||
              [card.name ?? "", ...Object.values(card.fields).map(wordsOn)].some((words) =>
                words.toLowerCase().includes(String(text).toLowerCase()),
              )) &&
            Object.entries(where).every(([key, want]) =>
              fits(key === "name" ? card.name : card.fields[key], want),
            ),
        ),
      );
    },
    get: (id) => copy(get(id)),
    total(list, field) {
      if (!Array.isArray(list)) no("total の 1 つ目は、カードの配列です");
      checkField(field);
      const sums = {};
      for (const { fields } of list) {
        const value = fields?.[field];
        const [amount, unit] = typeof value === "number" ? [value, ""] : [value?.額, value?.通貨];
        if (typeof amount === "number") sums[unit] = (sums[unit] ?? 0) + amount;
      }
      return sums;
    },
    layout(id) {
      const { parts, more } = layoutOf(id);
      const { tally } = layoutOf(id);
      return copy({
        parts: parts.map(toldPart),
        more,
        ...(tally && { tally: withShort(JSON.parse(tally)) }),
      });
    },
    tally(id, asked) {
      if (isDone()) no(LATE);
      const layout = layoutOf(id);
      if (asked === undefined)
        no("tally には (id, {label, tables, value, unit?, how} か null) を渡してください");
      const tally = asked === null ? undefined : tallyOf(asked);
      write(changes, { does: "tally", id: long.get(id), tally: tally?.kept ?? null });
      if (!tally) {
        delete layout.tally;
        return { tally: null };
      }
      layout.tally = tally.kept;
      const { text, counted, lacking } = tally.now;
      return {
        shows: `${text}${asked.unit ?? ""}`,
        counted: counted.length,
        lacking: lacking.map((one) => short.get(one)),
      };
    },
    dress(id, look) {
      if (isDone()) no(LATE);
      const pocket = outermost(get(id));
      if (pocket.kind !== "ノート" && isAdded(pocket.id))
        no(`${pocket.id} は足したばかりなので、その棚の見た目はまだ変えられません`);
      if (!isObject(look)) no("dress には (id, {icon?, color?}) を渡してください");
      const { icon, color, ...rest } = look;
      if (Object.keys(rest).length > 0 || (icon === undefined && color === undefined))
        no("dress には (id, {icon?, color?}) を渡してください");
      checkLook(look);
      dress(changes, long.get(pocket.id), look);
      return { id: pocket.id, ...copy(look) };
    },
    lay(id, parts) {
      if (isDone()) no(LATE);
      return copy(lay(changes, id, parts));
    },
    addMemo(id, text) {
      if (isDone()) no(LATE);
      return copy(addMemo(changes, id, text));
    },
    changeMemo(id, memo, text) {
      if (isDone()) no(LATE);
      return copy(changeMemo(changes, id, memo, text));
    },
    distance: (one, other) =>
      distanceOf(...[one, other].map((id) => long.get(get(id).id))) ??
      no(`${one} か ${other} は、場所の分からないカードです`),
    visits({ from, to } = {}) {
      if (!given.visits) no("行った所を見ることは、本人がまだ許していません");
      return given.visits
        .filter((visit) => fits(visit.from, { from, to }))
        .map(({ card, ...visit }) => ({ ...visit, card: short.get(card) ?? null }));
    },
    memories: () => memories.map((memory) => ({ ...memory, about: about(memory) })),
    remember({ id, about: whose, text, ...rest } = {}) {
      if (isDone()) no(LATE);
      if (Object.keys(rest).length > 0 || typeof text !== "string" || !text.trim())
        no("remember には {about, text} か {id, text} を渡してください");
      if (text.length > MOST_MEMORY) no(`覚えることは ${MOST_MEMORY} 文字までです`);
      const words = text.trim();
      if (id !== undefined) {
        const old =
          memories.find((memory) => memory.id === id) ?? no(`${id} という覚えはありません`);
        old.text = words;
        changes.push({ does: "remember", id, about: old.about, text: words });
        return { id, about: about(old), text: words };
      }
      if (isAdded(whose)) no(`${whose} は足したばかりなので、まだ覚えられません`);
      const theirs = whose === "me" ? "me" : long.get(get(whose).id);
      const same = memories.find((memory) => memory.about === theirs && memory.text === words);
      if (same) return { id: same.id, about: whose, text: words };
      do made += 1;
      while (memories.some((one) => one.id === `new${made}`));
      const memory = { id: `new${made}`, about: theirs, text: words };
      memories.push(memory);
      changes.push({ does: "remember", ...memory });
      return { id: memory.id, about: whose, text: words };
    },
    change(id, what = {}) {
      if (isDone()) no(LATE);
      const card = get(id);
      if (PLANNED.includes(card.kind)) return arrange(changes, card, what);
      if (card.kind === "ノート" || card.kind === "記録") return rework(changes, card, what);
      if (card.kind !== "もの")
        no(
          `直せるのは「もの」「記録」「ノート」「予定」「やること」です。${id} は「${card.kind}」です`,
        );
      if (isAdded(id)) no(`${id} は足したばかりです。直すことは、足す時にまとめて渡してください`);
      const { name, in: note, fields = {}, ...rest } = what;
      if (Object.keys(rest).length > 0 || fields?.constructor !== Object)
        no("change には (id, {name?, in?, fields?}) を渡してください");
      if (name === undefined && note === undefined && Object.keys(fields).length === 0)
        no("変えることが 1 つもありません");
      if (name !== undefined) checkWords("name", name);
      if (note !== undefined && note !== null) checkTakes(note, card.kind);
      const home = note === undefined ? card.in : note;
      checkFields(home, fields);
      if (fields.メモ !== undefined && theirNotes.has(id))
        no("相手が書いたメモは、直すことも消すこともできません。足すなら addMemo を使ってください");
      write(changes, {
        does: "change",
        id: long.get(id),
        ...(name !== undefined && { name: name.trim() }),
        ...(note !== undefined && { in: note === null ? null : long.get(note) }),
        ...(Object.keys(fields).length > 0 && { fields: copy(fields) }),
      });
      if (name !== undefined) card.name = name.trim();
      card.in = home;
      // What was known of it in the project stays behind.
      if (home === null)
        for (const field of Object.keys(card.fields))
          if (field !== "メモ" && field !== "棚" && !FIXED.has(field)) delete card.fields[field];
      fill(card, fields);
      return copy(card);
    },
    remove(id) {
      if (isDone()) no(LATE);
      const card = get(id);
      if (card.kind === "ノート")
        no("ノートは消せません。使わなくなったノートは change の away: true で片付けられます");
      if (![...PLANNED, "もの", "記録"].includes(card.kind))
        no(`消せるのは「もの」「記録」「予定」「やること」です。${id} は「${card.kind}」です`);
      if (PLANNED.includes(card.kind)) checkPlanned(card);
      else if (isAdded(id)) no(`${id} は足したばかりなので、消せません`);
      write(changes, { does: "remove", kind: card.kind, id: long.get(id) });
      cards.splice(cards.indexOf(card), 1);
      byId.delete(id);
      return { removed: id };
    },
    add({
      kind,
      name,
      in: note,
      about: whose,
      at,
      link,
      overlap,
      date,
      icon,
      color,
      fields = {},
      ...rest
    } = {}) {
      if (isDone()) no(LATE);
      if (kind === "やること" && at !== undefined)
        no("やることに時刻は付けられません。決まった時刻のことは「予定」です");
      const shape = ADDING[kind] ?? no(`足せるのは ${Object.keys(ADDING).join("、")} です`);
      const given = { name, in: note, about: whose, at, link, overlap, date, icon, color };
      if (Object.keys(fields ?? {}).length > 0) given.fields = fields;
      if (
        Object.keys(rest).length > 0 ||
        !isObject(fields) ||
        Object.entries(given).some(([key, value]) => value !== undefined && !shape.includes(key))
      )
        no(`「${kind}」の add に渡せるのは ${shape.join("、")} です`);
      const isRecord = kind === "記録";
      // Something with a link is read by the iPhone, which finds what it is called.
      if (!isRecord && !(kind === "もの" && name === undefined && link !== undefined))
        checkWords("name", name);
      if (note !== undefined) checkTakes(note, kind);
      if (whose !== undefined) checkAbout(whose);
      if (link !== undefined) checkLink(link);
      if (date !== undefined) checkDay(date);
      checkLook({ icon, color });
      if (kind === "予定" && !isMoment(at)) no("予定には at が要ります。2026-07-15T10:00 の形です");
      if (kind === "予定") checkFree(at, overlap);
      if (kind === "もの") checkFields(note ?? null, fields);
      if (isRecord) {
        if (note === undefined) no("記録には in が要ります。記録のノートの id です");
        if (Object.values(fields).every((value) => value === null))
          no("記録には fields: {欄の名前: 値} が要ります");
        checkRecord(note, fields);
      }
      const theirs = `${ADDED}${count + 1}`,
        id = `c${count + 1}`;
      const written = Object.fromEntries(
        Object.entries(fields).filter(([, value]) => value !== null),
      );
      write(changes, {
        does: "add",
        id: theirs,
        kind,
        ...(name !== undefined && { name: name.trim() }),
        ...(note !== undefined && { in: long.get(note) }),
        ...(whose !== undefined && { about: long.get(whose) }),
        ...(at !== undefined && { at }),
        ...(link !== undefined && { link }),
        ...(date !== undefined && { date }),
        ...(Object.keys(written).length > 0 && { fields: copy(written) }),
      });
      dress(changes, theirs, { icon, color });
      count += 1;
      long.set(id, theirs);
      if (kind === "ノート") {
        takes.set(id, ["もの", ...PLANNED]);
        columns.set(id, []);
      }
      const card = {
        id,
        kind,
        name: name?.trim(),
        in: note ?? null,
        also: [],
        fields: {
          ...(at !== undefined && { 始まる時: at }),
          ...(whose !== undefined && { について: { カード: whose } }),
          ...(link !== undefined && { リンク: link }),
          ...(date !== undefined && { 日付: date }),
        },
      };
      fill(card, written);
      cards.push(card);
      byId.set(id, card);
      return copy(card);
    },
    forget(id) {
      if (isDone()) no(LATE);
      if (!memories.some((memory) => memory.id === id)) no(`${id} という覚えはありません`);
      memories = memories.filter((memory) => memory.id !== id);
      changes.push({ does: "forget", id });
      return { forgot: id };
    },
    form(id) {
      const { long: _, ...form } = formOf(id);
      return copy(form);
    },
    dropForm(id) {
      if (isDone()) no(LATE);
      const gone = formOf(id);
      forms = forms.filter((form) => form !== gone);
      changes.push({ does: "dropForm", id: gone.long });
      return { dropped: id };
    },
  });

  const putBack = (old) => {
    for (const { id } of cards.splice(0, cards.length, ...old.cards)) byId.delete(id);
    for (const card of cards) byId.set(card.id, card);
    count = old.count;
    layouts.splice(0, layouts.length, ...old.layouts);
    known.clear();
    for (const field of old.known) known.add(field);
  };

  let last = Promise.resolve();
  /** Runs what Claude wrote, one script after another. All of its changes are given back, or none. */
  const run = (code) => (last = last.then(() => runOne(code)));
  async function runOne(code) {
    const before = [copy(memories), made, forms],
      changes = [],
      logs = [];
    unwritten = undefined;
    let isDone = false;
    const say = (value) =>
      typeof value === "string" ? value : (JSON.stringify(value) ?? "undefined");
    const console = { log: (...values) => logs.push(values.map(say).join(" ")) };
    const told = () => (logs.length > 0 ? `\nlog:\n${logs.join("\n")}` : "");
    try {
      const Script = (async () => {}).constructor;
      const value = await new Script("perula", "console", code)(
        perulaFor(changes, () => isDone),
        console,
      );
      return { failed: false, output: cut(`${JSON.stringify(value) ?? "null"}${told()}`), changes };
    } catch (error) {
      [memories, made, forms] = before;
      if (unwritten) putBack(unwritten);
      return { failed: true, output: cut(`誤り: ${wordsOf(error)}${told()}`), changes: [] };
    } finally {
      isDone = true;
    }
  }

  /** What there is, in few enough words to go along with every question. */
  function overview() {
    const isNote = (card) => card?.kind === "ノート";
    const inside = Map.groupBy(cards, (card) => (isNote(byId.get(card.in)) ? card.in : null));
    const seen = new Set();
    const label = ({ id, name }) => (name ? `${id}「${name}」` : id);
    const told = (whose) => {
      const all = memories.filter((memory) => about(memory) === whose).map(({ text }) => text);
      return all.length > 0 ? ` 覚えていること: ${all.join("、")}` : "";
    };
    const lines = (note, deep) => {
      if (seen.has(note.id)) return [];
      seen.add(note.id);
      const here = inside.get(note.id) ?? [];
      const own = columns.get(note.id).map(({ name, type }) => `${name}(${type})`);
      const count = here.filter((card) => !isNote(card)).length;
      return [
        `${"  ".repeat(deep)}- ${label(note)} ${count} 枚${note.fields.日付 ? ` 日付 ${note.fields.日付}` : ""}${own.length > 0 ? ` 欄: ${own.join("、")}` : ""}${told(note.id)}`,
        ...here.filter(isNote).flatMap((child) => lines(child, deep + 1)),
      ];
    };
    // Those in a circle are in none that stands at the top.
    const notes = [...(inside.get(null) ?? []), ...cards].filter(isNote);
    const kinds = [...Map.groupBy(cards, ({ kind }) => kind)].map(([kind, all]) => {
      const fields = new Map(
        all.flatMap((card) =>
          Object.entries(card.fields).map(([key, value]) => [key, typeOf(value)]),
        ),
      );
      return `- ${kind} ${all.length} 枚: ${[...fields].map(([key, type]) => `${key}(${type})`).join("、")}`;
    });
    const others = cards.filter((card) => !isNote(card) && told(card.id));
    const looks = forms.map(({ id, name, when, tables }) => {
      const needs = Object.entries(tables).map(([table, keys]) => `${table}{${keys.join(", ")}}`);
      return `- ${id}「${name}」 ${when}。tables: ${needs.join(" ") || "なし"}`;
    });
    // Each has room of its own, so that much of one never takes the place of another.
    return [
      cut(`本人(me)${told("me")}`, 5000),
      cut(["ノート:", ...notes.flatMap((note) => lines(note, 0))].join("\n"), 7000),
      cut(["種類と、使われている項目:", ...kinds].join("\n"), 4000),
      ...(others.length > 0
        ? [
            cut(
              [
                "ほかに覚えていること:",
                ...others.map((card) => `- ${label(card)}${told(card.id)}`),
              ].join("\n"),
              3000,
            ),
          ]
        : []),
      ...(looks.length > 0 ? [cut(["残した見せ方:", ...looks].join("\n"), 4000)] : []),
    ].join("\n");
  }

  const list = (value, each) => Array.isArray(value) && value.length > 0 && value.every(each);
  const whenOf = ({ fields }) => fields.始まる時 ?? fields.始まり ?? fields.日付 ?? "";
  /** The note a card is in at last, or a thing that is in none, whose shelf the iPhone knows. */
  function outermost(card) {
    const seen = new Set();
    let top = card;
    while (byId.has(top.in) && !seen.has(top.id)) {
      seen.add(top.id);
      top = byId.get(top.in);
    }
    return top.kind === "ノート" || top.kind === "もの"
      ? top
      : no(`${card.id} はポケットに入っていません。cards で出してください`);
  }
  const isClock = (it) => typeof it === "string" && /^([01]?\d|2[0-3]):[0-5]\d$/.test(it);
  const PARTS = {
    words: ({ text }) => isWords(text) && { text },
    cards({ ids, fields = [] }) {
      if (!list(ids, isWords) || !Array.isArray(fields)) return false;
      const all = [...new Set(ids)].map(get);
      const added = ids.find(isAdded);
      if (added) no(`${added} は足したばかりです。足したものは iPhone が答えの後に見せます`);
      for (const field of fields)
        if (!all.some((card) => Object.hasOwn(card.fields, field)))
          no(`「${field}」という項目は、どのカードにもありません`);
      const sorted = all.every(whenOf)
        ? all.toSorted(
            (one, other) => (whenOf(one) > whenOf(other)) - (whenOf(one) < whenOf(other)),
          )
        : all;
      return {
        cards: sorted.map(({ id, name, fields: values }) => ({
          id: long.get(id),
          name: name ?? "",
          facts: fields.flatMap((field) =>
            values[field] === undefined ? [] : { name: field, value: named(values[field]) },
          ),
        })),
      };
    },
    // Without ids it is all of them, which only the iPhone knows.
    pockets({ ids }) {
      if (ids === undefined) return {};
      if (!list(ids, isWords)) return false;
      const all = new Set(ids.map((id) => outermost(get(id))));
      return {
        pockets: [...all].map(({ id, name }) => ({
          id: long.get(id),
          name: name ?? "",
          facts: [],
        })),
      };
    },
    times: ({ items }) =>
      list(items, (it) => isClock(it?.at) && isWords(it.label)) && {
        items: items.map(({ at, label, note }) => ({ at, label, ...(isWords(note) && { note }) })),
      },
    bars: ({ items, unit }) =>
      list(items, (it) => isWords(it?.label) && Number.isFinite(it.value) && it.value >= 0) && {
        items: items.map(({ label, value }) => ({ label, value })),
        ...(isWords(unit) && { unit }),
      },
    check: ({ items }) => list(items, isWords) && { items },
    choice: ({ options }) =>
      list(options, isWords) && options.length > 1 && options.length <= 6 && { options },
    map({ ids, by, at = [] }) {
      if (!list(ids, isWords) || ids.length > 10) return false;
      if (by !== undefined && !["walk", "car", "transit"].includes(by)) return false;
      if (!Array.isArray(at) || !at.every((it) => it === "" || isClock(it))) return false;
      if (at.length > 0 && at.length !== ids.length) no("map の at は、ids と同じ数だけ要ります");
      const isSomewhere = ({ id }) => distanceOf(long.get(id), long.get(id)) !== undefined;
      return {
        stops: ids.map((id, index) => {
          const card = get(id);
          // A plan is where what it is about is.
          const about = byId.get(card.fields.について?.カード);
          const there =
            [card, about].find((one) => one && long.has(one.id) && isSomewhere(one)) ??
            no(`${id} は場所の分からないカードなので、地図に出せません`);
          const planned = card.fields.始まる時?.split?.("T")[1];
          const when = at[index] || planned;
          return { id: long.get(there.id), name: there.name ?? "", ...(when && { at: when }) };
        }),
        ...(by && { by }),
      };
    },
    screen: (block) => screenOf(block),
    form({ id, tables = {} }) {
      const form = formOf(id);
      const data = dataFor(tables);
      for (const [table, keys] of Object.entries(form.tables)) {
        if (!Array.isArray(data[table])) no(`${id} には tables の ${table} が要ります`);
        const lacking = keys.filter((key) => data[table].some((row) => !Object.hasOwn(row, key)));
        if (lacking.length > 0) no(`${id} の ${table} には ${lacking.join("、")} も要ります`);
      }
      return { type: "screen", ...screenOf({ tables, state: form.state, groups: form.groups }) };
    },
    forms({ ids }) {
      if (ids !== undefined && !list(ids, isWords)) return false;
      const all = ids?.map(formOf) ?? forms;
      if (all.length === 0) no("残した見せ方はまだありません。言葉で答えてください");
      return { forms: all.map(({ long: id, name, when }) => ({ id, name, when })) };
    },
    memories: ({ ids }) =>
      list(ids, isWords) && {
        memories: ids.map((id) => {
          const memory =
            memories.find((one) => one.id === id) ?? no(`${id} という覚えはありません`);
          return { id, text: memory.text, of: byId.get(about(memory))?.name ?? null };
        }),
      },
  };
  const named = (value) => {
    if (Array.isArray(value)) return value.map(named);
    return value?.カード === undefined ? value : (byId.get(value.カード)?.name ?? null);
  };

  /** The rows a screen goes over, told by their long ids, since it is kept longer than the short ones are. */
  const plainOf = (value) => {
    if (value === undefined) return null;
    if (Array.isArray(value)) return value.map(plainOf).join("、");
    if (value?.カード !== undefined) return byId.get(value.カード)?.name ?? "";
    return typeof value?.額 === "number" ? value.額 : value;
  };
  /** What was found on the web, which is no card. */
  function rowsFor(table, { rows, ...rest }) {
    if (Object.keys(rest).length > 0) no(`tables の ${table} は、rows か find のどちらかです`);
    if (!Array.isArray(rows) || rows.length > 30) no(`${table} の rows は 30 件までの一覧です`);
    const isPlain = (row) =>
      typeof row?.name === "string" &&
      Object.entries(row).every(
        ([key, value]) =>
          /^[a-z][A-Za-z_]*$/.test(key) &&
          key !== "id" &&
          (value === null || ["string", "number", "boolean"].includes(typeof value)),
      );
    if (!rows.every(isPlain))
      no(`${table} の rows は {name: 名前, 英字の名前: 文字か数} の一覧です`);
    const keys = [...new Set(rows.flatMap((row) => Object.keys(row)))];
    return rows.map((row, index) => ({
      id: `${table}${index + 1}`,
      ...Object.fromEntries(keys.map((key) => [key, row[key] ?? ""])),
    }));
  }
  function dataFor(tables = {}) {
    const reads = perulaFor([], () => true);
    const data = { today: given.today ?? "" };
    const isObject = (it) => typeof it === "object" && it !== null && !Array.isArray(it);
    if (!isObject(tables)) no("tables は {名前: {find, take}} の形です");
    for (const [table, asked] of Object.entries(tables)) {
      if (isObject(asked) && asked.rows !== undefined) {
        data[table] = rowsFor(table, asked);
        continue;
      }
      const { find: which = {}, take = {}, ...rest } = isObject(asked) ? asked : {};
      if (!isObject(asked) || !isObject(which) || !isObject(take))
        no(`tables の ${table} は {find: {…}, take: {…}} の形です`);
      if (Object.keys(rest).length > 0) no(`tables の ${table} に書けるのは find と take です`);
      const rows = reads.find(which);
      for (const [key, field] of Object.entries(take)) {
        if (!/^[a-z][A-Za-z_]*$/.test(key) || ["id", "name"].includes(key))
          no(`take の ${key} は使えません。英字だけの、id と name 以外の名前にしてください`);
        if (!(asksForMemos(which.kind) && MEMO_FIELDS.has(field))) checkField(field);
        const kinds = new Set(rows.flatMap(({ fields }) => fields[field]?.通貨 ?? []));
        if (kinds.size > 1)
          no(
            `「${field}」に ${[...kinds].join("、")} が混ざっています。find で 1 つの通貨に絞ってください`,
          );
      }
      data[table] = rows.map(({ id, in: home, name, fields }) => ({
        // A memo stands for the thing it is on, which is what opens.
        id: long.get(id ?? home),
        name: name ?? "",
        ...Object.fromEntries(
          Object.entries(take).map(([key, field]) => [key, plainOf(fields[field])]),
        ),
      }));
    }
    return data;
  }
  const swapped = (words, names) =>
    words.replace(/(?<![\w-])[\w-]+(?![\w-])/g, (word) => names.get(word) ?? word);
  /** What was found on the web names no card, though a word in it may look as if it did. */
  function renamed(design, names) {
    const isFound = (table) => table?.rows !== undefined;
    const tables = Object.entries(design.tables ?? {});
    const own = Object.fromEntries(tables.filter(([, table]) => !isFound(table)));
    const found = Object.fromEntries(tables.filter(([, table]) => isFound(table)));
    const fresh = JSON.parse(swapped(JSON.stringify({ ...design, tables: own }), names));
    return { ...fresh, tables: { ...fresh.tables, ...found } };
  }
  const withShort = (design) => renamed(design, short);
  /** A screen with every id a long one, once nothing is wrong with it. */
  function screenOf(written) {
    const design = renamed(written, long);
    delete design.type;
    delete design.keep;
    // The tables are looked up with the short ones, as a script would.
    const data = dataFor(written.tables);
    const faults = screens.faultsIn(design, data);
    if (faults.length > 0) no(swapped(faults.join("\n"), short));
    return { design: JSON.stringify(design) };
  }
  function formOf(id) {
    return forms.find((form) => form.id === id) ?? no(`${id} という見せ方は残っていません`);
  }
  /** Every string in it, wherever it stands. */
  const stringsIn = (it) =>
    typeof it === "string"
      ? [it]
      : typeof it === "object" && it !== null
        ? Object.values(it).flatMap(stringsIn)
        : [];
  /**
   * The look of a screen that was found right, to be filled anew another time. It holds nothing of what it was filled
   * with, since it outlives that.
   */
  function keptForm({ keep, tables = {}, state = {}, groups }) {
    if (!isObject(keep)) no("keep は {name, when} の形です");
    const { id, name, when, ...rest } = keep;
    if (Object.keys(rest).length > 0 || !isWords(name) || !isWords(when))
      no("keep は {name, when} か、直す時の {id, name, when} です");
    if (name.length > 20 || when.length > 80)
      no("keep の name は 20 文字、when は 80 文字までです");
    const old = id === undefined ? undefined : formOf(id);
    const same = forms.find((form) => form !== old && form.name === name.trim());
    if (same)
      no(`「${same.name}」はもう ${same.id} にあります。直すなら keep に id を付けてください`);
    if (!old && forms.length >= MOST_FORMS)
      no(`残せる見せ方は ${MOST_FORMS} 個までです。keep を外して出してください`);
    const data = dataFor(tables);
    const rows = Object.values(data).filter(Array.isArray).flat();
    const inside = new Set(
      rows.flatMap((row) =>
        Object.entries(row)
          .filter(([key]) => key !== "id")
          .map(([, value]) => String(value ?? "").trim())
          .filter((value) => value.length > 1 && !/^(?:\d{1,2}|true|false)$/.test(value)),
      ),
    );
    for (const words of [name, when, ...stringsIn([state, groups])]) {
      const held =
        [...inside].find((value) => words.includes(value)) ??
        words.match(/https?:\/\/\S+|\d{4}-\d{2}-\d{2}/)?.[0] ??
        words.match(/(?<![\w-])[\w-]+(?![\w-])/g)?.find((word) => long.has(word));
      if (held)
        no(
          `残す見せ方に、今回の中身「${held}」が入っています(${words})。{i.name} のように行から出すか、keep を外してください`,
        );
    }
    const form = {
      name: name.trim(),
      when: when.trim(),
      tables: Object.fromEntries(
        Object.keys(tables).map((table) => [
          table,
          [...new Set(data[table].flatMap((row) => Object.keys(row)))].filter(
            (key) => key !== "id",
          ),
        ]),
      ),
      state: copy(state),
      groups: copy(groups),
    };
    return { old, form };
  }
  /** Puts it among the others, and tells what the iPhone is to keep. */
  function keepForm({ old, form }) {
    if (!old) madeForms += 1;
    const { name, when, ...design } = form;
    const kept = old
      ? { id: old.id, long: old.long, ...form }
      : { id: `f${(given.forms ?? []).length + madeForms}`, long: `newForm${madeForms}`, ...form };
    forms = old ? forms.map((one) => (one === old ? kept : one)) : [...forms, kept];
    return { does: "keepForm", id: kept.long, name, when, design: JSON.stringify(design) };
  }
  /** The number at the head of a pocket with every id a long one, and what it comes to, once nothing is wrong with it. */
  function tallyOf(written) {
    if (!isObject(written)) no("上の数字は {label, tables, value, unit?, how} の形です");
    const tally = JSON.parse(swapped(JSON.stringify(written), long));
    // What was added just now has no id that lasts.
    if (JSON.stringify(tally).includes(ADDED)) no("足したばかりのカードは、式で指せません");
    const data = dataFor(written.tables);
    const faults = screens.faultsInTally(tally, data);
    const now = faults.length === 0 ? screens.tallied(tally, data) : undefined;
    if (!now || now.failed !== undefined)
      no(swapped([...faults, now?.failed ?? ""].join("\n"), short));
    return { kept: JSON.stringify(tally), now };
  }
  /** One that is kept, as of the day `on`, or today. */
  function counted(kept, on) {
    try {
      const tally = JSON.parse(kept);
      const data = dataFor(withShort({ tables: tally.tables }).tables);
      if (on) data.today = on;
      const { label, unit = "", how } = tally;
      return { label, unit, how, ...screens.tallied(tally, data) };
    } catch (error) {
      if (!(error instanceof Unusable)) throw error;
      return { failed: error.message };
    }
  }
  /** A screen that is kept, over the cards as they are now. `state` is what its last press left. */
  function draw(kept, state, press) {
    try {
      const design = JSON.parse(kept);
      const data = dataFor(withShort({ tables: design.tables ?? {} }).tables);
      const now = press ? screens.set(design, data, state, press.bind, press.now) : state;
      return screens.drawn(design, data, now ?? undefined);
    } catch (error) {
      if (!(error instanceof Unusable)) throw error;
      return { failed: error.message };
    }
  }

  /** Looks up what Claude only pointed at, or says why it can't be shown. */
  function show(input) {
    try {
      const blocks = input?.blocks;
      if (!Array.isArray(blocks) || blocks.length === 0) no("blocks が要ります");
      if (blocks.length > 12) no("blocks は 12 個までです");
      if (blocks.every((block) => block?.type === "words"))
        no("言葉だけなら、show を使わずに書いてください");
      const all = blocks.map((block, index) => {
        const at = `blocks[${index}]`;
        if (!Object.hasOwn(PARTS, block?.type))
          no(`${at}: 「${block?.type}」という部品はありません`);
        const drawn = PARTS[block.type](block);
        return drawn ? { type: block.type, ...drawn } : no(`${at}: ${block.type} の形が違います`);
      });
      const keeping = blocks.filter(({ type, keep }) => type === "screen" && keep !== undefined);
      if (keeping.length > 1) no("一度に残せる見せ方は 1 つです");
      // Only once nothing of the answer is wrong, since all of it comes again otherwise.
      const changes = keeping.map(keptForm).map(keepForm);
      if (changes.length > 0)
        all.push({
          type: "forms",
          forms: changes.map(({ id, name, when }) => ({ id, name, when })),
        });
      return { blocks: all, ...(changes.length > 0 && { changes }) };
    } catch (error) {
      if (!(error instanceof Unusable)) throw error;
      return { failed: error.message };
    }
  }
  return { run, show, draw, count: counted, overview };
}
