import { runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { afterEach, expect, it, vi } from "vitest";
import { safeAsKv } from "../src/agent/safe";
import { agentAt, doorOf } from "../src/agent/way-in";
import { APP, ask, connect, freshId, go, HOME, json, secretIn, Shower } from "./agent";
import { withinOneMinute } from "./minute";

const MINUTE = 60_000;
const later = (ms: number) => vi.useFakeTimers({ toFake: ["Date"], now: Date.now() + ms });
afterEach(() => void vi.useRealTimers());

const place = (secret: string) => exports.AgentDoor.getByName(doorOf(secret));
const keptIn = (of: DurableObjectStub) =>
  runInDurableObject(of, (_, state) => [...state.storage.kv.list()].length);
const hasSpace = async (shower: Shower) =>
  (await shower.phone.call("GET", `/v1/spaces/${shower.space}/entries`)).status === 200;
const look = async (secret: string) => (await go(`/authorize/door/${doorOf(secret)}`)).status;
const see = async (shower: Shower, secret: string) =>
  (await shower.phone.call("GET", `/v1/agents/${doorOf(secret)}`)).status;

/** A page as its browser holds it. */
async function open() {
  const page = await ask({});
  const cookie = (page.headers.get("set-cookie") ?? "").split(";")[0] ?? "";
  const text = await page.text();
  const secret = /name="secret" value="([^"]+)"/.exec(text)?.[1] ?? "";
  const handle = /name="handle" value="([^"]+)"/.exec(text)?.[1] ?? "";
  const send = (more: Record<string, string> = {}, jar = cookie) =>
    go("/authorize", {
      method: "POST",
      headers: { cookie: jar, origin: HOME, "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ handle, secret, ...more }),
    });
  return { secret, send };
}
const answerOf = (response: Response) =>
  new URL(response.headers.get("location") ?? "x:").searchParams;

it("is open for ten minutes, and then keeps nothing", async () => {
  const shower = new Shower();
  const secret = await secretIn(await ask({}));
  later(9 * MINUTE);
  expect([await see(shower, secret), await look(secret)]).toEqual([200, 202]);
  later(2 * MINUTE);
  expect([await see(shower, secret), await look(secret), await shower.letIn(secret, true)]).toEqual(
    [404, 404, 404],
  );
  expect(await hasSpace(shower)).toBe(false);
  expect(await runDurableObjectAlarm(place(secret))).toBe(true);
  expect(await keptIn(place(secret))).toBe(0);
});

it("lets go of the space of a yes that no page went on with", async () => {
  const shower = new Shower();
  const { secret } = await open();
  await shower.letIn(secret, true);
  expect(await hasSpace(shower)).toBe(true);
  await runDurableObjectAlarm(place(secret));
  expect(await hasSpace(shower)).toBe(false);
});

it("keeps the space of an agent that came in when the door goes", async () => {
  const shower = new Shower();
  const agent = await connect(shower);
  expect(await shower.letIn(agent.secret, true)).toBe(204);
  // The yes stays for a while, without what was sealed in it.
  expect(
    await runInDurableObject(place(agent.secret), (_, state) => state.storage.kv.get("door")),
  ).toMatchObject({ step: "done", letIn: { note: "" } });
  await runDurableObjectAlarm(place(agent.secret));
  expect(await keptIn(place(agent.secret))).toBe(0);
  expect((await agent.raw("tools/list")).status).toBe(200);
});

it("takes a yes sent again after the page went on, and doesn't bring back what was ended", async () => {
  const shower = new Shower();
  const agent = await connect(shower);
  expect(await shower.letIn(agent.secret, true)).toBe(204);
  expect((await agent.raw("tools/list")).status).toBe(200);
  await shower.phone.call("DELETE", `/v1/spaces/${shower.space}`);
  expect(await shower.letIn(agent.secret, true)).toBe(204);
  expect(await hasSpace(shower)).toBe(false);
});

