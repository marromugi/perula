/** Where a page may be fetched from: a named site on the open web, at its usual port. Nothing for any other address. */
export function openAddress(text: string, from?: URL): URL | undefined {
  if (!URL.canParse(text, from)) return undefined;
  const url = new URL(text, from);
  const host = url.hostname.replace(/\.$/, "");
  const isNamed = /^(?:[a-z0-9_-]+\.)+(?:[a-z]{2,}|xn--[a-z0-9-]+)$/.test(host);
  const isInside = /\.(?:localhost|local|internal|intranet|lan|home|corp|arpa|test|invalid|onion)$/;
  if (!["http:", "https:"].includes(url.protocol) || !isNamed || isInside.test(host))
    return undefined;
  if (url.username || url.password || url.port) return undefined;
  url.hash = "";
  return url;
}
