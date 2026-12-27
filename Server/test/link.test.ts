import { runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { expect, it, vi } from "vitest";
import { MeetingPlace } from "../src/link/meeting";
import { Phone } from "./phone";

let count = 0xffff_ffff;
/** Each sorts before the last, so that nothing is in order by its id alone. */
const id = () => (--count).toString(16).padStart(32, "a");
const note = btoa("sealed");
const status = async (response: Promise<Response>) => (await response).status;

async function pair({ host, guest } = { host: new Phone(), guest: new Phone() }) {
  const [meeting, space] = [id(), id()];
  expect(await status(host.call("POST", "/v1/meetings", { id: meeting, note }))).toBe(204);
  expect(await status(guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note }))).toBe(204);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/opening`, { note }))).toBe(204);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(204);
  return { host, guest, meeting, space };
}
const entries = async (phone: Phone, space: string, after = 0) => {
  const response = await phone.call("GET", `/v1/spaces/${space}/entries?after=${after}`);
  return response.status === 200
    ? ((await response.json()) as {
        entries: { seq: number; id: string; isMine: boolean; sealed: string }[];
        hasMore: boolean;
        isEnded: boolean;
      })
    : response.status;
};
/** Everything an object still stores, by name, with its alarm. */
const kept = (room: DurableObjectStub) =>
  runInDurableObject(room, async (_, state) =>
    [...state.storage.kv.list()]
      .map(([key]) => key)
      .concat((await state.storage.getAlarm()) === null ? [] : ["alarm"])
      .concat(
        state.storage.sql
          .exec<{ name: string }>(
            "SELECT name FROM sqlite_master WHERE name NOT LIKE '_cf_%' AND name NOT LIKE 'sqlite_%'",
          )
          .toArray()
          .map(({ name }) => name),
      ),
  );
const put = (phone: Phone, space: string, ids: string[]) =>
  status(
    phone.call("POST", `/v1/spaces/${space}/entries`, {
      entries: ids.map((one) => ({ id: one, sealed: note })),
    }),
  );

it("lets one guest in, and nobody after", async () => {
  const [host, guest, late, meeting] = [new Phone(), new Phone(), new Phone(), id()];
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  expect(await status(late.call("GET", `/v1/meetings/${meeting}`))).toBe(200);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/opening`, { note }))).toBe(404);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/guest`, { note }))).toBe(409);
  expect(await status(guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note }))).toBe(204);
  expect(await status(late.call("PUT", `/v1/meetings/${meeting}/guest`, { note }))).toBe(409);
  expect(await status(late.call("GET", `/v1/meetings/${meeting}`))).toBe(404);
  expect(await status(late.call("DELETE", `/v1/meetings/${meeting}`))).toBe(404);
  expect(await status(new Phone().call("POST", "/v1/meetings", { id: meeting, note }))).toBe(409);
});

it("connects nobody without the host's yes", async () => {
  const [host, guest, meeting, space] = [new Phone(), new Phone(), id(), id()];
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  await guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note });
  expect(await status(guest.call("PUT", `/v1/meetings/${meeting}/opening`, { note }))).toBe(404);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(404);
  await host.call("PUT", `/v1/meetings/${meeting}/opening`, { note });
  expect(await status(guest.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(404);
  expect(await entries(guest, space)).toBe(404);
});

it("is over after ten minutes, and nothing of it is kept", async () => {
  const [host, meeting] = [new Phone(), id()];
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  const room = exports.MeetingPlace.getByName(meeting);
  const wait = await runInDurableObject(
    room,
    async (_, state) => ((await state.storage.getAlarm()) ?? 0) - Date.now(),
  );
  expect(wait).toBeGreaterThan(590_000);
  expect(wait).toBeLessThanOrEqual(600_000);
  await runDurableObjectAlarm(room);
  expect(await kept(room)).toEqual([]);
  expect(await status(host.call("GET", `/v1/meetings/${meeting}`))).toBe(404);
});

it("gives what one puts to the other, in order and once", async () => {
  const { host, guest, space } = await pair();
  const ids = [id(), id(), id()];
  expect(await put(host, space, ids.slice(0, 2))).toBe(204);
  expect(await put(host, space, ids)).toBe(204);
  const found = await entries(guest, space);
  if (typeof found === "number") throw new Error(`${found}`);
  expect(found.entries.map((entry) => entry.id)).toEqual(ids);
  expect(found.entries.every((entry) => !entry.isMine && entry.sealed === note)).toBe(true);
  expect(await entries(host, space)).toMatchObject({
    entries: [{ isMine: true }, { isMine: true }, { isMine: true }],
  });
  expect(await entries(guest, space, found.entries[1]?.seq ?? 0)).toMatchObject({
    entries: [{ id: ids[2] }],
    hasMore: false,
    isEnded: false,
  });
});

it("shows a space to its two alone", async () => {
  const { host, space } = await pair();
  const stranger = new Phone();
  await put(host, space, [id()]);
  expect(await entries(stranger, space)).toBe(404);
  expect(await put(stranger, space, [id()])).toBe(404);
  expect(await status(stranger.call("DELETE", `/v1/spaces/${space}`))).toBe(404);
  expect(await status(stranger.call("POST", "/v1/spaces", { id: id(), like: space }))).toBe(404);
});

it("makes another space for the same two", async () => {
  const { host, guest, space } = await pair();
  const more = id();
  expect(await status(host.call("POST", "/v1/spaces", { id: more, like: space }))).toBe(204);
  await put(guest, more, [id()]);
  expect(await entries(host, more)).toMatchObject({ entries: [{ isMine: false }] });
  // Asked for again by either of them, it is the same one.
  for (const phone of [host, guest])
    expect(await status(phone.call("POST", "/v1/spaces", { id: more, like: space }))).toBe(204);
  // Nobody can be put into a space that others have.
  const others = await pair();
  const answer = await others.host.call("POST", "/v1/spaces", { id: more, like: others.space });
  expect([answer.status, await answer.json()]).toEqual([409, { code: "taken" }]);
});

/** A space the host shows the guest, with one entry in it. */
async function shown() {
  const two = await pair();
  const view = id();
  const make = (phone: Phone, isViewing = true) =>
    status(phone.call("POST", "/v1/spaces", { id: view, like: two.space, isViewing }));
  expect(await make(two.host)).toBe(204);
  expect(await put(two.host, view, [id()])).toBe(204);
  return { ...two, view, make };
}

it("takes nothing from the one it is only shown to", async () => {
  const { host, guest, view, make } = await shown();
  const answer = await guest.call("POST", `/v1/spaces/${view}/entries`, {
    entries: [{ id: id(), sealed: note }],
  });
  expect([answer.status, await answer.json()]).toEqual([403, { code: "viewOnly" }]);
  expect(await entries(guest, view)).toMatchObject({
    entries: [{ isMine: false }],
    isEnded: false,
  });
  expect(await put(new Phone(), view, [id()])).toBe(404);
  // Asking for it again makes nobody else its writer, and doesn't open it to both.
  expect([
    await make(host),
    await make(guest),
    await make(guest, false),
    await make(host, false),
  ]).toEqual([204, 409, 409, 409]);
  expect(await put(guest, view, [id()])).toBe(403);
  expect(await put(host, view, [id()])).toBe(204);
});

it("lets nobody else close what is only shown", async () => {
  const { host, guest, view } = await shown();
  expect(await status(new Phone().call("DELETE", `/v1/spaces/${view}`))).toBe(404);
  expect(await entries(guest, view)).toMatchObject({ entries: [{}], isEnded: false });
  expect(await put(host, view, [id()])).toBe(204);
});

it("never turns a space both write in into one that is only shown", async () => {
  const { host, guest, space } = await pair();
  expect(
    await status(host.call("POST", "/v1/spaces", { id: space, like: space, isViewing: true })),
  ).toBe(409);
  expect(await put(guest, space, [id()])).toBe(204);
});

it.each(["host", "guest"] as const)(
  "leaves nothing to read of what was only shown once the %s leaves",
  async (who) => {
    const { host, guest, space, view, [who]: one } = await shown();
    expect(await status(one.call("DELETE", `/v1/spaces/${view}`))).toBe(204);
    for (const phone of [host, guest]) expect(await entries(phone, view)).toBe(404);
    expect(await kept(exports.SharedSpace.getByName(view))).toEqual(["closed"]);
    // The two are connected still.
    expect(await put(guest, space, [id()])).toBe(204);
  },
);

it.each(["host", "guest"] as const)(
  "makes nothing again of what was only shown once the %s left",
  async (who) => {
    const { host, guest, view, make, [who]: one } = await shown();
    await one.call("DELETE", `/v1/spaces/${view}`);
    for (const phone of [guest, host])
      for (const isViewing of [true, false]) expect(await make(phone, isViewing)).toBe(409);
    for (const phone of [host, guest])
      expect([await put(phone, view, [id()]), await entries(phone, view)]).toEqual([404, 404]);
  },
);

it("lets whoever makes it write, whichever of the two that is", async () => {
  const { host, guest, space } = await pair();
  for (const [maker, other] of [
    [host, guest],
    [guest, host],
  ] as const) {
    const view = id();
    expect(
      await status(maker.call("POST", "/v1/spaces", { id: view, like: space, isViewing: true })),
    ).toBe(204);
    expect([await put(maker, view, [id()]), await put(other, view, [id()])]).toEqual([204, 403]);
  }
});

it("shows several people the same, and takes it from one alone", async () => {
  const host = new Phone();
  const views = [];
  for (const guest of [new Phone(), new Phone()]) {
    const [{ space }, view] = [await pair({ host, guest }), id()];
    await host.call("POST", "/v1/spaces", { id: view, like: space, isViewing: true });
    await put(host, view, [id()]);
    views.push({ guest, view });
  }
  const [first, second] = views;
  if (!first || !second) throw new Error("two were made");
  expect(await entries(first.guest, second.view)).toBe(404);
  await host.call("DELETE", `/v1/spaces/${first.view}`);
  expect(await entries(first.guest, first.view)).toBe(404);
  expect(await entries(second.guest, second.view)).toMatchObject({ entries: [{}], isEnded: false });
});

it("brings nothing new once one leaves, and keeps nothing once both do", async () => {
  const { host, guest, space } = await pair();
  await put(host, space, [id()]);
  expect(await status(host.call("DELETE", `/v1/spaces/${space}`))).toBe(204);
  expect(await entries(host, space)).toBe(404);
  expect(await entries(guest, space)).toMatchObject({ entries: [{}], isEnded: true });
  expect(await put(guest, space, [id()])).toBe(410);
  expect(await put(new Phone(), space, [id()])).toBe(404);
  expect(await status(guest.call("DELETE", `/v1/spaces/${space}`))).toBe(204);
  expect(await kept(exports.SharedSpace.getByName(space))).toEqual([]);
});

it("lets the one who stayed read for thirty days", async () => {
  const { host, guest, space } = await pair();
  await put(host, space, [id()]);
  await host.call("DELETE", `/v1/spaces/${space}`);
  const room = exports.SharedSpace.getByName(space);
  const days = await runInDurableObject(
    room,
    async (_, state) => (((await state.storage.getAlarm()) ?? 0) - Date.now()) / 86_400_000,
  );
  expect(days).toBeCloseTo(30, 2);
  await runDurableObjectAlarm(room);
  expect(await kept(room)).toEqual([]);
  expect(await entries(guest, space)).toBe(404);
});

it("gives what is there two hundred at a time", async () => {
  const { host, guest, space } = await pair();
  for (let batch = 0; batch < 3; batch++) await put(host, space, Array.from({ length: 67 }, id));
  const first = await entries(guest, space);
  if (typeof first === "number") throw new Error(`${first}`);
  expect([first.entries.length, first.hasMore]).toEqual([200, true]);
  expect(await entries(guest, space, 1)).toMatchObject({ hasMore: false });
  expect(await entries(guest, space, first.entries.at(-1)?.seq)).toMatchObject({
    entries: [{}],
    hasMore: false,
  });
});

it("takes no more than there is room for", async () => {
  const { host, space } = await pair();
  const early = id();
  await put(host, space, [early]);
  await runInDurableObject(exports.SharedSpace.getByName(space), (_, state) => {
    state.storage.sql.exec(
      "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 19998) INSERT INTO entry (id, person, at, sealed) SELECT 'n' || i, 'x', 0, 'x' FROM n",
    );
  });
  expect(await put(host, space, [id(), id()])).toBe(409);
  const last = id();
  expect(await put(host, space, [early, last, last])).toBe(204);
  // It is there, so sending it again is no trouble.
  expect(await put(host, space, [last])).toBe(204);
  expect(await put(host, space, [last, id()])).toBe(409);
});

it("takes the same step again after an answer that was lost", async () => {
  const { host, guest, meeting, space } = await pair();
  expect(await status(guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note }))).toBe(204);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/opening`, { note }))).toBe(204);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(204);
  // But not another one in its place.
  expect(
    await status(guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note: btoa("other") })),
  ).toBe(409);
  expect(
    await status(host.call("PUT", `/v1/meetings/${meeting}/opening`, { note: btoa("other") })),
  ).toBe(404);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space: id() }))).toBe(
    404,
  );
});

