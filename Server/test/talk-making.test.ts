import { describe, expect, it } from "vitest";
import type { TalkInput } from "../src/contract";
import { checkTool } from "../src/talk/making";
import { numbersIn } from "../src/talk/numbers";
import { TOOLS } from "../src/talk/tools";
import { faultsIn } from "../src/tool/faults";
import { DATA, HALL, button, plain, tool } from "./tools";

describe("what stands in the tables of a tool", () => {
  const check = (
    made: unknown,
    given: Partial<TalkInput> = {},
    now = "2026-12-27T18:00:00+09:00, Sunday, Asia/Tokyo",
  ) =>
    checkTool(
      plain(made),
      {
        timeZone: "Asia/Tokyo",
        language: "ja",
        about: "",
        things: [],
        earlier: [],
        said: "6万円に収めたい",
        ...given,
      },
      now,
    );
  const row = (more: object) =>
    tool({ data: { ...DATA, kinds: [{ id: "inn", name: "宿", ...more }] } });

  it.each<[string, unknown, string]>([
    ["alone", tool({ data: { ...DATA, limit: 70000 } }), "limit has 70000"],
    ["in a row", row({ price: 12000 }), "kinds 0 price has 12000"],
    ["further in", row({ cost: { yen: 45000 } }), "kinds 0 cost yen has 45000"],
    ["in text", row({ note: "相場 12,000円" }), "kinds 0 note has 12000"],
    ["with a part of one", row({ price: 8.5 }), "kinds 0 price has 8.5"],
    ["in text, as 万", row({ note: "8万円" }), "kinds 0 note has 80000"],
    ["in text, as 億", row({ note: "2億円" }), "kinds 0 note has 200000000"],
    ["in text, as 千", row({ note: "4千円" }), "kinds 0 note has 4000"],
  ])("is no number that nobody told: %s", (_, made, fault) => {
    expect(check(made)).toEqual({ faults: [expect.stringContaining(fault)] });
  });

  it.each<[string, Partial<TalkInput>]>([
    ["what is said", { said: "6万円で、12000円の宿" }],
    ["where the talk is", { about: "12,000円の宿" }],
    ["what was said before", { earlier: [{ said: "1万2千円", answer: "うん" }] }],
    ["a thing", { things: [{ ...HALL, facts: [{ name: "費用", text: "1.2万円" }] }] }],
    ["the name of a thing", { things: [{ ...HALL, name: "12000円の部屋" }] }],
    ["what they pressed", { pressed: '{"yen":{"inn":12000}}' }],
  ])("may be a number from %s", (_, given) => {
    expect(check(row({ price: 12000 }), { said: "6万円", ...given })).toHaveProperty("tool");
  });

  it("is read out of the words around it, and sent whole", () => {
    const { data, ...made } = tool();
    const found = check(`はい\n${plain(tool())}\nどうぞ`);
    if (!("tool" in found) || !found.tool) throw new Error("No tool");
    expect(JSON.parse(found.tool.data)).toEqual(data);
    expect(JSON.parse(found.tool.made)).toEqual(made);
  });

  it.each<[string, unknown, string]>([
    ["no name", tool({ data: { ...DATA, people: [{ id: "mio" }] } }), "everyone in people"],
    ["no state", tool({ state: 3 }), "state: "],
    ["a name of the engine's", row({ toString: 1 }), "nested too deep"],
    ["a button that saves", tool({ view: button({ save: "split" }) }), "can only say"],
  ])("tells what to mend: %s", (_, made, fault) => {
    expect(check(made)).toEqual({
      faults: expect.arrayContaining([expect.stringContaining(fault)]),
    });
  });

  it("may name a place after a time", () => {
    const note = "9:30 千葉駅に集合";
    expect(check(row({ note }), { said: `6万円で、${note}` })).toHaveProperty("tool");
  });

  it("is not what Claude itself said before", () => {
    const earlier = [{ said: "6万円", answer: "12000円くらい" }];
    expect(check(row({ price: 12000 }), { earlier })).toHaveProperty("faults");
  });

  it("may be a day that is close, a count, or an id with a number", () => {
    const day = (more: object) => tool({ data: { ...DATA, days: [{ id: "r77", ...more }] } });
    expect(check(day({ day: 28, month: 1, year: 2027, seats: 10 }))).toHaveProperty("tool");
    expect(check(day({ day: 20 }))).toHaveProperty("faults");
  });

  it("may be a count of ten, this month, and the next, wherever in the year it is", () => {
    const at = (month: number) => check(row({ month }), {}, "2026-11-20T18:00:00+09:00, Friday");
    expect([10, 11, 12, 13].map((month) => "tool" in at(month))).toEqual([true, true, true, false]);
  });

  it("is told of eight at a time", () => {
    const kinds = Array.from({ length: 12 }, (_, at) => ({
      id: at ? `k${at}` : "inn",
      yen: 45_000,
    }));
    expect(check(tool({ data: { ...DATA, kinds } }))).toEqual({
      faults: Array(8).fill(expect.stringContaining("45000")),
    });
  });

  it("may be a time, a date, or another row's id in text", () => {
    const at = { time: "19:30〜20:45", date: "2027-01-24", on: "d20261229", seats: "30席" };
    expect(check(row(at))).toHaveProperty("tool");
    expect(check(row({ note: "8.5万円" }))).toHaveProperty("faults");
    expect(check(row({ note: "1万2千円" }), { said: "6万円で、宿は1万2千円" })).toHaveProperty(
      "tool",
    );
  });

  it("is not nested deeper than can be gone through", () => {
    const deep = `{"data":{},"view":{"t":${"[".repeat(50_000)}${"]".repeat(50_000)}}}`;
    expect(check(deep)).toHaveProperty("faults");
  });

  it("is told right by the example Claude is given", () => {
    const [, example = ""] = TOOLS.split(/<tool>|<\/tool>/);
    const said = "9,000円で、海の図鑑3,800円とお茶の本2,400円と古地図帖5,200円";
    expect(check(example, { said })).toHaveProperty("tool");
  });
});

