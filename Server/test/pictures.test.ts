import { env, exports } from "cloudflare:workers";
import { runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { afterEach, expect, it, vi } from "vitest";
import { Phone } from "./phone";

const id = () => crypto.randomUUID().replaceAll("-", "");
const note = btoa("sealed");
const status = async (response: Promise<Response>) => (await response).status;
const code = async (response: Response) =>
  [response.status, ((await response.json()) as { code: string }).code] as const;
const sealed = (words = "a picture") => new Uint8Array(new TextEncoder().encode(words));

afterEach(() => {
  vi.restoreAllMocks();
  vi.useRealTimers();
});

/** Two people, and what the host shows the guest. */
async function pair(host = new Phone(), guest = new Phone()) {
  const [meeting, space] = [id(), id()];
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  await guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note });
  await host.call("PUT", `/v1/meetings/${meeting}/opening`, { note });
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(204);
  const view = id();
  expect(
    await status(host.call("POST", "/v1/spaces", { id: view, like: space, isViewing: true })),
  ).toBe(204);
  return { host, guest, space, view };
}
const send = (phone: Phone, picture: string, words?: string) =>
  status(phone.carry(`/v1/pictures/${picture}`, sealed(words)));
const lend = (phone: Phone, space: string, picture: string) =>
  phone.call("PUT", `/v1/spaces/${space}/pictures/${picture}`);
const take = (phone: Phone, space: string, picture: string) =>
  phone.call("DELETE", `/v1/spaces/${space}/pictures/${picture}`);
const see = async (phone: Phone, space: string, picture: string) => {
  const response = await phone.call("GET", `/v1/spaces/${space}/pictures/${picture}`);
  return response.status === 200
    ? new TextDecoder().decode(await response.arrayBuffer())
    : response.status;
};
const shelfOf = (phone: Phone) => exports.PictureShelf.getByName(phone.person);
type Queue = { r2: { take(work: () => Promise<void>): Promise<void> } };
/** Until the shelf is done with R2. */
const settled = (phone: Phone) =>
  runInDurableObject(shelfOf(phone), (shelf) =>
    (shelf as unknown as Queue).r2.take(async () => {}),
  );
/** Tells when so many more have asked the shelf for a turn at R2. */
const lineOf = async (phone: Phone) => {
  const asked = await runInDurableObject(shelfOf(phone), (shelf) =>
    vi.spyOn((shelf as unknown as Queue).r2, "take"),
  );
  return (count: number) => vi.waitFor(() => expect(asked).toHaveBeenCalledTimes(count));
};
/** What R2 has of someone's. */
const kept = async (phone: Phone) => {
  await settled(phone);
  const place = exports.PictureShelf.idFromName(phone.person).toString();
  return (await env.PICTURES.list({ prefix: `${place}/` })).objects.map(({ key }) =>
    key.slice(place.length + 1),
  );
};
const rows = (phone: Phone) =>
  runInDurableObject(shelfOf(phone), (_, state) => [
    ...state.storage.sql.exec("SELECT id FROM picture"),
    ...state.storage.sql.exec("SELECT picture FROM loan"),
  ]);

async function shown() {
  const two = await pair();
  const picture = id();
  expect(await send(two.host, picture)).toBe(204);
  expect(await status(lend(two.host, two.view, picture))).toBe(204);
  return { ...two, picture };
}

it("shows a picture to those of the space alone, as it was sent", async () => {
  const { host, guest, view, picture } = await shown();
  for (const phone of [host, guest]) expect(await see(phone, view, picture)).toBe("a picture");
  expect(await see(new Phone(), view, picture)).toBe(404);
  const answer = await guest.call("GET", `/v1/spaces/${view}/pictures/${picture}`);
  expect([answer.headers.get("content-type"), answer.headers.get("cache-control")]).toEqual([
    "application/octet-stream",
    "no-store",
  ]);
  await answer.body?.cancel();
});