it("stays with the first yes", async () => {
  const door = place(await secretIn(await ask({})));
  const yes = { person: "a", space: freshId(), note: "n", canWrite: false };
  expect(await door.claim(yes)).toBe("new");
  // Not ready before its space is there.
  expect([await door.take(), await door.look()]).toEqual([undefined, "waiting"]);
  expect(await door.claim({ ...yes, person: "b" })).toBe("refused");
  expect(await door.claim({ ...yes, space: freshId() })).toBe("refused");
  expect(await door.claim(yes)).toBe("new");
  expect(await door.ready()).toBe(true);
  // Until the page goes on, the last word on what it may do holds.
  expect(await door.claim({ ...yes, canWrite: true })).toBe("again");
  expect(await door.claim(yes)).toBe("again");
  expect(await door.look()).toBe("ready");
  expect(await door.take()).toEqual(yes);
  expect([await door.take(), await door.look()]).toEqual(["taken", "waiting"]);
  await door.done();
  expect([await door.take(), await door.look()]).toEqual(["taken", "over"]);
  expect(await door.claim(yes)).toBe("again");
  expect(await door.claim({ ...yes, canWrite: true })).toBe("refused");

  // Stopped between the claim and the space.
  const stopped = place(await secretIn(await ask({})));
  await stopped.claim(yes);
  await stopped.close();
  expect(await stopped.ready()).toBe(false);

  const secret = await secretIn(await ask({}));
  const twice = new Shower();
  const same = await secretIn(await ask({}));
  expect(await Promise.all([twice.letIn(same, true), twice.letIn(same, true)])).toEqual([204, 204]);
  expect(await hasSpace(twice)).toBe(true);

  const showers = [new Shower(), new Shower()];
  const answers = await Promise.all(showers.map((shower) => shower.letIn(secret, true)));
  expect(answers.toSorted((a, b) => a - b)).toEqual([204, 404]);
  expect(await Promise.all(showers.map(hasSpace))).toEqual(answers.map((status) => status === 204));
});

it("answers no, and leaves no space, when the page was stopped while the yes came", async () => {
  const shower = new Shower();
  const secret = await secretIn(await ask({}));
  const spaceAt = exports.SharedSpace.getByName.bind(exports.SharedSpace);
  const stopping = vi.spyOn(exports.SharedSpace, "getByName").mockImplementation((name) => {
    const space = spaceAt(name);
    const found = async (...args: Parameters<typeof space.found>) => {
      const isFound = await space.found(...args);
      await place(secret).close();
      return isFound;
    };
    return { found, leave: (person: string) => space.leave(person) } as unknown as typeof space;
  });
  expect(await shower.letIn(secret, true)).toBe(404);
  stopping.mockRestore();
  expect(await hasSpace(shower)).toBe(false);
});

