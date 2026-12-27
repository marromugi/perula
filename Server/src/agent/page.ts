import type { ConsentDescription } from "@cloudflare/workers-oauth-provider";
import { renderSVG } from "uqr";

const escape = (text: string) =>
  text.replace(/[&<>"']/g, (character) => `&#${character.charCodeAt(0)};`);
const LOOK = `:root{color-scheme:light dark;--ink:#17171a;--ground:#f7f4f1;--soft:#6c6a70}@media(prefers-color-scheme:dark){:root{--ink:#f5f3f1;--ground:#151417;--soft:#a5a2aa}}
*{box-sizing:border-box}body{margin:0;min-height:100dvh;display:grid;place-items:center;background:radial-gradient(90% 60% at 80% 0,#ffc99455,transparent),radial-gradient(80% 60% at 0 10%,#f7a8c455,transparent),var(--ground);color:var(--ink);font:17px/1.6 -apple-system,"Hiragino Sans",sans-serif}
main{width:min(400px,100% - 40px);padding:36px 0}h1{font-size:30px;line-height:1.3;margin:0 0 12px}p{margin:0 0 18px;color:var(--soft)}strong{color:var(--ink)}
.code{background:#fff;border-radius:32px;padding:22px;margin:24px 0}.code svg{display:block;width:100%}
a.open,button{display:block;width:100%;padding:16px;border-radius:99px;border:0;background:var(--ink);color:var(--ground);font-family:inherit;font-size:17px;font-weight:600;line-height:1.2;text-align:center;text-decoration:none;cursor:pointer}button.no{background:none;color:var(--ink);font-weight:400}@media(pointer:fine){a.open{display:none}}`;

type Language = "ja" | "en";
export const languageOf = (request: Request): Language =>
  request.headers.get("accept-language")?.toLowerCase().startsWith("ja") ? "ja" : "en";

const WORDS = {
  ja: {
    page: "perula とつなぐ",
    title: (name: string) => `${name} を<br>perula とつなぐ`,
    how: "iPhone のカメラで読み取ってください。何を見せるかは、iPhone で選びます。",
    local: "渡す先: このパソコンで動いているアプリ。名前は、アプリが自分で名乗ったものです。",
    site: (host: string, domain: string) => `渡す先: <strong>${host}</strong>(${domain} のアプリ)`,
    unasked: "自分で始めた覚えがなければ、読み取らずに閉じてください。",
    open: "この iPhone の perula で開く",
    stop: "やめる",
    failed: "つながれませんでした",
    again: "時間が切れたか、アプリを確かめられませんでした。もう一度、つなぐ所から始めてください。",
    unreadable: "iPhone から届いたものを読めませんでした。もう一度、つなぐ所から始めてください。",
  },
  en: {
    page: "Connect to perula",
    title: (name: string) => `Connect ${name}<br>to perula`,
    how: "Scan this with your iPhone's camera. You choose what to show on your iPhone.",
    local: "Goes to: an app running on this computer. The name is what the app calls itself.",
    site: (host: string, domain: string) =>
      `Goes to: <strong>${host}</strong> (an app from ${domain})`,
    unasked: "If you didn't start this yourself, close this page without scanning.",
    open: "Open in perula on this iPhone",
    stop: "Cancel",
    failed: "Couldn't connect",
    again: "Time ran out, or the app couldn't be verified. Start connecting again from the app.",
    unreadable: "What came from your iPhone couldn't be read. Start connecting again from the app.",
  },
} as const;

const whole = (language: Language, inside: string, script = "") =>
  `<!doctype html><html lang="${language}"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="no-referrer"><title>${WORDS[language].page}</title><style>${LOOK}</style><main>${inside}</main>${script}</html>`;

export function doorPage(
  language: Language,
  who: ConsentDescription,
  handle: string,
  secret: string,
  id: string,
): string {
  const words = WORDS[language];
  const open = `perula://agent#${secret}`;
  const over = JSON.stringify(trouble(language, "again")).replaceAll("<", "\\u003c");
  return whole(
    language,
    `<h1>${words.title(escape(who.clientName))}</h1><p>${words.how}</p>
<div class="code">${renderSVG(open, { border: 0, ecc: "M" })}</div>
<p>${who.redirectIsLoopback ? words.local : words.site(escape(who.redirectHost), escape(who.clientDomain ?? ""))}</p>
<p>${words.unasked}</p>
<a class="open" href="${open}">${words.open}</a>
<form method="post" action="/authorize"><input type="hidden" name="handle" value="${escape(handle)}"><input type="hidden" name="secret" value="${secret}"><button class="no" name="decision" value="deny">${words.stop}</button></form>`,
    `<script>const form=document.querySelector("form");let tries=0;const look=async()=>{try{const answer=await fetch("/authorize/door/${id}",{cache:"no-store"});if(answer.status===204)return form.submit();if(answer.status===404)return end()}catch{}if(tries++<400)setTimeout(look,1500);else end()};const end=()=>{document.querySelector("main").innerHTML=${over}};look()</script>`,
  );
}
type Trouble = "again" | "unreadable";
const trouble = (language: Language, why: Trouble) =>
  `<h1>${WORDS[language].failed}</h1><p>${WORDS[language][why]}</p>`;
export const troublePage = (language: Language, why: Trouble) =>
  whole(language, trouble(language, why));
