import { expect, it } from "vitest";
import { claudeSaw } from "./phone";

const toClaude = (body: string): Promise<Response> =>
  fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": "test-key" },
    body,
  });
const saying = (words: string): string =>
  JSON.stringify({ model: "m", messages: [{ role: "user", content: words }] });

it("shows what Claude got whole after a request that was cut on its way", async () => {
  const [cut, whole] = [crypto.randomUUID(), crypto.randomUUID()];
  const refused = await toClaude(saying(cut).slice(0, -3));
  await refused.text();
  const answered = await toClaude(saying(whole));
  await answered.text();

  expect([refused.ok, answered.ok]).toEqual([false, true]);
  expect(await claudeSaw(whole)).toEqual([{ model: "m", body: saying(whole) }]);
  await expect(claudeSaw(cut)).rejects.toThrow(SyntaxError);
});
