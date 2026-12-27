import { randomBytes } from "node:crypto";
import { runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";
import { connect, freshId, Shower } from "./agent";

type Found = {
  count: number;
  things: {
    id: string;
    name: string;
    note?: string;
    link?: string;
    facts?: Record<string, { text: string; known: string }>;
  }[];
};

async function shown(things: Record<string, string>[] = [], name = "夏の旅行") {
  const shower = new Shower();
  const agent = await connect(shower);
  const trip = await shower.show(name, things);
  const find = async (args: unknown = {}) => (await agent.use("find", args)) as Found;
  const add = (...drafts: Record<string, unknown>[]) =>
    agent.use("add", { project: name, things: drafts.map((draft) => ({ kind: "宿", ...draft })) });
  return { shower, agent, trip, find, add };
}

it("shows no more than the person is told it does", async () => {
  const { shower, agent, trip, find } = await shown([
    { name: "宿", summary: "要約の文", note: "窓側" },
  ]);
  await shower.put(trip.space, trip.key, shower.change("project", { day: "2027-01-05" }));
  expect(JSON.stringify(await agent.use("overview"))).not.toContain("2027");
  expect((await find()).things).toEqual([
    {
      id: trip.ids[0]?.toLowerCase(),
      project: "夏の旅行",
      name: "宿",
      note: "窓側",
      putInBy: "the person",
    },
  ]);
  expect((await find({ words: "要約" })).count).toBe(0);
});

it("tells the agent when it is only shown a project", async () => {
  const shower = new Shower();
  const agent = await connect(shower);
  const [space, key] = [freshId(), randomBytes(32)];
  expect(
    (
      await shower.phone.call("POST", "/v1/spaces", {
        id: space,
        like: shower.space,
        isViewing: true,
      })
    ).status,
  ).toBe(204);
  await shower.put(shower.space, shower.key, {
    id: freshId(),
    space,
    key: { bytes: key.toString("base64") },
    project: crypto.randomUUID().toUpperCase(),
    name: "夏の旅行",
  });
  await shower.put(space, key, shower.change("project", { name: "夏の旅行" }));
  expect(
    await agent.use("add", { project: "夏の旅行", things: [{ name: "宿", kind: "宿" }] }),
  ).toEqual({ error: "The person lets nobody write in this project." });
});

it("goes by the latest word on each thing, whatever comes first", async () => {
  const { shower, agent, trip, find } = await shown([{ name: "はじめ" }, { name: "消す" }]);
  const [kept, gone] = trip.ids.map((id) => `item:${id}`);
  const [early, late] = [
    shower.change(kept ?? "", { name: "早い" }),
    shower.change(kept ?? "", { name: "遅い" }),
  ];
  await shower.put(trip.space, trip.key, late);
  await shower.put(trip.space, trip.key, early);
  expect((await find({ words: "遅い" })).count).toBe(1);
  // Written after the latest word, and not after the last one that came.
  await agent.use("change", { id: trip.ids[0], note: "窓側" });
  const { stamp } = (await shower.read(trip.space, trip.key))[0] ?? {};
  expect(stamp?.count).toBe(late.stamp.count + 1);
  await shower.put(trip.space, trip.key, {
    ...late,
    fields: { name: "同時" },
    stamp: { count: late.stamp.count, by: "zz" },
  });
  await shower.put(trip.space, trip.key, shower.change(gone ?? "", { gone: "1" }));
  expect((await find()).things.map((thing) => thing.name)).toEqual(["同時"]);
  expect(await agent.use("change", { id: trip.ids[1], name: "戻る" })).toHaveProperty("error");
  expect(await agent.use("change", { id: crypto.randomUUID(), name: "ない" })).toHaveProperty(
    "error",
  );
});

it("keeps one of the same thing, however often it is sent", async () => {
  const { find, add } = await shown();
  const inn = { name: "やまの宿", link: "https://example.com/yama" };
  expect(await add(inn, inn, { name: "名前違い", link: inn.link })).toMatchObject({
    added: [{ name: "やまの宿" }],
    alreadyThere: [{ name: "やまの宿" }],
  });
  await Promise.all([add({ name: "うみの宿" }), add({ name: "うみの宿" })]);
  // Compared with what is put in, not with what was left out for being there.
  expect(
    await add(
      { name: "うみの宿", link: "https://example.com/umi" },
      { name: "別の宿", link: "https://example.com/umi" },
    ),
  ).toMatchObject({ added: [{ name: "別の宿" }], alreadyThere: [{ name: "うみの宿" }] });
  const [first, second] = ["https://example.com/1", "https://example.com/2"];
  expect(
    await add(
      { name: "甲", link: first },
      { name: "甲", link: second },
      { name: "乙", link: second },
    ),
  ).toMatchObject({ added: [{ name: "甲" }, { name: "乙" }], alreadyThere: [{ name: "甲" }] });
  // Two without a link are two.
  await add({ name: "一" }, { name: "二" });
  expect((await find()).things.map((thing) => thing.name).toSorted()).toEqual(
    ["うみの宿", "やまの宿", "別の宿", "甲", "乙", "一", "二"].toSorted(),
  );
});

it("keeps who said a fact, and lets one be emptied", async () => {
  const { shower, agent, trip, find } = await shown([
    {
      name: "宿",
      note: "窓側",
      link: "https://example.com/a",
      "fact.費用": "written|1000",
      "fact.人数": "said|2",
    },
  ]);
  const change = (more: unknown) => agent.use("change", Object.assign({ id: trip.ids[0] }, more));
  await change({ facts: { 費用: "1000", 場所: "駅前" }, isTold: true });
  expect((await find()).things[0]?.facts).toEqual({
    費用: { text: "1000", known: "the page says so" },
    人数: { text: "2", known: "the person wrote it" },
    場所: { text: "駅前", known: "the person told an agent" },
  });
  await change({ facts: { 人数: "" }, note: "", link: "" });
  // Emptied is said as nothing, as the iPhone says it.
  expect((await shower.read(trip.space, trip.key)).at(-1)?.fields).toEqual({
    "fact.人数": null,
    note: null,
    link: null,
  });
  const [thing] = (await find()).things;
  expect([Object.keys(thing?.facts ?? {}), thing?.note, thing?.link]).toEqual([
    ["費用", "場所"],
    undefined,
    undefined,
  ]);
});

it("takes only links to pages, and only so much", async () => {
  const { agent, add, find } = await shown();
  expect(await add({ name: "x", link: "javascript:alert(1)" })).toHaveProperty("error");
  expect(await add({ name: "x".repeat(61) })).toHaveProperty("error");
  expect(
    await add(...Array.from({ length: 11 }, (_, index) => ({ name: `${index}` }))),
  ).toHaveProperty("error");
  for (let page = 0; page < 5; page++)
    expect(
      await add(...Array.from({ length: 10 }, (_, index) => ({ name: `${page}-${index}` }))),
    ).not.toHaveProperty("error");
  const found = await find();
  expect([found.count, found.things.length]).toEqual([50, 40]);
  const call = { jsonrpc: "2.0", id: 1, method: "tools/list" };
  for (const batch of [[call, call], ` ${JSON.stringify([call])}`])
    expect((await agent.send(batch)).status).toBe(400);
  for (const init of [{ method: "GET" }, { method: "DELETE", body: "{}" }])
    expect((await agent.go(init)).status).toBe(405);
});

it("reads past the first page, stops an agent that runs on, and says when nothing was written", async () => {
  const { shower, trip, add, find } = await shown();
  const many = Array.from({ length: 499 }, (_, index) =>
    shower.change(`item:${crypto.randomUUID().toUpperCase()}`, { name: `${index}`, by: "me" }),
  );
  for (let start = 0; start < many.length; start += 100)
    await shower.putAll(trip.space, trip.key, many.slice(start, start + 100));
  expect((await find()).count).toBe(499);
  expect(await add({ name: "五百" }, { name: "1" })).toMatchObject({
    added: [{ name: "五百" }],
    alreadyThere: [{ name: "1" }],
  });
  expect(await add({ name: "五百" }, { name: "1" })).toMatchObject({
    added: [],
    alreadyThere: [{ name: "1" }, { name: "五百" }],
  });
  expect(await add({ name: "その次" })).toMatchObject({
    error: expect.stringContaining("as much as it can") as unknown,
  });

  const full = await shown([{ name: "宿" }]);
  await runInDurableObject(
    exports.SharedSpace.getByName(full.trip.space),
    (_, state) =>
      void state.storage.sql.exec(
        "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 20000) INSERT INTO entry (id, person, at, sealed) SELECT 'x' || i, 'apple:x', 0, '' FROM n",
      ),
  );
  expect(await full.add({ name: "x" })).toMatchObject({
    error: expect.stringContaining("Nothing was written") as unknown,
  });
  expect(await full.agent.use("change", { id: full.trip.ids[0], name: "x" })).toMatchObject({
    error: expect.stringContaining("Nothing was written") as unknown,
  });
});

it("keeps each of two different changes, and what is put in again after it was removed", async () => {
  const { shower, agent, trip, find, add } = await shown([{ name: "A|宿" }]);
  const change = (more: unknown) => agent.use("change", Object.assign({ id: trip.ids[0] }, more));
  await Promise.all([change({ note: "一" }), change({ kind: "二" })]);
  expect((await find()).things[0]).toMatchObject({ note: "一", kind: "二" });
  await change({ name: "B|宿" });
  expect((await find()).things[0]?.name).toBe("B|宿");
  await add({ name: "戻る", facts: { 費用: "昼|夜 3,000 円" } });
  const [put] = (await find({ words: "戻る" })).things;
  expect(put?.facts?.費用?.text).toBe("昼|夜 3,000 円");
  // By the id as it was given, and filed as the iPhone files what is neither a place nor a page.
  expect(await agent.use("change", { id: put?.id, note: "一" })).toMatchObject({ note: "一" });
  expect(
    (await shower.read(trip.space, trip.key)).find((one) => one.fields.name === "戻る")?.fields,
  ).toMatchObject({ about: "other" });
  const back = async () => (await find({ words: "戻る" })).things[0]?.id;
  await shower.put(trip.space, trip.key, {
    ...shower.change(`item:${(await back())?.toUpperCase()}`, { gone: "1" }),
    stamp: { count: 1000, by: "me" },
  });
  expect(await back()).toBeUndefined();
  await add({ name: "戻る" });
  expect(await back()).toBeDefined();
});

it("takes a project by a long name", async () => {
  const { add } = await shown([], "長い名前の旅行".repeat(12));
  expect(await add({ name: "宿" })).toHaveProperty("added");
});

it("asks which project when a name fits two", async () => {
  const { shower, agent } = await shown([], "夏の旅行");
  await shower.show("冬の旅行", []);
  const things = [{ name: "x", kind: "宿" }];
  expect(await agent.use("add", { project: "旅行", things })).toHaveProperty("error");
  expect(await agent.use("add", { project: "夏", things })).toHaveProperty("added");
  await shower.show("冬", []);
  expect(await agent.use("add", { project: "冬", things })).toHaveProperty("added");
  expect(await agent.use("find", { project: "冬の旅行" })).toMatchObject({ count: 0 });
  expect(await agent.use("find", { project: "秋" })).toHaveProperty("error");
});

it("finds by the words people read, all of them", async () => {
  const { find } = await shown([
    { name: '12" Pizza', kind: "食べる所", "fact.場所": "written|駅前", note: "窓側" },
    { name: "Page", kind: "宿" },
  ]);
  const names = async (args: unknown) => (await find(args)).things.map((thing) => thing.name);
  expect(await names({ words: '12" 駅前' })).toEqual(['12" Pizza']);
  expect(await names({ words: "PAGE" })).toEqual(["Page"]);
  expect(await names({ words: "窓側" })).toEqual(['12" Pizza']);
  expect(await names({ words: "pizza page" })).toEqual([]);
  expect(await names({ kind: "宿" })).toEqual(["Page"]);
});

it("passes over a project whose key is broken, and shows one offered twice once", async () => {
  const { shower, agent, trip } = await shown([{ name: "宿" }]);
  const offer = {
    id: freshId(),
    space: trip.space,
    project: crypto.randomUUID(),
    name: "夏の旅行",
  };
  for (const bytes of ["AAAA", "A".repeat(44)]) {
    await shower.show("壊れた旅行", [{ name: "宿" }], bytes);
  }
  await shower.put(shower.space, shower.key, {
    ...offer,
    key: { bytes: trip.key.toString("base64") },
  });
  expect(((await agent.use("overview")) as { projects: unknown[] }).projects).toHaveLength(1);
  // One project taken back, the agent keeps the way in.
  await shower.phone.call("DELETE", `/v1/spaces/${trip.space}`);
  expect(await agent.use("overview")).toMatchObject({ projects: [] });
  expect(await agent.refresh()).toBe(200);
});