it("leaves nothing half done when more comes while the page goes on", async () => {
  const peopleOf = exports.SharedSpace.getByName.bind(exports.SharedSpace);
  /** Holds the page's first request where it asks who is in the space, and does something else meanwhile. */
  const during = async (
    page: Awaited<ReturnType<typeof open>>,
    what: () => Promise<unknown>,
    jar?: string,
  ) => {
    const asking = vi.spyOn(exports.SharedSpace, "getByName").mockImplementationOnce(
      (name) =>
        ({
          people: async (person: string) => {
            asking.mockRestore();
            await what();
            return peopleOf(name).people(person);
          },
        }) as unknown as ReturnType<typeof peopleOf>,
    );
    return page.send({}, jar);
  };
  // The page again: the first goes on.
  const [twice, page] = [new Shower(), await open()];
  await twice.letIn(page.secret, true);
  let second: Response | undefined;
  const first = await during(page, async () => {
    second = await page.send();
    expect(await look(page.secret)).toBe(202);
    expect(await twice.letIn(page.secret, false)).toBe(404);
  });
  expect([answerOf(first).get("code") !== null, second?.status, await hasSpace(twice)]).toEqual([
    true,
    400,
    true,
  ]);

  // Stopped: nobody comes in, and nothing stays.
  const [stopped, other] = [new Shower(), await open()];
  await stopped.letIn(other.secret, true);
  expect((await during(other, () => other.send({ decision: "deny" }))).status).not.toBe(200);
  expect([
    await hasSpace(stopped),
    await keptIn(exports.AgentSafe.getByName(doorOf(other.secret))),
  ]).toEqual([false, 0]);

  // Another browser holds nobody up, and a failure on the way gives the yes back.
  const [patient, mine] = [new Shower(), await open()];
  await patient.letIn(mine.secret, true);
  expect(
    (
      await during(
        mine,
        async () => {
          expect(await look(mine.secret)).toBe(202);
        },
        "",
      )
    ).status,
  ).toBe(400);
  expect((await during(mine, () => Promise.reject(new Error("made up")))).status).toBe(500);
  expect(await look(mine.secret)).toBe(204);
  expect(answerOf(await mine.send()).get("code")).not.toBeNull();
});

it("never says less was allowed than the token got", async () => {
  for (const pause of [0, 1, 2, 3, 4, 6, 8, 10]) {
    const shower = new Shower();
    const page = await open();
    await shower.letIn(page.secret, true);
    const going = page.send();
    await new Promise((resolve) => void setTimeout(resolve, pause));
    const isTaken = (await shower.letIn(page.secret, false)) === 204;
    const { scope } = await runInDurableObject(
      exports.AgentSafe.getByName(doorOf(page.secret)),
      async (_, state) => {
        await going;
        return JSON.parse(
          [...state.storage.kv.list<{ text: string }>({ prefix: "grant:" })][0]?.[1].text ?? "{}",
        ) as { scope: string[] };
      },
    );
    expect(scope).toEqual(isTaken ? ["read"] : ["read", "write"]);
  }
});

it("refuses a space that is somebody else's, and takes the next one", async () => {
  const [owner, other] = [new Shower(), new Shower()];
  await connect(owner);
  const secret = await secretIn(await ask({}));
  Object.assign(other, { space: owner.space });
  expect(await other.letIn(secret, true)).toBe(409);
  expect(await look(secret)).toBe(202);
  Object.assign(other, { space: freshId() });
  expect(await other.letIn(secret, true)).toBe(204);
});

it("can be stopped on the page, before and after the yes, by nobody else", async () => {
  for (const isAfterYes of [false, true]) {
    const shower = new Shower();
    const page = await open();
    if (isAfterYes) await shower.letIn(page.secret, true);
    expect((await page.send({ decision: "deny" }, "")).status).toBe(400);
    expect(await look(page.secret)).toBe(isAfterYes ? 204 : 202);
    const answer = answerOf(await page.send({ decision: "deny" }));
    expect([answer.get("error"), answer.get("code")]).toEqual(["access_denied", null]);
    expect(await hasSpace(shower)).toBe(false);
    expect(await shower.letIn(page.secret, true)).toBe(404);
  }
  expect(answerOf(await (await open()).send()).get("error")).toBe("access_denied");
  // Ended on the iPhone before the page went on.
  const [shower, page] = [new Shower(), await open()];
  await shower.letIn(page.secret, true);
  await shower.phone.call("DELETE", `/v1/spaces/${shower.space}`);
  expect(answerOf(await page.send()).get("error")).toBe("access_denied");
  expect(await keptIn(exports.AgentSafe.getByName(doorOf(page.secret)))).toBe(0);
});