it("opens a picture only where it was lent", async () => {
  const { host, guest, space, view, picture } = await shown();
  expect(await see(guest, space, picture)).toBe(404);
  const other = await pair(host);
  expect(await see(other.guest, other.view, picture)).toBe(404);
  expect(await see(other.guest, view, picture)).toBe(404);
});

it("takes no picture from the one it is only shown to, nor lets them take one away", async () => {
  const { host, guest, view, picture } = await shown();
  const own = id();
  await send(guest, own);
  expect(await code(await lend(guest, view, own))).toEqual([403, "viewOnly"]);
  expect(await code(await take(guest, view, picture))).toEqual([403, "viewOnly"]);
  expect(await see(host, view, picture)).toBe("a picture");
});

it("lets both put pictures in what they use together, and take away the other's", async () => {
  const { host, guest, space } = await pair();
  const [mine, theirs] = [id(), id()];
  for (const [phone, picture] of [
    [host, mine],
    [guest, theirs],
  ] as const) {
    await send(phone, picture, picture);
    expect(await status(lend(phone, space, picture))).toBe(204);
  }
  expect([await see(guest, space, mine), await see(host, space, theirs)]).toEqual([mine, theirs]);
  expect(await status(take(host, space, theirs))).toBe(204);
  expect([await see(host, space, theirs), await kept(guest)]).toEqual([404, []]);
  expect(await kept(host)).toEqual([mine]);
});

it("takes back the one picture it was asked for", async () => {
  const { host, guest, view, picture } = await shown();
  const other = id();
  await send(host, other, "another");
  await lend(host, view, other);
  await take(host, view, picture);
  expect([await see(guest, view, picture), await see(guest, view, other)]).toEqual([
    404,
    "another",
  ]);
  expect(await kept(host)).toEqual([other]);
});

