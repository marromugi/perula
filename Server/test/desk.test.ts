import { expect, it } from "vitest";
import { atDesk, type Job } from "../scripts/desk.ts";

const GIVEN = {
  cards: [{ id: "SOBA", kind: "もの", name: "そば処いろは", fields: { 日付: "2027-01-16" } }],
};
const run = (code: string): Job => ({ name: "run", input: { code } });

it("goes on from what the scripts before it did", async () => {
  const remember = run(`return perula.remember({about: "c1", text: "静か"}).id`);
  expect(await atDesk(GIVEN, [remember])).toEqual({
    output: '"new1"',
    failed: false,
    changes: [{ does: "remember", id: "new1", about: "SOBA", text: "静か" }],
  });
  const all = await atDesk(GIVEN, [remember, run("return perula.memories()[0].text")]);
  expect(all).toEqual({ output: '"静か"', failed: false, changes: [] });
  const show: Job = { name: "show", input: { blocks: [{ type: "cards", ids: ["c1"] }] } };
  expect(await atDesk(GIVEN, [show])).toMatchObject({ failed: false, blocks: [{ type: "cards" }] });
  expect(await atDesk(GIVEN, [{ name: "show", input: {} }])).toMatchObject({
    output: expect.stringContaining("blocks"),
    failed: true,
  });
  expect(await atDesk(GIVEN, [run(`return perula.distance("c1", "c1")`)])).toMatchObject({
    failed: true,
  });
});

it("gives a script nothing of this process", async () => {
  const names = ["process", "require", "fetch", "WebSocket", "Worker"];
  const { output } = await atDesk(GIVEN, [
    run(`return ${JSON.stringify(names)}.filter((name) => name in globalThis)`),
  ]);
  expect(JSON.parse(output)).toEqual([]);
  for (const code of [`await import("node:process")`, `await import("node:fs")`])
    expect(await atDesk(GIVEN, [run(code)])).toMatchObject({ failed: true });
});

it("does not wait for a script without an end", async () => {
  await expect(atDesk(GIVEN, [run("for (;;);")])).rejects.toThrow("interrupted");
  await expect(atDesk(GIVEN, [run("await new Promise(() => {})")])).rejects.toThrow();
}, 15_000);

it("draws a screen where the names of the scripts beside it are not in its way", async () => {
  const text = { t: "text", text: "{find(all, 'c1').name}" };
  const input = {
    blocks: [{ type: "screen", tables: { all: {} }, groups: [{ children: [text] }] }],
  };
  expect(await atDesk(GIVEN, [{ name: "show", input }])).toMatchObject({
    failed: false,
    blocks: [{ type: "screen", design: expect.stringContaining("SOBA") }],
  });
});
