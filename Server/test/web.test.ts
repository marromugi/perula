import { afterEach, describe, expect, it, vi } from "vitest";
import { openAddress } from "../src/web/address";
import { searchOf } from "../src/web/search";
import { type Browser, readPage } from "../src/web/page";

const site = (path: string) => `https://shop.example.com/${path}`;
const noBrowser = { quickAction: vi.fn<Browser["quickAction"]>() };
const drawing = (answer: () => Response) => ({
  quickAction: vi.fn<Browser["quickAction"]>(async () => answer()),
});
const page = async (path: string, browser: Parameters<typeof readPage>[1] = noBrowser) => {
  const read = await readPage(site(path), browser);
  if ("why" in read) throw new Error(read.why);
  return read;
};

afterEach(() => {
  vi.restoreAllMocks();
  noBrowser.quickAction.mockClear();
});

describe("an address", () => {
  it.each([
    "http://localhost/",
    "http://127.0.0.1/",
    "http://2130706433/",
    "http://0x7f.1/",
    "http://[::1]/",
    "http://169.254.169.254/latest",
    "http://intranet/",
    "http://printer.local/",
    "http://db.internal./",
    "https://shop.example.com:8443/",
    "https://me:secret@shop.example.com/",
    "ftp://shop.example.com/",
    "file:///etc/passwd",
    "javascript:alert(1)",
    "shop",
  ])("is not open to %s", (address) => expect(openAddress(address)).toBeUndefined());

  it.each([
    ["https://shop.example.com/a#b", "https://shop.example.com/a"],
    ["https://日本語.jp/店", "https://xn--wgv71a119e.jp/%E5%BA%97"],
  ])("is open to %s", (address, url) => expect(openAddress(address)?.href).toBe(url));
});

describe("a page", () => {
  it("is read as a person would see it, with what it tells machines of the shop", async () => {
    const read = await page("menya");
    expect(read).toEqual({
      url: site("menya"),
      title: "麺屋 & 茶",
      text: "麺屋\n定休日 月曜 と 火曜 行き方中よそ",
      facts: '{"@type":"Restaurant","address":"石川県金沢市見本町1-2-3"}\n',
      links: [
        { label: "行き方", url: site("access") },
        { label: "よそ", url: "https://other.example.net/?a=1&b=2" },
      ],
    });
  });

  it("is read in the letters it was written in", async () => {
    expect((await page("old")).text).toBe("金沢");
  });

  it("is followed to where it moved", async () => {
    expect((await page("moved")).url).toBe(site("menya"));
  });

  it("is read only as far as is worth it", async () => {
    expect((await page("endless")).text.length).toBeLessThanOrEqual(2 * 1024 * 1024);
  });

  it.each([
    ["inside", { why: "closed" }],
    ["round", { why: "unreached" }],
    ["picture", { why: "other" }],
    ["gone", { why: "missing", status: 404 }],
  ])("is not read: %s", async (path, why) => {
    expect(await readPage(site(path), noBrowser)).toEqual(why);
  });

  it("is opened in a browser when only its script draws it", async () => {
    const browser = drawing(() =>
      Response.json({ success: true, result: "<p>石川県金沢市見本町1-2-3</p>", meta: {} }),
    );
    expect((await page("drawn", browser)).text).toBe("石川県金沢市見本町1-2-3");
    expect(browser.quickAction).toHaveBeenCalledWith(
      "content",
      expect.objectContaining({ url: site("drawn"), browser: "kitesurf" }),
    );
    await page("old");
    expect(noBrowser.quickAction).not.toHaveBeenCalled();
  });

  it.each([
    ["refuses", () => Response.json({ success: false, errors: [] }, { status: 429 })],
    [
      "breaks",
      () => {
        throw new Error("ひみつ");
      },
    ],
  ])("stays as it was fetched when the browser %s", async (_, answer) => {
    const errors = vi.spyOn(console, "error").mockImplementation(() => {});
    expect((await page("drawn", drawing(answer))).title).toBe("空");
    expect(errors).toHaveBeenCalledOnce();
    expect(String(errors.mock.calls[0])).not.toMatch(/ひみつ|example/);
  });

  it("leaves nothing of where it was in the log", async () => {
    const lines = vi.spyOn(console, "log").mockImplementation(() => {});
    await page("menya");
    expect(lines).toHaveBeenCalledOnce();
    const line = String(lines.mock.calls[0]);
    expect(JSON.parse(line)).toMatchObject({ event: "page_read", outcome: "read", drawn: false });
    expect(line).not.toMatch(/example|menya|麺屋/);
  });
});

describe("a search", () => {
  const search = (words: string, key = "test-search", language: "ja" | "en" = "ja") =>
    searchOf({ TAVILY_API_KEY: key })?.({ words, language });

  it("is not there without a key", () => expect(searchOf({})).toBeUndefined());

  it("finds pages that are open, and a part of what each says", async () => {
    const found = await search("麺屋 住所");
    expect(found).toEqual([
      { title: "麺屋", url: site("menya"), excerpt: expect.stringContaining("japan の麺屋") },
    ]);
    expect(JSON.stringify(found).length).toBeLessThan(1000);
    expect(JSON.stringify(await search("noodles", undefined, "en"))).not.toContain("japan");
    expect(await search("無い")).toEqual([]);
  });

  it.each([
    ["使い切り", "test-search", "spent"],
    ["故障", "test-search", "unreached"],
    ["化け", "test-search", "unreached"],
    ["麺屋", "wrong", "unreached"],
  ])("says why it found nothing: %s with %s", async (words, key, why) => {
    const lines = [vi.spyOn(console, "log"), vi.spyOn(console, "error")];
    for (const line of lines) line.mockImplementation(() => {});
    expect(await search(words, key)).toEqual({ why });
    expect(JSON.stringify(lines.map((line) => line.mock.calls))).not.toMatch(
      new RegExp(`${words}|${key}`),
    );
  });
});