it("gives up on a yes it can't read", async () => {
  const shower = new Shower();
  const page = await open();
  await shower.phone.call("PUT", `/v1/agents/${doorOf(page.secret)}`, {
    space: shower.space,
    note: "AAAA",
    canWrite: true,
  });
  const answer = await page.send();
  expect([answer.status, await answer.text()]).toEqual([
    400,
    expect.stringContaining("couldn't be read"),
  ]);
  expect(await hasSpace(shower)).toBe(false);
});

it("shows the end of a long address, and a name on one plain line", async () => {
  const redirect = `https://claude.ai.${"a".repeat(60)}.${"b".repeat(60)}.elsewhere.example.net/`;
  const page = await ask({ client_id: "https://agent.example.com/hiding", redirect_uri: redirect });
  const text = await page.clone().text();
  expect(text).not.toContain("\u202e");
  const caller = await json(
    await new Shower().phone.call("GET", `/v1/agents/${doorOf(await secretIn(page))}`),
  );
  expect(caller).toMatchObject({
    name: expect.stringMatching(/^Cl aude x{52}$/) as unknown,
    host: expect.stringMatching(/^….*\.elsewhere\.example\.net$/) as unknown,
  });
  expect(String(caller.host)).toHaveLength(120);
  const nameless = await ask({
    client_id: "https://agent.example.com/nameless",
    redirect_uri: "https://agent.example.com/back",
  });
  expect(
    await json(
      await new Shower().phone.call("GET", `/v1/agents/${doorOf(await secretIn(nameless))}`),
    ),
  ).toMatchObject({ name: "agent.example.com" });
});

it("asks who the person is", async () => {
  const secret = await secretIn(await ask({}));
  expect((await go(`/v1/agents/${doorOf(secret)}`)).status).toBe(401);
  expect((await go(`/v1/agents/${doorOf(secret)}`, { method: "PUT" })).status).toBe(401);
  const { phone, space } = new Shower();
  expect(
    (
      await phone.call("PUT", `/v1/agents/${doorOf(secret)}`, {
        space: "x",
        note: "n",
        canWrite: true,
      })
    ).status,
  ).toBe(400);
  expect(
    (
      await phone.call("PUT", `/v1/agents/${doorOf(secret)}`, {
        space,
        note: "n".repeat(1001),
        canWrite: true,
      })
    ).status,
  ).toBe(400);
});

it("tells the person to begin again when the time is over, in the language of the page", async () => {
  for (const [language, words] of [
    ["ja-JP", "もう一度、つなぐ所から"],
    ["en", "Start connecting again"],
  ] as const) {
    const page = await go(
      `/authorize?${new URLSearchParams({ response_type: "code", client_id: APP, redirect_uri: "http://localhost:1/callback", scope: "read", resource: `${HOME}/mcp`, code_challenge_method: "S256", code_challenge: "a".repeat(43) }).toString()}`,
      { headers: { "accept-language": language } },
    );
    expect(await page.text()).toContain(words);
    expect(
      await (
        await go("/authorize", { method: "POST", headers: { "accept-language": language } })
      ).text(),
    ).toContain(words);
  }
});

it("goes on by itself once the yes is there, and ends with the time", async () => {
  const script = /<script>(.*)<\/script>/s.exec(await (await ask({})).text())?.[1] ?? "";
  const run = async (statuses: number[]) => {
    const main = { innerHTML: "" };
    const form = { submit: vi.fn() };
    const asked: string[] = [];
    const answers = [...statuses];
    const fetched = (path: string) => {
      asked.push(path);
      return Promise.resolve({ status: answers.shift() });
    };
    // eslint-disable-next-line no-new-func, typescript/no-implied-eval, typescript/no-unsafe-call -- the page's own script, as a browser would run it
    new Function("document", "fetch", "setTimeout", script)(
      { querySelector: (what: string) => (what === "form" ? form : main) },
      fetched,
      (next: () => void) => void Promise.resolve().then(next),
    );
    await vi.waitUntil(() => form.submit.mock.calls.length > 0 || main.innerHTML !== "");
    return { asked: asked.length, went: form.submit.mock.calls.length, said: main.innerHTML };
  };
  expect(await run([202, 202, 204])).toEqual({ asked: 3, went: 1, said: "" });
  expect(await run([202, 404])).toEqual({
    asked: 2,
    went: 0,
    said: expect.stringContaining("Start connecting again") as unknown,
  });
  expect(await run(Array.from({ length: 401 }, () => 202))).toMatchObject({
    asked: 401,
    went: 0,
    said: expect.stringContaining("Start connecting again") as unknown,
  });
});