it.each([
  ["written", "{1}".repeat(300)],
  ["worked out", "{sum(a in rows, sum(b in rows, sum(c in rows, len(yen(1)))))}"],
])("refuses a small tool that takes long before it has taken long: %s", (_, text) => {
  const ten = Array.from({ length: 10 }, (_, at) => ({ id: `r${at}` }));
  const row = { t: "text", text };
  const each = (as: string, child: object) => ({ t: "each", of: "rows", as, child });
  const view = { t: "column", children: [each("a", each("b", row)), { t: "check", bind: "on" }] };
  const heavy = { state: { on: { start: false } }, view };
  expect(faultsIn(heavy, { rows: ten })).toEqual([expect.stringContaining("too much")]);
});

describe("the numbers in words", () => {
  it.each<[string, number[]]>([
    ["60 名で 380 万円から", [60, 380, 3_800_000]],
    ["６万５千円", [65_000]],
    ["290万円と3.75万円と7.25%", [29_000, 37_500, 3.75, 0.0725]],
    ["13:45", [13, 13.75, 825]],
    ["6 万円、三 万円、2 千円", [60_000, 30_000, 2000]],
    ["a hundred dollars, about a thousand yen", [100, 1000]],
    ["1億2000万", [120_000_000]],
    ["三万円、十五人、二十日", [30_000, 15, 20]],
    ["三千五百円と三百万円と1万8千5百円", [3500, 3_000_000, 18_500]],
    ["千円、百二十人", [1000, 120]],
    ["12,800円と 1.5 合", [12_800, 1.5]],
    ["5000,12000,20000", [5000, 12_000, 20_000]],
    ["120,250,310", [120, 250, 310]],
    ["5〜6万円", [50_000, 60_000]],
    ["500円引き、35%", [-500, 35, 0.35]],
    ["12日から17日", [12, 14, 17]],
    ["3、4万円", [30_000, 40_000]],
    ["290万円", [290, 2_900_000]],
    ["6万円", [6, 60, 60_000]],
    ["3割引き、15%", [30, 0.7, 0.3, 15, 0.15, 0.85, 1.15]],
    ["9時半、90分", [9.5, 570, 1.5]],
    ["twenty-five people, two hundred, five thousand", [25, 200, 5000]],
    ["three hundred and fifty", [350]],
    ["9:30 から 1時間半、2時間15分", [570, 90, 135]],
    ["午後7時、夜8時半", [1140, 19, 1230]],
    ["7:30 pm, 1 hour 45 minutes, 2h 35m, an hour and a half", [1170, 105, 155, 90]],
    ["2.9 million yen, 90k, $1.2M", [2_900_000, 90_000, 1_200_000]],
    ["fifty dollars for twelve", [50, 12]],
    ["1,234,567円と2.25万円", [1_234_567, 22_500]],
    ["1.25時間、12.25%", [75, 0.1225]],
    ["5日〜31日", [5, 20, 31]],
    ["12時、1000円", [12, 720, 1]],
  ])("are told as %s", (words, numbers) => {
    const isGiven = numbersIn(words);
    expect(numbers.filter((number) => !isGiven(number))).toEqual([]);
  });
  it.each<[string, number[]]>([
    ["6万円の宿", [12_000, 45_000, 66, 0.5]],
    ["1万5千円", [25_000, 1050]],
    ["9:30 千葉駅、10/3 万博、30 百貨店", [30_000, 3000]],
    ["3時", [200, 930]],
    ["2人で1泊、6万円に収めたい", [10_000, 20_000, 40_000]],
    ["営業 9:00-18:00", [10_000, 30_000, 14]],
    ["10,000〜20,000円", [30_000, 15, 50_000]],
    ["8から40", [13, 25]],
    ["14:30 と 12時", [26, 26.5, 24]],
    ["10,500円", [1500, 15_000]],
    ["900円", [9]],
    ["03-1234-5678", [20_000, 50_000]],
  ])("are not told as %s", (words, numbers) => {
    expect(numbers.filter(numbersIn(words))).toEqual([]);
  });
});