it("takes nothing that isn't sealed", async () => {
  const { host, space } = await pair();
  expect(
    await status(
      host.call("POST", `/v1/spaces/${space}/entries`, {
        entries: [{ id: id(), sealed: "結婚式" }],
      }),
    ),
  ).toBe(400);
  expect(await status(host.call("POST", "/v1/meetings", { id: "short", note }))).toBe(400);
});

it("shows each what the other left, and never who they are", async () => {
  const [host, guest, meeting, space] = [new Phone(), new Phone(), id(), id()];
  const see = async (phone: Phone) => (await phone.call("GET", `/v1/meetings/${meeting}`)).json();
  const ends = expect.any(String) as unknown;
  const lasts = async () =>
    (Date.parse(((await see(host)) as { ends: string }).ends) - Date.now()) / 60_000;
  await host.call("POST", "/v1/meetings", { id: meeting, note: btoa("host") });
  expect(await see(guest)).toEqual({ host: btoa("host"), ends });
  expect(await lasts()).toBeCloseTo(10, 1);
  await guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note: btoa("guest") });
  await host.call("PUT", `/v1/meetings/${meeting}/opening`, { note: btoa("key") });
  await host.call("PUT", `/v1/meetings/${meeting}/space`, { space });
  for (const phone of [host, guest])
    expect(await see(phone)).toEqual({
      host: btoa("host"),
      guest: btoa("guest"),
      opening: btoa("key"),
      space,
      ends,
    });
});

