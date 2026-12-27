import { expect, it, vi } from "vitest";
import { Phone } from "./phone";

// Apart from the other tests of the talk, since Claude's library keeps the console it first sees.
it("logs none of the words when what Claude sends can't be read", async () => {
  const lines: unknown[] = [];
  for (const level of ["log", "info", "warn", "error", "debug"] as const)
    vi.spyOn(console, level).mockImplementation((...line) => void lines.push(...line));
  const response = await new Phone().call("POST", "/v1/talks", {
    timeZone: "Asia/Tokyo",
    language: "ja",
    about: "x",
    things: [],
    earlier: [],
    said: "返事:文字化け",
  });
  await expect(response.text()).rejects.toThrow();
  expect(lines).toEqual(['{"event":"talk_broke","error":"Error"}']);
});