it("deletes a picture as soon as it is lent to nobody, and not before", async () => {
  const host = new Phone();
  const [first, second, picture] = [await pair(host), await pair(host), id()];
  await send(host, picture);
  for (const { view } of [first, second]) await lend(host, view, picture);
  expect(await status(take(host, first.view, picture))).toBe(204);
  expect(await see(first.guest, first.view, picture)).toBe(404);
  expect(await see(second.guest, second.view, picture)).toBe("a picture");
  // Asked again, it takes nothing from the others.
  expect(await status(take(host, first.view, picture))).toBe(204);
  expect(await kept(host)).toEqual([picture]);
  expect(await status(take(host, second.view, picture))).toBe(204);
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it.each(["host", "guest"] as const)(
  "deletes what was shown when the %s ends it, and keeps what others see",
  async (who) => {
    const { host, guest, view, picture } = await shown();
    const [other, both] = [await pair(host), id()];
    await send(host, both);
    for (const one of [view, other.view]) await lend(host, one, both);
    expect(await status((who === "host" ? host : guest).call("DELETE", `/v1/spaces/${view}`))).toBe(
      204,
    );
    expect([await see(guest, view, picture), await see(guest, view, both)]).toEqual([404, 404]);
    expect(await kept(host)).toEqual([both]);
    expect(await see(other.guest, other.view, both)).toBe("a picture");
    expect(await status(lend(host, view, both))).toBe(404);
  },
);

/** What two use together, with a picture of each. */
async function together() {
  const two = await pair();
  const [mine, theirs] = [id(), id()];
  for (const [phone, picture] of [
    [two.host, mine],
    [two.guest, theirs],
  ] as const) {
    await send(phone, picture, picture);
    await lend(phone, two.space, picture);
  }
  return { ...two, mine, theirs };
}
const DAY = 24 * 60 * 60 * 1000;

it("keeps both people's pictures for the one who stays, until they leave too", async () => {
  const { host, guest, space, mine, theirs } = await together();
  await guest.call("DELETE", `/v1/spaces/${space}`);
  expect([await see(host, space, mine), await see(host, space, theirs)]).toEqual([mine, theirs]);
  expect(await see(guest, space, mine)).toBe(404);
  const late = id();
  await send(host, late);
  expect(await code(await lend(host, space, late))).toEqual([410, "ended"]);
  expect(await code(await take(host, space, mine))).toEqual([410, "ended"]);
  await host.call("DELETE", `/v1/spaces/${space}`);
  expect([await kept(host), await kept(guest)]).toEqual([[late], []]);
});

it("deletes them after 30 days, although nobody comes back", async () => {
  const { guest, host, space, mine } = await together();
  const there = exports.SharedSpace.getByName(space);
  await guest.call("DELETE", `/v1/spaces/${space}`);
  const now = Date.now();
  expect(await runInDurableObject(there, (_, state) => state.storage.getAlarm())).toBeGreaterThan(
    now + 29 * DAY,
  );
  // Nor does the shelf take them for ones nobody was shown.
  vi.setSystemTime(now + 29 * DAY);
  for (const phone of [host, guest]) await runDurableObjectAlarm(shelfOf(phone));
  expect(await see(host, space, mine)).toBe(mine);
  vi.setSystemTime(now + 30 * DAY + 60_000);
  const said = vi.spyOn(console, "error").mockReturnValue();
  await runInDurableObject(shelfOf(host), (shelf) => {
    vi.spyOn(Object.getPrototypeOf(shelf) as typeof shelf, "takeBack").mockRejectedValueOnce(
      new Error("made up"),
    );
  });
  expect(await runDurableObjectAlarm(there)).toBe(true);
  expect(said).toHaveBeenCalledWith('{"event":"pictures_not_returned","error":"Error"}');
  expect([...(await kept(host)), ...(await kept(guest))]).toHaveLength(1);
  // It wakes again by itself for the one that would not go.
  const next = await runInDurableObject(there, (_, state) => state.storage.getAlarm());
  expect((next ?? Infinity) - Date.now()).toBeLessThanOrEqual(60_000);
  expect((next ?? 0) - Date.now()).toBeGreaterThan(50_000);
  expect(await runDurableObjectAlarm(there)).toBe(true);
  expect([await kept(host), await kept(guest)]).toEqual([[], []]);
  expect([await rows(host), await rows(guest)]).toEqual([[], []]);
  expect(await see(host, space, mine)).toBe(404);
});

it("lends nothing that isn't on the person's own shelf", async () => {
  const { host, guest, space, picture } = await shown();
  expect(await code(await lend(host, space, id()))).toEqual([409, "noPicture"]);
  expect(await code(await lend(guest, space, picture))).toEqual([409, "noPicture"]);
  // Nor under an id that the other has there already.
  await lend(host, space, picture);
  await send(guest, picture, "another");
  expect(await code(await lend(guest, space, picture))).toEqual([409, "noPicture"]);
  expect(await see(host, space, picture)).toBe("a picture");
});

it("shows no picture to an outside agent", async () => {
  const [person, space, project, picture] = [new Phone(), id(), id(), id()];
  await exports.SharedSpace.getByName(space).found([person.person, `agent:${id()}`], {
    pass: id(),
  });
  expect(await status(person.call("POST", "/v1/spaces", { id: project, like: space }))).toBe(204);
  await send(person, picture);
  for (const one of [space, project])
    expect(await code(await lend(person, one, picture))).toEqual([404, "notFound"]);
});

it("keeps a picture as it was first sent", async () => {
  const { host, guest, view, picture } = await shown();
  expect(await send(host, picture, "another")).toBe(204);
  expect(await see(guest, view, picture)).toBe("a picture");
});

it("takes only bytes, and some of them", async () => {
  const phone = new Phone();
  const path = `/v1/pictures/${id()}`;
  expect(await code(await phone.carry(path, sealed(""))).then(([, why]) => why)).toBe("invalid");
  expect(await status(phone.carry(path, sealed(), "image/jpeg"))).toBe(400);
  expect(await status(phone.carry("/v1/pictures/short", sealed()))).toBe(400);
  expect(await status(phone.carry(path, new Uint8Array(1024 * 1024 + 1)))).toBe(413);
  expect(await kept(phone)).toEqual([]);
  expect(await status(phone.carry(path, new Uint8Array(1024 * 1024)))).toBe(204);
});

it("keeps no more than 300 MiB of one person", async () => {
  const phone = new Phone();
  const [there, picture] = [id(), id()];
  await send(phone, there);
  const fill = (left: number) =>
    runInDurableObject(shelfOf(phone), (_, state) => {
      state.storage.sql.exec("UPDATE picture SET size = ?", 300 * 1024 * 1024 - left);
    });
  await fill(sealed().byteLength - 1);
  expect(await code(await phone.carry(`/v1/pictures/${picture}`, sealed()))).toEqual([409, "full"]);
  expect(await kept(phone)).toEqual([there]);
  await fill(sealed().byteLength);
  expect(await send(phone, picture)).toBe(204);
});

it("deletes after a day what nobody was shown, and nothing else", async () => {
  const { host, guest, view, picture } = await shown();
  const unlent = id();
  await send(host, unlent);
  const now = Date.now();
  vi.setSystemTime(now + 24 * 60 * 60 * 1000 - 60_000);
  expect(await runDurableObjectAlarm(shelfOf(host))).toBe(true);
  expect(await kept(host)).toHaveLength(2);
  vi.setSystemTime(now + 25 * 60 * 60 * 1000);
  // It wakes again by itself for what was left.
  expect(await runDurableObjectAlarm(shelfOf(host))).toBe(true);
  expect(await kept(host)).toEqual([picture]);
  expect(await see(guest, view, picture)).toBe("a picture");
  // It looks once more that R2 let go of it, and then sleeps.
  expect(await runDurableObjectAlarm(shelfOf(host))).toBe(true);
  expect(await runDurableObjectAlarm(shelfOf(host))).toBe(false);
});

/** Stands in for one call to R2, or by default lets it fail. */
const atR2 = (
  phone: Phone,
  what: "put" | "delete",
  how: (go: () => Promise<unknown>) => Promise<unknown> = () =>
    Promise.reject(new Error("made up")),
) =>
  runInDurableObject(shelfOf(phone), (shelf) => {
    const bucket = (shelf as unknown as { env: Env }).env.PICTURES;
    const real = bucket[what].bind(bucket) as (...all: unknown[]) => Promise<unknown>;
    vi.spyOn(bucket, what).mockImplementationOnce(((...all: unknown[]) =>
      how(() => real(...all))) as never);
  });

it("shows nobody what R2 would not delete at once, and deletes it later", async () => {
  const { host, guest, view, picture } = await shown();
  const said = vi.spyOn(console, "error").mockReturnValue();
  await atR2(host, "delete");
  expect(await status(take(host, view, picture))).toBe(204);
  expect([await see(guest, view, picture), await kept(host)]).toEqual([404, [picture]]);
  expect(said).toHaveBeenCalledWith('{"event":"pictures_not_deleted","error":"Error"}');
  const next = await runInDurableObject(shelfOf(host), (_, state) => state.storage.getAlarm());
  expect((next ?? Infinity) - Date.now()).toBeLessThanOrEqual(60_000);
  // On its way out, it is neither lent nor taken for one that is there.
  expect(await code(await lend(host, view, picture))).toEqual([409, "noPicture"]);
  expect(await code(await host.carry(`/v1/pictures/${picture}`, sealed()))).toEqual([409, "taken"]);
  await atR2(host, "delete");
  expect(await runDurableObjectAlarm(shelfOf(host))).toBe(true);
  expect(await kept(host)).toEqual([picture]);
  expect(await runDurableObjectAlarm(shelfOf(host))).toBe(true);
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it("waits a minute between tries, however old the picture is", async () => {
  const { host, view, picture } = await shown();
  vi.spyOn(console, "error").mockReturnValue();
  vi.setSystemTime(Date.now() + 3 * DAY);
  const wait = async () =>
    ((await runInDurableObject(shelfOf(host), (_, state) => state.storage.getAlarm())) ?? 0) -
    Date.now();
  await atR2(host, "delete");
  await take(host, view, picture);
  await atR2(host, "delete");
  await runDurableObjectAlarm(shelfOf(host));
  expect(await wait()).toBeGreaterThan(50_000);
  await runDurableObjectAlarm(shelfOf(host));
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it("ends a space although R2 would not delete its pictures at once", async () => {
  const { host, guest, view, picture } = await shown();
  const said = vi.spyOn(console, "error").mockReturnValue();
  await atR2(host, "delete");
  expect(await status(host.call("DELETE", `/v1/spaces/${view}`))).toBe(204);
  expect([await see(guest, view, picture), await kept(host)]).toEqual([404, [picture]]);
  expect(said).toHaveBeenCalledOnce();
  await runDurableObjectAlarm(shelfOf(host));
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

/** Holds one call to R2 back until it is let go. */
async function holding(phone: Phone, what: "put" | "delete") {
  let letGo = () => {};
  const until = new Promise<void>((done) => (letGo = done));
  await atR2(phone, what, async (go) => {
    await until;
    return go();
  });
  return letGo;
}

it("lets nobody wait for R2 when a picture is taken back, or a space left", async () => {
  for (const what of ["put", "delete"] as const) {
    const { host, guest, space, view, picture } = await shown();
    const [other, last, common] = [id(), id(), id()];
    for (const one of [other, last]) {
      await send(host, one);
      await lend(host, view, one);
    }
    await send(guest, common);
    await lend(guest, space, common);
    const letGo = await holding(host, what);
    const sending = what === "put" ? send(host, id()) : undefined;
    expect(await status(take(host, view, picture))).toBe(204);
    expect(await status(take(host, view, other))).toBe(204);
    expect(await see(guest, view, other)).toBe(404);
    expect(await status(host.call("DELETE", `/v1/spaces/${view}`))).toBe(204);
    expect(await see(guest, view, last)).toBe(404);
    expect(await status(host.call("DELETE", `/v1/spaces/${space}`))).toBe(204);
    expect(await see(host, space, common)).toBe(404);
    letGo();
    await sending;
    for (const phone of [host, guest]) await settled(phone);
  }
});

it("does not delete what was sent again while it was being deleted", async () => {
  const { host, guest, view, picture } = await shown();
  const letGo = await holding(host, "delete");
  await take(host, view, picture);
  const line = await lineOf(host);
  const again = send(host, picture);
  await line(1);
  const alarm = runDurableObjectAlarm(shelfOf(host));
  await line(2);
  letGo();
  expect(await again).toBe(204);
  await alarm;
  expect(await status(lend(host, view, picture))).toBe(204);
  expect([await see(guest, view, picture), await kept(host)]).toEqual(["a picture", [picture]]);
});

it("shows a picture to nobody while the shelf can't be reached", async () => {
  for (const end of ["take", "leave"] as const) {
    const { host, guest, view, picture } = await shown();
    vi.spyOn(console, "error").mockReturnValue();
    await runInDurableObject(shelfOf(host), (shelf) => {
      vi.spyOn(Object.getPrototypeOf(shelf) as typeof shelf, "takeBack").mockRejectedValueOnce(
        new Error("made up"),
      );
    });
    const ask = () =>
      status(
        end === "take" ? take(host, view, picture) : host.call("DELETE", `/v1/spaces/${view}`),
      );
    expect(await ask()).toBe(500);
    expect(await see(guest, view, picture)).toBe(404);
    expect(await ask()).toBe(204);
    expect([await kept(host), await rows(host)]).toEqual([[], []]);
  }
});

it("still shows a picture when lending it again fails", async () => {
  const { host, guest, view, picture } = await shown();
  vi.spyOn(console, "error").mockReturnValue();
  await runInDurableObject(shelfOf(host), (shelf) => {
    vi.spyOn(Object.getPrototypeOf(shelf) as typeof shelf, "lend").mockImplementationOnce(() => {
      throw new Error("made up");
    });
  });
  expect(await status(lend(host, view, picture))).toBe(500);
  expect(await see(guest, view, picture)).toBe("a picture");
});

it("counts a picture that is sent again once", async () => {
  const phone = new Phone();
  const [there, picture] = [id(), id()];
  vi.spyOn(console, "error").mockReturnValue();
  await send(phone, there);
  await atR2(phone, "put");
  expect(await send(phone, picture)).toBe(500);
  await runInDurableObject(shelfOf(phone), (_, state) => {
    const left = 300 * 1024 * 1024 - sealed().byteLength;
    state.storage.sql.exec("UPDATE picture SET size = ? WHERE id = ?", left, there);
  });
  expect(await send(phone, picture)).toBe(204);
});

it("keeps nothing of what is taken back while it is being sent", async () => {
  const phone = new Phone();
  const picture = id();
  const letGo = await holding(phone, "put");
  await runInDurableObject(shelfOf(phone), async (shelf) => {
    const sent = shelf.put(picture, sealed().buffer as ArrayBuffer);
    await Promise.resolve();
    await shelf.takeBack("somewhere", [picture]);
    letGo();
    await sent;
  });
  expect([await kept(phone), await rows(phone)]).toEqual([[], []]);
});

it("says yes to both who leave at once", async () => {
  const { host, guest, view, picture } = await shown();
  expect(
    await runInDurableObject(exports.SharedSpace.getByName(view), (space) =>
      Promise.all([space.leave(host.person), space.leave(guest.person)]),
    ),
  ).toEqual([true, true]);
  expect(await see(guest, view, picture)).toBe(404);
  for (const method of ["GET", "DELETE", "PUT"] as const)
    expect(await code(await host.call(method, `/v1/spaces/${view}/pictures/${picture}`))).toEqual([
      404,
      "notFound",
    ]);
});

it("lends a picture again, and to the other's name once it was taken back", async () => {
  const { host, guest, space } = await pair();
  const picture = id();
  for (const phone of [host, guest]) await send(phone, picture);
  for (let turn = 0; turn < 2; turn++) expect(await status(lend(host, space, picture))).toBe(204);
  expect(await status(take(host, space, picture))).toBe(204);
  expect(await status(lend(guest, space, picture))).toBe(204);
  expect(await see(host, space, picture)).toBe("a picture");
});

it("wakes for the first of what nobody was shown, whatever comes after it", async () => {
  const phone = new Phone();
  const now = Date.now();
  await send(phone, id());
  vi.setSystemTime(now + 12 * 60 * 60 * 1000);
  await send(phone, id());
  const next = async () =>
    ((await runInDurableObject(shelfOf(phone), (_, state) => state.storage.getAlarm())) ??
      Infinity) - now;
  expect(await next()).toBeLessThanOrEqual(DAY + 60_000);
  // Woken before that, it sleeps until then, and not for less.
  await runDurableObjectAlarm(shelfOf(phone));
  expect(await next()).toBeGreaterThan(DAY - 60_000);
  expect(await next()).toBeLessThanOrEqual(DAY + 60_000);
});

it("gives back what was being lent when the answer got lost", async () => {
  for (const end of ["take", "leave"] as const) {
    const { host, view } = await pair();
    const picture = id();
    await send(host, picture);
    vi.spyOn(console, "error").mockReturnValue();
    // The shelf lent it, and the space never heard.
    await runInDurableObject(shelfOf(host), (shelf) => {
      const real = shelf.lend.bind(shelf);
      vi.spyOn(Object.getPrototypeOf(shelf) as typeof shelf, "lend").mockImplementationOnce(
        (...all) => {
          real(...all);
          throw new Error("made up");
        },
      );
    });
    expect(await status(lend(host, view, picture))).toBe(500);
    expect(await see(host, view, picture)).toBe(404);
    expect(
      await status(
        end === "take" ? take(host, view, picture) : host.call("DELETE", `/v1/spaces/${view}`),
      ),
    ).toBe(204);
    expect([await kept(host), await rows(host)]).toEqual([[], []]);
  }
});

it("does what was asked last when a picture is lent and taken back at once", async () => {
  const { host, guest, view } = await pair();
  for (let turn = 0; turn < 10; turn++) {
    const picture = id();
    await send(host, picture);
    await runInDurableObject(exports.SharedSpace.getByName(view), async (space) => {
      const answers = await Promise.all([
        space.lend(host.person, picture),
        space.takeBack(host.person, picture),
      ]);
      expect(answers).toEqual(["lent", "done"]);
    });
    expect(await see(guest, view, picture)).toBe(404);
  }
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it("leaves nothing of a picture whose first sending arrives late", async () => {
  const { host, view } = await pair();
  const picture = id();
  let arrive = () => {};
  const late = new Promise<void>((done) => (arrive = done));
  await atR2(host, "put", async (go) => {
    await late;
    return go();
  });
  const line = await lineOf(host);
  const first = send(host, picture);
  await line(1);
  const again = send(host, picture).then(async (sent) => [
    sent,
    await status(lend(host, view, picture)),
    await status(take(host, view, picture)),
  ]);
  await line(2);
  arrive();
  expect([await first, ...(await again)]).toEqual([204, 204, 204, 204]);
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it("lends no picture before R2 has it", async () => {
  const { host, view } = await pair();
  const picture = id();
  vi.spyOn(console, "error").mockReturnValue();
  await atR2(host, "put");
  expect(await send(host, picture)).toBe(500);
  expect(await code(await lend(host, view, picture))).toEqual([409, "noPicture"]);
  expect(await send(host, picture)).toBe(204);
  expect(await status(lend(host, view, picture))).toBe(204);
});

it("deletes more than R2 takes at once", async () => {
  const phone = new Phone();
  const last = id();
  await send(phone, last);
  const asked = await runInDurableObject(shelfOf(phone), (shelf, state) => {
    for (let made = 0; made < 1999; made++)
      state.storage.sql.exec("INSERT INTO picture VALUES (?, 1, 0, 'here')", `0${made}`);
    return vi.spyOn((shelf as unknown as { env: Env }).env.PICTURES, "delete");
  });
  vi.setSystemTime(Date.now() + 25 * 60 * 60 * 1000);
  await runDurableObjectAlarm(shelfOf(phone));
  expect([await kept(phone), await rows(phone)]).toEqual([[], []]);
  expect(asked.mock.calls.map(([places]) => places.length)).toEqual([1000, 1000]);
});

it("gives back a picture that two spaces had while one of them ends", async () => {
  const host = new Phone();
  const [first, second, both, one] = [await pair(host), await pair(host), id(), id()];
  for (const picture of [both, one]) await send(host, picture);
  for (const { view } of [first, second]) await lend(host, view, both);
  await lend(host, first.view, one);
  await Promise.all([
    host.call("DELETE", `/v1/spaces/${first.view}`),
    lend(host, first.view, both),
  ]);
  expect(await see(second.guest, second.view, both)).toBe("a picture");
  await host.call("DELETE", `/v1/spaces/${second.view}`);
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it("takes one of two pictures that are lent under the same id at once", async () => {
  const { host, guest, space } = await pair();
  const picture = id();
  for (const phone of [host, guest]) await send(phone, picture);
  const answers = await Promise.all(
    [host, guest].map((phone) => status(lend(phone, space, picture))),
  );
  expect(answers.toSorted((a, b) => a - b)).toEqual([204, 409]);
});

it.each(["view", "space"] as const)("lets both leave a %s at once", async (which) => {
  const two = await pair();
  const { host, guest } = two;
  const [space, picture] = [two[which], id()];
  await send(host, picture);
  await lend(host, space, picture);
  const answers = await Promise.all([
    status(host.call("DELETE", `/v1/spaces/${space}`)),
    status(guest.call("DELETE", `/v1/spaces/${space}`)),
    status(take(host, space, picture)),
  ]);
  expect(answers.slice(0, 2).every((one) => one === 204 || one === 404)).toBe(true);
  expect([204, 404, 410]).toContain(answers[2]);
  // Over is over: nobody makes it again under its id.
  if (which === "view")
    expect(
      await status(
        host.call("POST", "/v1/spaces", { id: space, like: two.space, isViewing: true }),
      ),
    ).toBe(409);
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it("keeps a picture that is sent again for another day", async () => {
  const { host, view } = await pair();
  const picture = id();
  await send(host, picture);
  const now = Date.now();
  vi.setSystemTime(now + 23 * 60 * 60 * 1000);
  expect(await send(host, picture)).toBe(204);
  vi.setSystemTime(now + 25 * 60 * 60 * 1000);
  await runDurableObjectAlarm(shelfOf(host));
  expect(await status(lend(host, view, picture))).toBe(204);
});

it("keeps nothing that is lent while the space ends", async () => {
  const { host, guest, view } = await pair();
  const pictures = Array.from({ length: 6 }, id);
  for (const picture of pictures) await send(host, picture);
  const [end, ...lent] = await Promise.all([
    status(guest.call("DELETE", `/v1/spaces/${view}`)),
    ...pictures.map((picture) => status(lend(host, view, picture))),
  ]);
  expect(end).toBe(204);
  expect(lent.every((one) => one === 204 || one === 404)).toBe(true);
  // What was refused before it was lent is no one's, and goes after a day.
  vi.setSystemTime(Date.now() + 25 * 60 * 60 * 1000);
  await runDurableObjectAlarm(shelfOf(host));
  expect([await kept(host), await rows(host)]).toEqual([[], []]);
});

it("asks for a pause after 300 requests in a minute, of one person alone", async () => {
  const { host, guest, view, picture } = await shown();
  // The count starts again with each minute of the clock, so all are asked in one.
  const left = 60_000 - (Date.now() % 60_000);
  if (left < 10_000) await new Promise((done) => setTimeout(done, left));
  const answers: number[] = [];
  for (let asked = 0; asked < 301; asked++)
    answers.push(await status(guest.call("GET", `/v1/spaces/${view}/pictures/${picture}`)));
  expect(new Set(answers.slice(0, 300))).toEqual(new Set([200]));
  const answer = await guest.call("GET", `/v1/spaces/${view}/pictures/${picture}`);
  expect([...(await code(answer)), answer.headers.get("retry-after")]).toEqual([
    429,
    "tooMany",
    "60",
  ]);
  for (const act of [lend, take])
    expect(await code(await act(guest, view, picture))).toEqual([429, "tooMany"]);
  expect(await send(guest, id())).toBe(429);
  expect(await see(host, view, picture)).toBe("a picture");
});

it("needs a sign-in for every step", async () => {
  const [own, there] = [`/v1/pictures/${id()}`, `/v1/spaces/${id()}/pictures/${id()}`];
  for (const [method, path] of [
    ["PUT", own],
    ["PUT", there],
    ["GET", there],
    ["DELETE", there],
  ] as const)
    expect(await status(new Phone().call(method, path, undefined, "made up"))).toBe(401);
  for (const [method, path] of [
    ["PUT", there],
    ["GET", there],
    ["DELETE", there],
  ] as const)
    expect(await status(new Phone().call(method, path))).toBe(404);
});