it("is over on time even when the alarm is late", async () => {
  const [host, guest, meeting] = [new Phone(), new Phone(), id()];
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  vi.useFakeTimers({ now: Date.now() + 601_000, toFake: ["Date"] });
  try {
    expect(await status(host.call("GET", `/v1/meetings/${meeting}`))).toBe(404);
    expect(await status(guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note }))).toBe(404);
    expect(await status(host.call("POST", "/v1/meetings", { id: meeting, note }))).toBe(409);
  } finally {
    vi.useRealTimers();
  }
});

it("keeps nothing of a meeting that either ends", async () => {
  for (const who of ["host", "guest"] as const) {
    const { [who]: one, meeting } = await pair();
    expect(await status(one.call("DELETE", `/v1/meetings/${meeting}`))).toBe(204);
    expect(await kept(exports.MeetingPlace.getByName(meeting))).toEqual([]);
    expect(await status(one.call("GET", `/v1/meetings/${meeting}`))).toBe(404);
  }
});

it("leaves nothing behind when asked for what isn't there", async () => {
  const [phone, meeting, space] = [new Phone(), id(), id()];
  await phone.call("GET", `/v1/meetings/${meeting}`);
  await phone.call("GET", `/v1/spaces/${space}/entries`);
  expect(await kept(exports.MeetingPlace.getByName(meeting))).toEqual([]);
  expect(await kept(exports.SharedSpace.getByName(space))).toEqual([]);
});

