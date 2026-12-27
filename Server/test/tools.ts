import type { Thing } from "../src/contract";

export const HALL: Thing = {
  id: "1",
  name: "川辺のホール",
  facts: [{ name: "費用", text: "60 名で 380 万円から" }],
  hasPicture: true,
  hasPlace: true,
  hasPage: true,
};
export const DATA = { limit: 60000, kinds: [{ id: "inn", name: "宿" }] };
export const button = (does: object) => ({ t: "button", text: "決める", look: "main", do: does });
export const tool = (given: object = {}) => ({
  data: DATA,
  state: { yen: { per: "kinds", start: 34000 } },
  view: {
    t: "column",
    children: [
      { t: "text", text: "{yen(limit - sum(k in kinds, $yen[k.id]))}", size: "huge" },
      {
        t: "each",
        of: "kinds",
        as: "k",
        child: { t: "stepper", bind: "yen[k.id]", min: 0, max: 60000, step: 1000, unit: "円" },
      },
      button({ say: "宿は{yen($yen['inn'])}" }),
    ],
  },
  ...given,
});
export const plain = (made: unknown) => (typeof made === "string" ? made : JSON.stringify(made));
