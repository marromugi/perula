import { runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";
import { agentAt, doorOf } from "../src/agent/way-in";
import { ask, connect, go, json, secretIn, Shower } from "./agent";
import { withinOneMinute } from "./minute";

it("shows what the person chose, takes what the agent writes, and keeps nothing readable", async () => {
  expect((await go("/mcp", { method: "POST" })).headers.get("www-authenticate")).toContain(
    "resource_metadata",
  );
  const shower = new Shower();
  const agent = await connect(shower);
  expect(await agent.use("overview")).toEqual({ canWrite: true, projects: [] });
  const trip = await shower.show("夏の旅行", [
    { name: "うみべの宿", kind: "宿", "fact.費用": "written|1 泊 2 名で 24,000 円" },
  ]);
  expect(await agent.use("overview")).toMatchObject({
    projects: [{ name: "夏の旅行", groups: [{ name: "宿", count: 1, facts: ["費用"] }] }],
  });
  expect(await agent.use("find", { words: "24,000" })).toMatchObject({
    count: 1,
    things: [{ name: "うみべの宿", putInBy: "the person" }],
  });

  const inn = {
    name: "やまの宿",
    kind: "宿",
    link: "https://example.com/yama",
    facts: { 費用: "1 泊 2 名で 18,000 円" },
  };
  expect(
    await agent.use("add", {
      project: "夏の旅行",
      things: [inn, { name: "うみべの宿", kind: "宿" }],
    }),
  ).toMatchObject({
    added: [{ name: "やまの宿", putInBy: "you" }],
    alreadyThere: [{ name: "うみべの宿" }],
  });
  expect(await agent.use("add", { project: "夏の旅行", things: [inn] })).toMatchObject({
    added: [],
  });
  expect(
    await agent.use("change", { id: trip.ids[0], facts: { 費用: "1 泊 2 名で 26,000 円" } }),
  ).toMatchObject({
    facts: { 費用: { text: "1 泊 2 名で 26,000 円", known: "an agent looked it up" } },
  });
  const came = await shower.read(trip.space, trip.key);
  expect(came.map((change) => change.fields)).toMatchObject([
    { name: "やまの宿", "fact.費用": "agent|1 泊 2 名で 18,000 円" },
    { "fact.費用": "agent|1 泊 2 名で 26,000 円" },
  ]);
  expect(await agent.use("add", { project: "結婚式", things: [inn] })).toMatchObject({
    error: expect.stringContaining("夏の旅行") as unknown,
  });

  // Nothing kept can be read, nor holds a key.
  const door = doorOf(agent.secret);
  const kept = (of: DurableObjectStub) =>
    runInDurableObject(of, (_, state) =>
      JSON.stringify([
        [...state.storage.kv.list()],
        state.storage.sql.exec("SELECT name FROM sqlite_master WHERE name = 'entry'").toArray()
          .length > 0
          ? [...state.storage.sql.exec("SELECT * FROM entry")]
          : [],
      ]),
    );
  const safe = exports.AgentSafe.getByName(door);
  const stored = [await kept(safe)];
  for (const space of [shower.space, trip.space])
    stored.push(await kept(exports.SharedSpace.getByName(space)));
  expect(stored[0]).toContain("grant:");
  const everything = stored.join("\n");
  expect(everything.length).toBeGreaterThan(2000);
  for (const word of [
    "宿",
    "18,000",
    "夏の",
    shower.key.toString("base64"),
    trip.key.toString("base64"),
    agent.secret,
    String(agent.token.access_token),
    String(agent.token.refresh_token),
  ])
    expect(everything).not.toContain(word);

  // Ended on the iPhone: the copy is gone, and the token opens nothing.
  for (const space of [trip.space, shower.space])
    expect((await shower.phone.call("DELETE", `/v1/spaces/${space}`)).status).toBe(204);
  expect(await kept(safe)).toBe("[[],[]]");
  expect((await agent.raw("tools/list")).status).toBe(401);
  for (const space of [trip.space, shower.space])
    expect(await exports.SharedSpace.getByName(space).read(agentAt(door), 0)).toBeUndefined();
});

it("only looks when that is all the person allowed", async () => {
  const shower = new Shower();
  const agent = await connect(shower, false);
  await shower.show("夏の旅行", []);
  expect(
    ((await agent.rpc("tools/list")).tools as { name: string }[]).map((tool) => tool.name),
  ).toEqual(["overview", "find"]);
  expect(
    (
      await agent.rpc("tools/call", {
        name: "add",
        arguments: { project: "夏の旅行", things: [{ name: "x", kind: "宿" }] },
      })
    )?.isError ?? true,
  ).toBe(true);
});

it("goes on with a fresh token until the person ends it", async () => {
  const shower = new Shower();
  const agent = await connect(shower);
  expect(await agent.refresh()).toBe(200);
  await shower.phone.call("DELETE", `/v1/spaces/${shower.space}`);
  expect(await agent.refresh()).toBe(400);
});

it("lets nobody in under a name they made up", async () => {
  expect(await json(await go("/.well-known/oauth-authorization-server"))).not.toHaveProperty(
    "registration_endpoint",
  );
  expect((await go("/oauth/register", { method: "POST", body: "{}" })).ok).toBe(false);
  expect((await ask({ client_id: "made-up" })).status).toBe(400);
  for (const init of [
    { method: "POST", body: "{}" },
    { method: "POST", body: new URLSearchParams({ handle: "x" }) },
    { method: "DELETE" },
  ])
    expect((await go("/authorize", init)).status).toBe(400);
  // Nor sends anyone to an address the app's own site doesn't name.
  const elsewhere = await ask({ redirect_uri: "https://elsewhere.example.com/" });
  expect([elsewhere.status, elsewhere.headers.get("location")]).toEqual([400, null]);
});

it("speaks both languages", async () => {
  expect(await (await ask({})).text()).toContain("Scan this with your iPhone");
  expect(await (await ask({ redirect_uri: "https://agent.example.com/back" })).text()).toContain(
    "an app from agent.example.com",
  );
});

it("takes one person's yes, and the same one again", async () => {
  const secret = await secretIn(await ask({}));
  const [first, second] = [new Shower(), new Shower()];
  expect(await first.letIn(secret, false)).toBe(204);
  expect(await first.letIn(secret, false)).toBe(204);
  expect(await second.letIn(secret, true)).toBe(404);
  expect((await second.phone.call("GET", `/v1/spaces/${second.space}/entries`)).status).toBe(404);
  expect((await second.phone.call("GET", `/v1/agents/${doorOf(secret)}`)).status).toBe(404);
  expect(await second.letIn("b".repeat(43), true)).toBe(404);
});

it("refuses what comes too often", async () => {
  const agent = await connect(new Shower());
  await withinOneMinute();
  const answers = await Promise.all(
    Array.from({ length: 61 }, async () => (await agent.raw("tools/list")).status),
  );
  expect(answers.filter((status) => status === 429).length).toBeGreaterThan(0);
});