it("makes nothing more from a space that ended", async () => {
  const { host, guest, space } = await pair();
  await host.call("DELETE", `/v1/spaces/${space}`);
  expect(await status(guest.call("POST", "/v1/spaces", { id: id(), like: space }))).toBe(404);
  // Nor is one that ended taken for a new one of the same two.
  const again = await pair({ host, guest });
  expect(await status(host.call("POST", "/v1/spaces", { id: space, like: again.space }))).toBe(409);
});

it("stops at twenty mebibytes", async () => {
  const { host, space } = await pair();
  await runInDurableObject(exports.SharedSpace.getByName(space), (_, state) => {
    for (let n = 0; n < 10; n++)
      state.storage.sql.exec(
        "INSERT INTO entry (id, person, at, sealed) VALUES (?, 'x', 0, ?)",
        `big${n}`,
        "x".repeat(1_990_000),
      );
  });
  const last = id();
  expect(await put(host, space, [last])).toBe(204);
  await runInDurableObject(exports.SharedSpace.getByName(space), (_, state) => {
    state.storage.sql.exec(
      "INSERT INTO entry (id, person, at, sealed) VALUES ('more', 'x', 0, ?)",
      "x".repeat(1_500_000),
    );
  });
  expect(await put(host, space, [last])).toBe(204);
  expect(await put(host, space, [id()])).toBe(409);
});

