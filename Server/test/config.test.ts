import { bindings } from "cf/config";
import { expect, it } from "vitest";
import config from "../cloudflare.config";

const text = (value: string) => bindings.text<string>(value);

/** What nothing else would notice: a wrong name overwrites another Worker, and the rest is what people pay and share. */
it.each([
  ["development", "100", "no"],
  ["staging", "300", "yes"],
  ["production", "100", "no"],
])(
  "%s has its own Worker, the agreed limits and model, and keeps no plans in its logs",
  (mode, checker, keeps) => {
    if (typeof config !== "function") throw new Error("The settings depend on the mode");
    const { worker } = config({ mode, isPreview: false });
    expect(worker).toMatchObject({
      name: `perula-${mode}`,
      previewUrls: false,
      env: {
        MODEL: text("claude-haiku-5-5"),
        DAILY_LIMIT: text("100"),
        CHECKER_DAILY_LIMIT: text(checker),
        KEEPS_TALKS: text(keeps),
        PICTURES: bindings.r2({ name: `perula-pictures-${mode}` }),
        PICTURE_CALLS: { simple: { limit: 300, period: 60 } },
      },
      observability: { logs: { invocationLogs: false }, traces: { enabled: false } },
    });
  },
);

/** Cloudflare refuses the whole deploy otherwise, which neither a run here nor a dry run shows. */
it("counts each limit under a whole number of its own", () => {
  if (typeof config !== "function") throw new Error("The settings depend on the mode");
  const counters = ["development", "test", "staging", "production"].flatMap((mode) => {
    const { AGENT_CALLS, WAY_IN, AGENT_ADDRESS, PICTURE_CALLS } = config({ mode, isPreview: false })
      .worker.env;
    return [AGENT_CALLS, WAY_IN, AGENT_ADDRESS, PICTURE_CALLS].map((limit) => limit.namespace);
  });
  expect(counters.filter((one) => !/^[1-9][0-9]*$/.test(one))).toEqual([]);
  expect(new Set(counters).size).toBe(16);
});
