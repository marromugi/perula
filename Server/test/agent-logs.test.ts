import { expect, it, vi } from "vitest";
import { exports } from "cloudflare:workers";
import { ask, connect, Shower } from "./agent";

// Before anything else is read, as src/ sets one of these itself.
const lines = vi.hoisted(() => {
  const heard: string[] = [];
  for (const level of ["log", "info", "warn", "error", "debug"] as const)
    console[level] = (...line: unknown[]) => void heard.push(line.map(String).join(" "));
  return heard;
});

it("logs that somebody was refused and why, and nothing of who or what", async () => {
  const shower = new Shower();
  const agent = await connect(shower);
  await shower.show("夏の旅行", [{ name: "宿" }]);
  await agent.use("add", { project: "夏の旅行", things: [{ name: "やまの宿", kind: "宿" }] });
  expect(lines).toEqual([]);
  await ask({ client_id: "https://nobody.example.org/private/path" });
  await shower.phone.call("DELETE", `/v1/spaces/${shower.space}`);
  await agent.raw("tools/list");
  vi.spyOn(exports.AgentDoor, "getByName").mockImplementation(() => {
    throw new TypeError("夏の旅行");
  });
  expect(
    (await exports.default.fetch("https://perula.test/authorize/door/" + "0".repeat(32))).status,
  ).toBe(500);
  expect(lines).toEqual([
    '{"event":"agent_refused","status":400,"code":"app_not_described"}',
    '{"event":"agent_refused","status":401,"code":"invalid_token"}',
    '{"event":"request_failed","path":"/authorize","error":"TypeError"}',
  ]);
});