it("writes nothing of it in the log", async () => {
  const wrote = (["log", "info", "warn", "error", "debug"] as const).map((level) =>
    vi.spyOn(console, level),
  );
  try {
    const { host, guest, meeting, space } = await pair();
    await host.call("GET", `/v1/meetings/${meeting}`);
    await host.call("DELETE", `/v1/meetings/${meeting}`);
    await host.call("POST", "/v1/spaces", { id: id(), like: space });
    await put(host, space, [id()]);
    await entries(guest, space);
    await host.call("DELETE", `/v1/spaces/${space}`);
    for (const spy of wrote) expect(spy).not.toHaveBeenCalled();
  } finally {
    for (const spy of wrote) spy.mockRestore();
  }
});

it("takes the same invitation again, and no other in its place", async () => {
  const [host, meeting] = [new Phone(), id()];
  for (const _ of [1, 2])
    expect(await status(host.call("POST", "/v1/meetings", { id: meeting, note }))).toBe(204);
  expect(
    await status(host.call("POST", "/v1/meetings", { id: meeting, note: btoa("other") })),
  ).toBe(409);
  expect(await status(new Phone().call("POST", "/v1/meetings", { id: meeting, note }))).toBe(409);
});

it("keeps an entry as it first came", async () => {
  const { host, guest, space } = await pair();
  const [one, before] = [id(), Date.now()];
  await put(host, space, [one]);
  await host.call("POST", `/v1/spaces/${space}/entries`, {
    entries: [{ id: one, sealed: btoa("other") }],
  });
  const two = id();
  await host.call("POST", `/v1/spaces/${space}/entries`, {
    entries: [
      { id: two, sealed: note },
      { id: two, sealed: btoa("other") },
    ],
  });
  const found = (await (await guest.call("GET", `/v1/spaces/${space}/entries`)).json()) as {
    entries: { sealed: string; at: string }[];
  };
  expect(found.entries.map((entry) => entry.sealed)).toEqual([note, note]);
  expect(Date.parse(found.entries[0]?.at ?? "")).toBeGreaterThanOrEqual(before);
});

