import type Anthropic from "@anthropic-ai/sdk";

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

/** Both are carried out by the iPhone, in cards.mjs. */
export const TOOLS: Anthropic.Tool[] = [
  {
    name: "run",
    description:
      "JavaScript を動かして、調べる、比べる、計算する、変えるをまとめて行う。return した値と console.log が返る。途中で誤りが出たら、その回に変えたことは 1 つも残らない。",
    input_schema: {
      type: "object",
      properties: {
        code: {
          type: "string",
          description: "async 関数の中身。使えるのは perula と標準の JavaScript だけ",
        },
      },
      required: ["code"],
    },
  },
  {
    name: "show",
    description: `言葉と部品を並べて返事をする。見た方が早いもの、選ぶものがある時だけ使う。出すと返事はそこで終わるので、調べることは先に済ませる。
blocks に並べた順に出る。題は付けない。
words: 言葉。部品の前か後に、ひとこと
cards: カードを並べる。名前、写真、日付の書き方、開く操作は iPhone が付ける。日時のあるカードは早い順に並ぶ。fields は一緒に見せる項目
times: 1 日の流れ。at は 10:05 のような時刻だけ。何日もある予定は cards を使う
bars: 量を比べる
check: 印を付けられる一覧。印は残らない
choice: 2 つから 6 つの中から選んでもらう。押すと、その言葉が返事になる
memories: 覚えていること。1 つずつ忘れさせられる`,
    input_schema: {
      type: "object",
      properties: {
        blocks: {
          type: "array",
          items: {
            anyOf: [
              block("words", { text: words }, "text"),
              block("cards", { ids: manyWords, fields: manyWords }, "ids"),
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
              block("memories", { ids: manyWords }, "ids"),
            ],
          },
        },
      },
      required: ["blocks"],
    },
  },
];
