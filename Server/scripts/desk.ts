import variant from "@jitl/quickjs-ng-wasmfile-release-sync";
import { readFileSync } from "node:fs";
import {
  newQuickJSWASMModuleFromVariant,
  shouldInterruptAfterDeadline,
} from "quickjs-emscripten-core";
import { z } from "zod";
import type { Given } from "../src/turn/cards.mjs";

const Done = z.object({
  output: z.string(),
  failed: z.boolean(),
  changes: z.array(z.unknown()).optional(),
  blocks: z.array(z.unknown()).optional(),
});
export type Job = { name: "run" | "show"; input: unknown };

const scriptAt = (path: string) =>
  readFileSync(`${import.meta.dirname}/../src/${path}`, "utf8").replaceAll(/^export /gm, "");
const CARDS = scriptAt("turn/cards.mjs");
// Each has names of its own at its top, which the others may have too. Neither this engine nor the iPhone's has structuredClone.
const SCREENS = `const screens = (() => {
const structuredClone = (x) => JSON.parse(JSON.stringify(x));
const engine = (() => {
${scriptAt("tool/engine.mjs")}
return { begin, work, set, inputs, parts, pressed, stepsFor, Unreadable };
})();
${scriptAt("turn/screens.mjs")}
return screensWith(engine);
})();
`;
const DOES = `
const { given, jobs } = JSON.parse(told);
const desk = open(given, () => undefined, screens);
let done;
(async () => {
  let last;
  for (const { name, input } of jobs) {
    if (name === "run") last = await desk.run(String(input.code));
    else {
      const drawn = desk.show(input);
      last = { output: drawn.failed ?? "", failed: drawn.failed !== undefined, blocks: drawn.blocks };
    }
  }
  done = JSON.stringify(last);
})();`;

/**
 * Does over again all that Claude called on so far, and tells what the last of it came to.
 * As on the iPhone, a script has an engine of its own, with no network, no files, and nothing of this process.
 */
export async function atDesk(given: Given, jobs: Job[]): Promise<z.infer<typeof Done>> {
  const engine = await newQuickJSWASMModuleFromVariant(variant);
  using runtime = engine.newRuntime({
    interruptHandler: shouldInterruptAfterDeadline(Date.now() + 5000),
    memoryLimitBytes: 64 * 1024 * 1024,
  });
  using context = runtime.newContext();
  using told = context.newString(JSON.stringify({ given, jobs }));
  context.setProp(context.global, "told", told);
  context.unwrapResult(context.evalCode(CARDS + SCREENS + DOES)).dispose();
  context.unwrapResult(runtime.executePendingJobs());
  using done = context.unwrapResult(context.evalCode("done"));
  return Done.parse(JSON.parse(context.getString(done)));
}
