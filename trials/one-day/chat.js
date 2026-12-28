import { ANSWERS, FACES, reactions } from "./answers.js";
import { PICTURES, SKY } from "./pictures.js";
const $ = (id) => document.getElementById(id);
const el = (tag, cls, ...kids) => { const node = document.createElement(tag); if (cls) node.className = cls; node.append(...kids.filter((kid) => kid != null)); return node; };
const button = (cls, name, press, on, ...kids) => { const node = el("button", cls, ...kids); node.type = "button"; node.dataset.k = name; if (on !== undefined) node.ariaPressed = on; node.onclick = press; return node; };
const EMOJI = ["👍", "❤️", "😋", "✨", "🙏", "👀"], SHOWN = ["hinata", "aoba", "expo", "glass", "sea", "river"];
const isCalm = matchMedia("(prefers-reduced-motion:reduce)").matches;
let [messages, last, turn, picking, isKeptOpen] = [[], null, 0, null, false];

function picture(of, cls) { const box = el("div", cls); box.innerHTML = `<svg viewBox="0 0 200 200" preserveAspectRatio="xMidYMid slice" aria-hidden="true">${PICTURES[of]}</svg>`; return box; }

function piece(message, at) {
  const { state } = message, name = (key) => `${at}-${key}`, set = (key, value) => { state[key] = value; draw(); };
  const say = (text) => (typeof text === "function" ? text(state) : text);
  const kids = (n) => n.children.filter((kid) => !kid.if || kid.if(state)).map((kid) => { const node = DRAW[kid.part](kid); if (kid.grow === 0) node.classList.add("fix"); return node; });
  const option = (kind, n, id, text, on, press) => button(`opt ${kind}`, name(n.key + id), press, on, el("i", "", on ? "✓" : ""), el("span", "", text));
  const DRAW = {
    text: (n) => el("div", `t ${n.look}`, say(n.text)), column: (n) => el("div", `col g-${n.gap}`, ...kids(n)), row: (n) => el("div", "row", ...kids(n)), list: (n) => el("div", "list", ...kids(n)), card: (n) => el("div", "card", ...kids(n)),
    photo: (n) => picture(n.of, `photo ${n.shape}`),
    weather: (n) => el("div", "sky", ...n.days.map(([day, sky, heat]) => { const one = el("div", "", day); one.insertAdjacentHTML("beforeend", `<svg viewBox="0 0 34 34" role="img" aria-label="${{ sun: "晴れ", cloud: "くもり", rain: "雨" }[sky]}">${SKY[sky]}</svg>`); one.append(heat); return one; })),
    check: (n) => option("", n, "", n.text, Boolean(state[n.key]), () => set(n.key, !state[n.key])),
    radio: (n) => el("div", "row", ...n.options.map(([id, text]) => option("one", n, id, text, state[n.key] === id, () => set(n.key, id)))),
    chips: (n) => el("div", n.many ? "chips many" : "chips", ...n.options.map(([id, text]) => { const now = state[n.key], on = n.many ? now.includes(id) : now === id; return button("pill", name(n.key + id), () => set(n.key, !n.many ? id : on ? now.filter((one) => one !== id) : [...now, id]), on, text); })),
    who: (n) => el("div", "who", ...Object.entries(FACES).map(([id, [text, color]]) => { const one = button("", name(n.key + id), () => set(n.key, id), state[n.key] === id, el("span", "", text)); one.style.setProperty("--c", color); return one; })),
    stepper: (n) => { const now = state[n.key], side = (sign, to, text) => { const one = button("", name(n.key + sign), () => set(n.key, to), undefined, sign); one.ariaLabel = text; one.disabled = to < n.min || to > n.max; return one; }; return el("div", "step", side("−", now - 1, "早くする"), el("output", "", now + n.unit), side("+", now + 1, "遅くする")); },
    switch: (n) => { const one = button("switch", name(n.key), () => set(n.key, !state[n.key]), Boolean(state[n.key]), el("i")); one.ariaLabel = n.text; return one; },
    time: (n) => el("div", "time", ...n.items.flatMap(([at, text, more]) => [el("div", "t live", at), el("div", "t", text, el("div", "small quiet", more))])),
    button: (n) => { const one = button("main", name("main"), () => { const [text, more, takeBack] = n.does(state); message.isDone = true; messages.push({ kind: "told", text, more, takeBack, of: message }); draw(true); }, undefined, n.text); one.disabled = message.isDone || Boolean(n.when && !n.when(state)); return one; },
    react: (n) => {
      const all = reactions[n.of], toggle = (emoji) => { const now = all[emoji] ?? []; all[emoji] = now.includes("me") ? now.filter((who) => who !== "me") : [...now, "me"]; if (all[emoji].length === 0) delete all[emoji]; picking = null; draw(); };
      const row = Object.entries(all).map(([emoji, who]) => { const one = button("", name(n.of + emoji), () => toggle(emoji), who.includes("me"), `${emoji} ${who.length}`); one.title = who.map((id) => FACES[id][0]).join("、"); one.ariaLabel = `${emoji} ${one.title}`; return one; });
      const isOpen = picking === name(n.of), add = button("", name(`${n.of}+`), () => { picking = isOpen ? null : name(n.of); draw(); }, undefined, isOpen ? "×" : "☺+"); add.ariaLabel = isOpen ? "閉じる" : "リアクションを付ける"; add.ariaExpanded = isOpen;
      return el("div", "react", ...row, add, ...(isOpen ? EMOJI.filter((emoji) => !all[emoji]).map((emoji) => button("", name(n.of + emoji), () => toggle(emoji), undefined, emoji)) : []));
    },
  };
  return DRAW[message.view.part](message.view);
}