it("limits each address and each agent by itself", async () => {
  await withinOneMinute();
  const from = (address: string, path: string, times: number) =>
    Promise.all(
      Array.from(
        { length: times },
        async () => (await go(path, { headers: { "cf-connecting-ip": address } })).status,
      ),
    );
  const isTooMany = (status: number) => status === 429;
  expect((await from("192.0.2.1", "/authorize/door/" + "0".repeat(32), 121)).some(isTooMany)).toBe(
    true,
  );
  expect((await from("192.0.2.1", "/oauth/token", 1)).some(isTooMany)).toBe(true);
  expect((await from("192.0.2.2", "/authorize/door/" + "0".repeat(32), 1)).some(isTooMany)).toBe(
    false,
  );
  expect((await from("192.0.2.4", "/mcp", 200)).some(isTooMany)).toBe(false);
  expect((await from("192.0.2.3", "/mcp/x", 601)).filter(isTooMany).length).toBeGreaterThan(0);
  expect((await from("192.0.2.3", "/openapi.json", 1)).some(isTooMany)).toBe(false);
  const [busy, calm] = [await connect(new Shower()), await connect(new Shower())];
  expect(
    (
      await Promise.all(
        Array.from({ length: 61 }, async () => (await busy.raw("tools/list")).status),
      )
    ).some(isTooMany),
  ).toBe(true);
  expect((await calm.raw("tools/list")).status).toBe(200);
});

it("keeps an agent's pass only as long as it lasts, all in one place", async () => {
  const safes = exports.AgentSafe;
  const kv = safeAsKv(safes);
  const [agent, grant, token] = [freshId(), "grant", "token"];
  await kv.put(`${grant}:${agent}:g`, "1", { expirationTtl: 600 });
  await kv.put(`${token}:${agent}:g:a`, '{"a":1}', {
    expiration: Math.floor(Date.now() / 1000) + 60,
  });
  expect(await kv.get(`${token}:${agent}:g:a`, { type: "json" })).toEqual({ a: 1 });
  expect((await kv.list({ prefix: `${token}:${agent}:g:` })).keys).toEqual([
    { name: `${token}:${agent}:g:a` },
  ]);
  expect(await keptIn(safes.getByName(agent))).toBe(2);
  const wakes = () =>
    runInDurableObject(safes.getByName(agent), (_, state) => state.storage.getAlarm());
  expect(((await wakes()) ?? 0) - Date.now()).toBeLessThan(61_000);
  later(61_000);
  expect(await kv.get(`${token}:${agent}:g:a`)).toBeNull();
  expect((await kv.list({ prefix: `${token}:${agent}:g:` })).keys).toEqual([]);
  await runDurableObjectAlarm(safes.getByName(agent));
  expect(await keptIn(safes.getByName(agent))).toBe(1);
  expect(((await wakes()) ?? 0) - Date.now()).toBeGreaterThan(400_000);
  await kv.delete(`${grant}:${agent}:g`);
  expect(await keptIn(safes.getByName(agent))).toBe(0);
});

it("lets the agent write in the space it came in by", async () => {
  const shower = new Shower();
  const { secret } = await connect(shower);
  const entries = [{ id: freshId(), sealed: btoa("sealed") }];
  expect(
    await exports.SharedSpace.getByName(shower.space).put(agentAt(doorOf(secret)), entries),
  ).toBe("put");
});
