import { describe, expect, it } from "vitest";
import { PocketLooks } from "../src/contract";
import { claudeSaw, Phone } from "./phone";

const choose = (phone: Phone, names: string[]) =>
  phone.call("POST", "/v1/pocket-looks", { timeZone: "Asia/Tokyo", names });

describe("choosing how pockets look", () => {
  it("gives one for each name, in their order, also where Claude left one out", async () => {
    const response = await choose(new Phone(), ["inn/blue", "ほげ", "tent/green"]);
    expect(response.status).toBe(200);
    expect(PocketLooks.parse(await response.json()).looks).toEqual([
      { icon: "inn", color: "blue" },
      { icon: "star", color: "blue" },
      { icon: "tent", color: "green" },
    ]);
  });

  it("gives none that the iPhone has no picture of", async () => {
    const response = await choose(new Phone(), ["rocket/blue"]);
    expect(response.status).toBe(500);
  });

  it("tells Claude the names and what each icon goes with", async () => {
    const name = `週末の${crypto.randomUUID()}`;
    await choose(new Phone(), [name]);
    const [asked] = await claudeSaw(name);
    expect(asked?.body).toContain("inn: 宿、ホテル");
  });

  it("refuses to be asked about nothing, or by nobody", async () => {
    expect((await choose(new Phone(), [])).status).toBe(400);
    expect((await new Phone().call("POST", "/v1/pocket-looks", {}, "x")).status).toBe(401);
  });
});
