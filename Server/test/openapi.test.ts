import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";

it("is written in openapi.json as the server serves it", async () => {
  const served = await exports.default.fetch("https://perula.test/openapi.json");
  await expect(`${JSON.stringify(await served.json(), undefined, 2)}\n`).toMatchFileSnapshot(
    "../openapi.json",
  );
});
