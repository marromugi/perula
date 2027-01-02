import { describe, expect, it } from "vitest";
import * as engine from "../src/tool/engine.mjs";
import { type Drawn, parts } from "../src/tool/engine.mjs";
import { type Given, open } from "../src/turn/cards.mjs";
import { screensWith } from "../src/turn/screens.mjs";
import { shown } from "../src/turn/templates";

const GIVEN: Given = {
  today: "2026-12-29",
  cards: [{ id: "TRIP", kind: "ノート", name: "海辺", fields: {} }],
};
const KNOWN = "https://minato.example.com/c1/menu";
const PLACE = { name: "みなと食堂", why: "席が多い", address: "見本町1-2-3", url: KNOWN };
type Language = "ja" | "en";

/** As the server hands it on, and the iPhone keeps it and draws it. */
function view(block: Record<string, unknown>, language: Language = "ja"): Drawn[] {
  const ready = shown({ blocks: [{ type: "found", ...block }] }, language, (url) => url === KNOWN);
  if ("wrong" in ready) throw new Error(ready.wrong);
  const desk = open(GIVEN, () => undefined, screensWith(engine));
  const all = desk.show(ready.input);
  if ("failed" in all) throw new Error(all.failed);
  const [first] = all.blocks as { type: string; design: string }[];
  expect(first?.type).toBe("screen");
  const drawn = desk.draw(first?.design ?? "");
  if ("failed" in drawn) throw new Error(drawn.failed);
  return parts(drawn.view);
}
const of = (all: Drawn[], t: string) => all.filter((one) => one.t === t);
const wordsIn = (all: Drawn[]) => all.flatMap(({ text }) => text ?? []);

describe("what was found on the web", () => {
  it("is places on a map, each with what was read of it", () => {
    const all = view({ kind: "places", items: [PLACE, { ...PLACE, name: "灯台グリル" }] });
    expect(of(all, "map")).toMatchObject([
      {
        places: [
          { name: "みなと食堂", address: "見本町1-2-3" },
          { name: "灯台グリル", address: "見本町1-2-3" },
        ],
      },
    ]);
    expect(wordsIn(all)).toContain("2. 灯台グリル");
    expect(of(all, "photo")[0]).toMatchObject({ page: KNOWN, name: "みなと食堂" });
    expect(of(all, "button")[0]?.does).toEqual({
      add: "もの",
      name: "みなと食堂",
      link: KNOWN,
      place: "見本町1-2-3",
    });
  });

  it("lets the iPhone look by name for one whose address is not known", () => {
    const town = { address: "", area: "見本県見本市" };
    const all = view({ kind: "places", items: [PLACE, { ...PLACE, ...town, name: "灯台グリル" }] });
    expect(of(all, "map")).toMatchObject([
      {
        places: [
          { name: "みなと食堂", address: "見本町1-2-3", area: "" },
          { name: "灯台グリル", ...town },
        ],
      },
    ]);
    expect(wordsIn(all)).toContain("2. 灯台グリル");
  });

  it("has no map where neither address nor town is known", () => {
    const all = view({ kind: "places", items: [{ ...PLACE, address: "" }] });
    expect(of(all, "map")).toEqual([]);
    expect(wordsIn(all)).toContain("みなと食堂");
  });

  it("opens no address that nobody read", () => {
    const all = view({ kind: "goods", items: [{ name: "ポット", why: "", url: `${KNOWN}?q=me` }] });
    expect(of(all, "photo")[0]).toMatchObject({ page: "" });
    expect(of(all, "source")).toEqual([]);
    expect(of(all, "button")[0]?.does).toMatchObject({ link: "" });
  });

  it("is events, the soonest first, which go into the plans once their time is known", () => {
    const items = [
      { name: "音楽会", date: "2027-01-10" },
      { name: "朝市", date: "2027-01-09", time: "07:00", url: KNOWN },
    ];
    const all = view({ kind: "events", items });
    expect(of(all, "number").map(({ label, text }) => [label, text])).toEqual([
      ["1月 土曜日 07:00", "9"],
      ["1月 日曜日", "10"],
    ]);
    expect(of(all, "button").map(({ does }) => does)).toEqual([
      {
        add: "予定",
        name: "朝市",
        at: "2027-01-09T07:00",
        link: KNOWN,
        say: "1月9日の「朝市」を予定に入れたい",
      },
      { say: "1月10日の「音楽会」を予定に入れたい" },
    ]);
  });

  it("is two things next to each other, with the better one standing out", () => {
    const rows = [
      { label: "時間", values: ["2時間30分", "4時間10分"], best: 0 },
      { label: "乗換", values: ["なし", "なし"] },
    ];
    const all = view({ kind: "compare", options: ["新幹線", "高速バス"], rows, urls: [KNOWN] });
    const strong = of(all, "text").filter((one) => one.strong);
    expect(wordsIn(strong)).toEqual(["新幹線", "高速バス", "2時間30分"]);
    expect(of(all, "source")).toMatchObject([{ page: KNOWN }]);
  });

  it("is one answer, large where there is room for it", () => {
    const short = view({ kind: "answer", about: "土曜", value: "11:00–20:00", card: "c1" }, "en");
    expect(of(short, "number")).toMatchObject([{ text: "11:00–20:00", huge: true }]);
    expect(of(short, "button")[0]?.does).toEqual({ say: "Add “土曜: 11:00–20:00” to the card" });
    const long = view({ kind: "answer", about: "休み", value: "第二水曜日と年末年始のあいだ" });
    expect(of(long, "number")).toEqual([]);
    expect(of(long, "button")).toEqual([]);
  });

  it("is steps to tick off", () => {
    const all = view({ kind: "steps", steps: ["タオルを当てる", "たたく"] });
    expect(of(all, "check")).toHaveLength(2);
  });

  it.each([
    [{ kind: "songs" }, "places、goods"],
    [{ kind: "compare", options: ["a"], rows: [] }, "options"],
    [{ kind: "events", items: [{ name: "x", date: "土曜" }] }, "items.0.date"],
  ])("tells Claude what to mend in %j", (block, why) => {
    const ready = shown({ blocks: [{ type: "found", ...block }] }, "ja", () => true);
    expect(ready).toEqual({ wrong: expect.stringContaining(why) });
  });
});