function draw(isNew) {
  const was = document.activeElement?.dataset?.k, view = $("view"), top = view.scrollTop;
  const nodes = isKeptOpen ? [el("div", "tiles", ...SHOWN.map((of) => picture(of, "photo")))] : messages.map((message, at) => {
    const node = { said: () => el("div", "said", message.text), picture: () => picture(message.of, "sent"), words: () => el("div", "words", message.text), piece: () => piece(message, at), dots: () => el("div", "dots", el("i"), el("i"), el("i")),
      told: () => el("div", "told", el("b", "", message.text), el("span", "small quiet", message.more), el("div", "", button("lesser", `${at}-undo`, () => { if (message.of) message.of.isDone = false; message.takeBack?.(); messages = messages.filter((one) => one !== message); draw(); }, undefined, "元に戻す"))) }[message.kind]();
    if (isNew && at === messages.length - 1) node.classList.add("in"); return node;
  });
  view.replaceChildren(...nodes); view.scrollTop = top;
  if (was) [...view.querySelectorAll("[data-k]")].find((node) => node.dataset.k === was)?.focus({ preventScroll: true });
  if (isNew) { const from = messages.findLastIndex((one) => one.kind === "said" || one.kind === "picture"), kind = messages.at(-1)?.kind; const to = kind === "told" ? view.scrollHeight : (view.children[Math.max(0, from)]?.offsetTop ?? 0) - 60; view.scrollTo({ top: to, behavior: isCalm ? "auto" : "smooth" }); }
  const isOpen = messages.length > 0 || isKeptOpen; $("away").hidden = !isOpen; $("grab").hidden = isOpen;
  showIdeas();
}
function showIdeas() {
  const isTalking = messages.length > 0, box = $("ideas"), next = isTalking && !last?.isNextSaid ? last?.answer?.next : null;
  const ideas = isTalking ? (next ? [[next[0], () => follow()]] : []) : document.activeElement === $("field") ? ANSWERS.filter((one) => !one.picture && one.id !== "today").map((one) => [one.idea, () => ask(one, one.idea)]) : [];
  box.hidden = ideas.length === 0 || messages.at(-1)?.kind === "dots";
  box.replaceChildren(...ideas.map(([text, press]) => { const one = button("pill", text, press, undefined, text); one.onpointerdown = (event) => event.preventDefault(); return one; }));
}
const wait = (time) => new Promise((done) => setTimeout(done, isCalm ? 0 : time));
async function answer(bits) {
  const mine = ++turn; messages.push({ kind: "dots" }); draw(true); await wait(700); if (mine !== turn) return;
  messages.pop();
  for (const bit of bits) { messages.push(typeof bit === "string" ? { kind: "words", text: bit } : { kind: "piece", view: bit.view, state: structuredClone(bit.state) }); draw(true); await wait(350); if (mine !== turn) return; }
}
function open() { isKeptOpen = false; $("push")?.remove(); messages = messages.filter((one) => one.kind !== "dots"); }
function ask(one, said) { open(); last = { answer: one }; messages.push(one.picture && !said ? { kind: "picture", of: one.picture } : { kind: "said", text: said ?? one.idea }); $("field").blur(); return answer(one.bits); }
function follow() { const [said, bits] = last.answer.next; last.isNextSaid = true; messages.push({ kind: "said", text: said }); return answer(bits); }
function notify() {
  away(); $("clock").textContent = "21:30";
  const push = button("push in", "push", () => { open(); last = { answer: today }; return answer(today.bits); }, undefined, el("i"), el("b", "", "今日のこと"), el("span", "", "4 か所に行った日。うちのことも 2 つ"));
  push.id = "push"; document.querySelector(".phone").append(push);
}
function away() { turn += 1; [messages, last, picking, isKeptOpen] = [[], null, null, false]; $("push")?.remove(); $("clock").textContent = "9:41"; draw(); }
const today = ANSWERS.find((one) => one.id === "today");

$("form").onsubmit = (event) => {
  event.preventDefault(); const said = $("field").value.trim(); if (!said) return; $("field").value = "";
  if (last?.answer?.next && !last.isNextSaid && said === last.answer.next[0]) return void follow();
  const found = ANSWERS.find((one) => one.words.test(said));
  if (last?.answer?.keeps && !found) { messages.push({ kind: "said", text: said }, { kind: "told", text: last.answer.keeps, more: said }); return draw(true); }
  if (found) return void ask(found, said);
  open(); last = null; messages.push({ kind: "said", text: said }); void answer(["見本なので、それにはまだ答えられないんだ。画面の外の「試すこと」から選んでみて。"]);
};
$("field").onfocus = showIdeas; $("field").onblur = () => setTimeout(showIdeas, 150);
$("plus").onclick = () => ask(ANSWERS.find((one) => one.id === "receipt"));
$("away").onclick = away; $("grab").onclick = () => { isKeptOpen = true; draw(); };
$("try").append(...ANSWERS.map((one) => button("pill", one.id, () => { if (one.id === "today") return notify(); away(); return ask(one, one.picture ? undefined : one.idea); }, undefined, one.id === "today" ? "夜の通知" : one.idea)));
draw();