it("gives the guest ten more minutes to hear the yes", async () => {
  const [host, guest, meeting, space] = [new Phone(), new Phone(), id(), id()];
  vi.useFakeTimers({ now: Date.now(), toFake: ["Date"] });
  try {
    await host.call("POST", "/v1/meetings", { id: meeting, note });
    await guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note });
    await host.call("PUT", `/v1/meetings/${meeting}/opening`, { note });
    vi.setSystemTime(Date.now() + 599_000);
    expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(204);
    expect(
      await runInDurableObject(exports.MeetingPlace.getByName(meeting), (_, state) =>
        state.storage.getAlarm(),
      ),
    ).toBe(Date.now() + 600_000);
    vi.setSystemTime(Date.now() + 300_000);
    expect(await (await guest.call("GET", `/v1/meetings/${meeting}`)).json()).toMatchObject({
      space,
    });
    // Saying yes again doesn't keep it any longer.
    expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(204);
    vi.setSystemTime(Date.now() + 301_000);
    expect(await status(guest.call("GET", `/v1/meetings/${meeting}`))).toBe(404);
  } finally {
    vi.useRealTimers();
  }
});

async function waiting({ host, guest } = { host: new Phone(), guest: new Phone() }) {
  const meeting = id();
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  await guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note });
  await host.call("PUT", `/v1/meetings/${meeting}/opening`, { note });
  return { host, guest, meeting };
}

it("says yes to one space alone, even at once", async () => {
  const { host, guest, meeting } = await waiting();
  const spaces = [id(), id()];
  const answers = await Promise.all(
    spaces.map((space) => status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))),
  );
  expect(answers).toEqual(expect.arrayContaining([204, 404]));
  const chosen = spaces[answers.indexOf(204)] ?? "";
  expect(await (await guest.call("GET", `/v1/meetings/${meeting}`)).json()).toMatchObject({
    space: chosen,
  });
  expect(await entries(guest, spaces[answers.indexOf(404)] ?? "")).toBe(404);
});

it("tells the guest of a space only once it is there", async () => {
  const { host, guest, meeting } = await waiting();
  const [space, place] = [id(), exports.MeetingPlace.getByName(meeting)];
  const seen = async () => (await guest.call("GET", `/v1/meetings/${meeting}`)).json();
  expect(await place.agree(host.person, space)).toMatchObject({ isMade: false });
  expect(await seen()).not.toHaveProperty("space");
  // Neither does another one that comes to the same meeting.
  await place.made(id());
  await place.refuse(id());
  expect(await seen()).not.toHaveProperty("space");
  await place.made(space);
  expect(await seen()).toMatchObject({ space });
});

/** The same yes, which looked at the meeting before the first one was done and goes on after everything else. */
async function lateYes({ host, guest, meeting, space }: Awaited<ReturnType<typeof pair>>) {
  const agree = vi
    .spyOn(MeetingPlace.prototype, "agree")
    .mockResolvedValueOnce({ people: [host.person, guest.person], isMade: false });
  try {
    return await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }));
  } finally {
    agree.mockRestore();
  }
}

it("leaves a space in use alone when the same yes comes late", async () => {
  const two = await pair();
  await put(two.guest, two.space, [id()]);
  await two.guest.call("DELETE", `/v1/meetings/${two.meeting}`);
  expect(await lateYes(two)).toBe(204);
  for (const phone of [two.host, two.guest])
    expect(await entries(phone, two.space)).toMatchObject({ entries: [{}], isEnded: false });
});

it("still tells of the space when the same yes comes after one left", async () => {
  const two = await pair();
  await two.guest.call("DELETE", `/v1/spaces/${two.space}`);
  expect(await lateYes(two)).toBe(409);
  expect(await (await two.host.call("GET", `/v1/meetings/${two.meeting}`)).json()).toMatchObject({
    space: two.space,
  });
});

