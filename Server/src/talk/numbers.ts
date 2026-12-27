const DIGITS = "〇一二三四五六七八九";
const ONES = "zero one two three four five six seven eight nine ten eleven twelve thirteen".split(
  " ",
);
ONES.push(..."fourteen fifteen sixteen seventeen eighteen nineteen".split(" "));
const TENS = "twenty thirty forty fifty sixty seventy eighty ninety".split(" ");
const SMALL: Record<string, number> = { 十: 10, 百: 100, 千: 1000, hundred: 100 };
const LARGE: Record<string, number> = {
  万: 1e4,
  億: 1e8,
  k: 1e3,
  thousand: 1e3,
  m: 1e6,
  million: 1e6,
};
/** After a space it is a unit only when no name goes on from it: 6 万円, but 9:30 千葉駅. */
export const KANJI_UNIT =
  "(?:[十百千万億]|\\s[十百千万億](?![^\\P{Script=Han}十百千万億円人名件個年回枚本冊台杯歩]))";
const UNIT = `${KANJI_UNIT}|\\s*(?:k|m|hundred|thousand|million)\\b`;

/**
 * Whether a number may come from these words, in the ways it may be written down again: 380 万円 as 380 or 3800000,
 * 午後7時 as 19 or 1140, 15% as 0.15. One of two digits or more is known by them, whatever its size; a single digit
 * stands in most words, so that would let through nearly every round amount.
 */
export function numbersIn(words: string): (number: number) => boolean {
  const plain = words
    .normalize("NFKC")
    .toLowerCase()
    .replace(
      new RegExp(`\\b(${TENS.join("|")})(?:[- ](${ONES.slice(1, 10).join("|")}))?\\b`, "g"),
      (_, tens, one) => String((TENS.indexOf(tens) + 2) * 10 + (one ? ONES.indexOf(one) : 0)),
    )
    .replace(/\ban? (?=(?:hundred|thousand|million)\b)/g, "1 ")
    .replace(new RegExp(`\\b(?:${ONES.join("|")})\\b`, "g"), (word) => String(ONES.indexOf(word)))
    .replace(/[〇一二三四五六七八九]/g, (digit) => String(DIGITS.indexOf(digit)));
  const whole = plain.replace(/(?<!\d)\d{1,3}(?:,\d{3})+(?!\d)/g, (number) =>
    number.replaceAll(",", ""),
  );
  const found = new Set<number>();
  // 100,200 may be one number or two: both are told.
  for (const [number] of `${plain} ${whole}`.matchAll(/\d+(?:\.\d+)?/g)) found.add(Number(number));
  for (const [amount] of whole.matchAll(
    new RegExp(
      `(?:\\d+(?:\\.\\d+)?|[十百千])(?:${UNIT}|(?<=[十百千万億])\\d|(?<=\\d)[\\d.]|(?<=hundred|thousand)(?: and)? \\d+)*`,
      "gu",
    ),
  ))
    found.add(amountOf(amount));
  // 5〜6万円 and 3、4万円 share their unit.
  for (const [, first, unit] of whole.matchAll(
    new RegExp(
      `(\\d+(?:\\.\\d+)?)\\s*(?:[-~〜–、]|から|to|or)\\s*\\d+(?:\\.\\d+)?((?:${UNIT})+)`,
      "gu",
    ),
  ))
    found.add(amountOf(`${first}${unit}`));
  // The days between two days, which no opening hours or prices are taken for.
  for (const [, from, to] of whole.matchAll(
    /(?<![\d:.])(\d{1,2})[^\d\s:.]{0,2}\s*(?:[-~〜–]|から|to)\s*(\d{1,2})(?![\d:.])/g,
  ))
    if (Number(to) <= 31) for (let day = Number(from); day < Number(to); day++) found.add(day);
  for (const [, hours, minutes] of plain.matchAll(/(\d{1,2}):(\d\d)/g))
    addTime(found, Number(hours), Number(minutes));
  for (const [, hours, half, minutes] of plain.matchAll(
    /(\d+(?:\.\d+)?)\s*(?:時間?|hours?|hrs?|h|am|pm)\s*(半|and a half)?(?:\s*(?:and\s*)?(\d+)\s*(?:分|min|m\b))?/g,
  ))
    addTime(found, Number(hours), half ? 30 : Number(minutes ?? 0));
  for (const [, minutes] of plain.matchAll(/(\d+)\s*(?:分|min)/g)) found.add(Number(minutes) / 60);
  if (/\ban hour and a half\b/.test(plain)) addTime(found, 1, 30);
  for (const [, rate, unit] of plain.matchAll(/(\d+(?:\.\d+)?)\s*(%|割)/g)) {
    const part = Number(rate) / (unit === "%" ? 100 : 10);
    found
      .add(part * 100)
      .add(part)
      .add(1 - part)
      .add(1 + part);
  }
  const rounded = new Set([...found].map(round));
  // 60000 may stand as 60 beside 千円, and as 6 beside 万円.
  for (const number of [...rounded])
    if (number >= 1000) for (const unit of [1e3, 1e4, 1e6]) rounded.add(round(number / unit));
  const digits = new Set([...rounded].map(digitsOf).filter((one) => one.length > 1));
  return (number) => rounded.has(round(Math.abs(number))) || digits.has(digitsOf(number));
}

function addTime(found: Set<number>, hours: number, minutes: number): void {
  for (const hour of hours < 12 ? [hours, hours + 12] : [hours])
    found
      .add(hour)
      .add(hour * 60 + minutes)
      .add(hour + minutes / 60);
}

/** 1万8千5百 as 18500, and 三千五百 (3千5百 by now) as 3500. */
export function amountOf(words: string): number {
  let [all, part, last] = [0, 0, Number.NaN];
  for (const [one] of words.matchAll(/\d+(?:\.\d+)?|[十百千万億]|(?!and)[a-z]+/g)) {
    if (/^\d/.test(one)) last = Number(one);
    else if (SMALL[one]) {
      part += (Number.isNaN(last) ? 1 : last) * SMALL[one];
      last = Number.NaN;
    } else {
      all += (part + (last || 0) || 1) * (LARGE[one] ?? 1);
      [part, last] = [0, Number.NaN];
    }
  }
  return all + part + (last || 0);
}

const round = (number: number) => Number(number.toPrecision(12));

/** The digits of a number without its size: 380 and 3800000 have the same. */
function digitsOf(number: number): string {
  const [digits = ""] = Math.abs(number).toExponential(11).split("e");
  return digits.replace(".", "").replace(/0+$/, "");
}
