import { json } from "node:stream/consumers";
import { open } from "../src/turn/cards.mjs";

// Does over again all that Claude called on so far, and tells what the last of it came to.
const { given, jobs } = await json(process.stdin);
const desk = open(given, () => undefined);
let last;
for (const { name, input } of jobs) {
  if (name === "run") last = await desk.run(String(input.code));
  else {
    const drawn = desk.show(input);
    last = { output: drawn.failed ?? "", failed: drawn.failed !== undefined, blocks: drawn.blocks };
  }
}
process.stdout.write(JSON.stringify(last));