it.each([
  ["a", "b"],
  ["b", "a"],
])("goes on with the same yes after a failure midway (%s, %s)", async (first, second) => {
  const { host, guest, meeting } = await waiting({
    host: new Phone(`apple:${first}${id()}`),
    guest: new Phone(`apple:${second}${id()}`),
  });
  const space = id();
  const say = (one: string) =>
    status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space: one }));
  const ends = async () =>
    ((await (await host.call("GET", `/v1/meetings/${meeting}`)).json()) as { ends: string }).ends;
  const [made, wrote] = [
    vi.spyOn(MeetingPlace.prototype, "made").mockImplementationOnce(() => {
      throw new Error("made up");
    }),
    vi.spyOn(console, "error").mockReturnValue(),
  ];
  try {
    expect(await say(space)).toBe(500);
  } finally {
    for (const spy of [made, wrote]) spy.mockRestore();
  }
  const before = await ends();
  expect(await say(id())).toBe(404);
  expect(await say(space)).toBe(204);
  expect(await ends()).toBe(before);
  expect(await entries(guest, space)).toMatchObject({ entries: [] });
});

it("doesn't bring back a space both left", async () => {
  const { host, guest, meeting, space } = await pair();
  for (const phone of [host, guest]) await phone.call("DELETE", `/v1/spaces/${space}`);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(204);
  expect(await kept(exports.SharedSpace.getByName(space))).toEqual([]);
});

it("lets the host choose again when the space is others'", async () => {
  const others = await pair();
  const [host, guest, meeting] = [new Phone(), new Phone(), id()];
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  await guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note });
  await host.call("PUT", `/v1/meetings/${meeting}/opening`, { note });
  const answer = await host.call("PUT", `/v1/meetings/${meeting}/space`, { space: others.space });
  expect([answer.status, await answer.json()]).toEqual([409, { code: "taken" }]);
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space: id() }))).toBe(
    204,
  );
});

it("says what is wrong by its name", async () => {
  const { host, guest, meeting, space } = await pair();
  const stranger = new Phone();
  const code = async (response: Promise<Response>) =>
    ((await (await response).json()) as { code: string }).code;
  expect(await code(stranger.call("POST", "/v1/meetings", { id: meeting, note }))).toBe("taken");
  expect(await code(stranger.call("PUT", `/v1/meetings/${meeting}/guest`, { note }))).toBe("taken");
  for (const [method, path, body] of [
    ["GET", `/v1/meetings/${meeting}`],
    ["PUT", `/v1/meetings/${meeting}/opening`, { note }],
    ["PUT", `/v1/meetings/${meeting}/space`, { space }],
    ["DELETE", `/v1/meetings/${meeting}`],
    ["PUT", `/v1/meetings/${id()}/guest`, { note }],
    ["POST", "/v1/spaces", { id: id(), like: space }],
    ["POST", `/v1/spaces/${space}/entries`, { entries: [{ id: id(), sealed: note }] }],
    ["GET", `/v1/spaces/${space}/entries`],
    ["DELETE", `/v1/spaces/${space}`],
  ] as const)
    expect(await code(stranger.call(method, path, body)), `${method} ${path}`).toBe("notFound");
  await host.call("DELETE", `/v1/spaces/${space}`);
  expect(
    await code(
      guest.call("POST", `/v1/spaces/${space}/entries`, { entries: [{ id: id(), sealed: note }] }),
    ),
  ).toBe("ended");
});

it("needs a sign-in for every step", async () => {
  const [meeting, space] = [`/v1/meetings/${id()}`, `/v1/spaces/${id()}`];
  for (const [method, path, body] of [
    ["POST", "/v1/meetings", { id: id(), note }],
    ["GET", meeting],
    ["PUT", `${meeting}/guest`, { note }],
    ["PUT", `${meeting}/opening`, { note }],
    ["PUT", `${meeting}/space`, { space: id() }],
    ["DELETE", meeting],
    ["POST", "/v1/spaces", { id: id(), like: id() }],
    ["POST", `${space}/entries`, { entries: [{ id: id(), sealed: note }] }],
    ["GET", `${space}/entries`],
    ["DELETE", space],
  ] as const)
    expect(await status(new Phone().call(method, path, body, "made up")), `${method} ${path}`).toBe(
      401,
    );
});
