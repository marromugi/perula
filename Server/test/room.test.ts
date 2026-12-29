import { runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";
import { Phone } from "./phone";

const id = () => crypto.randomUUID().replaceAll("-", "");
const status = async (response: Promise<Response>) => (await response).status;

/** The space where the two leave word for each other. */
async function connect(host: Phone, guest: Phone): Promise<string> {
  const [meeting, space, note] = [id(), id(), btoa("sealed")];
  await host.call("POST", "/v1/meetings", { id: meeting, note });
  await guest.call("PUT", `/v1/meetings/${meeting}/guest`, { note });
  await host.call("PUT", `/v1/meetings/${meeting}/opening`, { note });
  expect(await status(host.call("PUT", `/v1/meetings/${meeting}/space`, { space }))).toBe(204);
  return space;
}
const say = (phone: Phone, room: string, words: string, entry = id()) =>
  status(
    phone.call("POST", `/v1/rooms/${room}/entries`, {
      entries: [{ id: entry, sealed: btoa(words) }],
    }),
  );
const make = (phone: Phone, room: string) => status(phone.call("PUT", `/v1/rooms/${room}`));
const invite = (phone: Phone, room: string, space: string, seesAll = false) =>
  status(phone.call("PUT", `/v1/rooms/${room}/guests/${space}`, { seesAll }));
const come = (phone: Phone, room: string) => status(phone.call("PUT", `/v1/rooms/${room}/me`));
const leave = (phone: Phone, room: string) => status(phone.call("DELETE", `/v1/rooms/${room}/me`));
async function read(phone: Phone, room: string, after = 0) {
  const response = await phone.call("GET", `/v1/rooms/${room}/entries?after=${after}`);
  if (response.status !== 200) return response.status;
  const { entries, people } = (await response.json()) as {
    entries: { by: number; sealed: string }[];
    people: { state: string; isMe: boolean }[];
  };
  return {
    said: entries.map(({ by, sealed }) => `${by} ${atob(sealed)}`),
    people: people.map(({ state, isMe }) => (isMe ? `${state}, me` : state)),
  };
}

it("carries a talk among three people, and says who said what", async () => {
  const [host, second, third, room] = [new Phone(), new Phone(), new Phone(), id()];
  const [toSecond, toThird] = [await connect(host, second), await connect(host, third)];
  expect(await make(host, room)).toBe(204);
  expect(await invite(host, room, toSecond)).toBe(204);
  expect(await invite(host, room, toThird)).toBe(204);
  expect(await come(second, room)).toBe(204);
  expect(await come(third, room)).toBe(204);
  await say(host, room, "a");
  await say(second, room, "b");
  await say(third, room, "c");
  expect(await read(third, room)).toEqual({
    said: ["0 a", "1 b", "2 c"],
    people: ["here", "here", "here, me"],
  });
  expect(await read(host, room, 2)).toMatchObject({ said: ["2 c"] });
});

it("shows a guest what is said from when they come, unless the host shows it all", async () => {
  const [host, second, third, room] = [new Phone(), new Phone(), new Phone(), id()];
  const [toSecond, toThird] = [await connect(host, second), await connect(host, third)];
  await make(host, room);
  await say(host, room, "before");
  await invite(host, room, toSecond);
  await invite(host, room, toThird, true);
  await say(host, room, "between");
  expect(await read(second, room)).toBe(404);
  await come(second, room);
  await come(third, room);
  await say(host, room, "after");
  await come(second, room);
  expect(await read(second, room)).toMatchObject({ said: ["0 after"] });
  expect(await read(third, room)).toMatchObject({ said: ["0 before", "0 between", "0 after"] });
});

it("lets nobody show what someone else said before", async () => {
  const [host, second, third, room] = [new Phone(), new Phone(), new Phone(), id()];
  const [toSecond, toThird] = [await connect(host, second), await connect(host, third)];
  await make(host, room);
  await invite(host, room, toSecond);
  await come(second, room);
  await say(second, room, "mine");
  expect(await invite(host, room, toThird, true)).toBe(403);
  expect(await invite(host, room, toThird)).toBe(204);
});

it("lets in only those who were invited by someone who is there", async () => {
  const [host, second, stranger, room] = [new Phone(), new Phone(), new Phone(), id()];
  const [toSecond, toStranger] = [await connect(host, second), await connect(second, stranger)];
  await make(host, room);
  expect(await make(stranger, room)).toBe(409);
  expect(await come(stranger, room)).toBe(404);
  expect(await read(stranger, room)).toBe(404);
  expect(await say(stranger, room, "x")).toBe(404);
  await invite(host, room, toSecond);
  expect(await say(second, room, "not yet")).toBe(404);
  expect(await invite(second, room, toStranger)).toBe(404);
  // Not a space of the host's.
  expect(await invite(host, room, toStranger)).toBe(404);
  await come(second, room);
  expect(await invite(second, room, toStranger)).toBe(204);
});

it("tells those who left nothing more, until they are invited again", async () => {
  const [host, second, room] = [new Phone(), new Phone(), id()];
  const space = await connect(host, second);
  await make(host, room);
  await invite(host, room, space);
  await come(second, room);
  await say(second, room, "a");
  expect(await leave(second, room)).toBe(204);
  await say(host, room, "b");
  expect(await read(second, room)).toBe(404);
  expect(await come(second, room)).toBe(404);
  expect(await read(host, room)).toEqual({ said: ["1 a", "0 b"], people: ["here, me", "left"] });
  await invite(host, room, space);
  await come(second, room);
  await say(host, room, "c");
  expect(await read(second, room)).toMatchObject({ said: ["0 c"] });
});

it("keeps nothing once nobody is in it", async () => {
  const [host, second, room] = [new Phone(), new Phone(), id()];
  await make(host, room);
  await invite(host, room, await connect(host, second));
  await say(host, room, "a");
  await leave(host, room);
  expect(await come(second, room)).toBe(404);
  const left = await runInDurableObject(exports.Room.getByName(room), (_, state) => [
    ...state.storage.kv.list(),
  ]);
  expect(left).toEqual([]);
});

it("takes the same words once", async () => {
  const [host, room, entry] = [new Phone(), id(), id()];
  await make(host, room);
  await make(host, room);
  await say(host, room, "a", entry);
  expect(await say(host, room, "a", entry)).toBe(204);
  expect(await read(host, room)).toMatchObject({ said: ["0 a"] });
});
