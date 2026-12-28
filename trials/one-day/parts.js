const $ = (id) => document.getElementById(id);
const el = (tag, cls, ...kids) => { const e = document.createElement(tag); if (cls) e.className = cls; e.append(...kids.filter((kid) => kid != null)); return e; };
const FACES = { me: ["私", "#e0503b"], haru: ["ハル", "#3d7bf0"] };
const SKY = {
  sun: `<circle cx="17" cy="17" r="8" fill="#f7a21b"/>`,
  cloud: `<path d="M9 25a6 6 0 0 1 1-12 8 8 0 0 1 15 3 5 5 0 0 1 0 9z" fill="#9aa3ae"/>`,
  rain: `<path d="M9 20a6 6 0 0 1 1-12 8 8 0 0 1 15 3 5 5 0 0 1 0 9z" fill="#8793a3"/><path d="M11 24l-2 6M18 24l-2 6M25 24l-2 6" stroke="#3d7bf0" stroke-width="2.4" stroke-linecap="round"/>`,
};
const back = (a, b) => `<rect width="200" height="200" fill="${a}"/><rect y="138" width="200" height="62" fill="${b}"/>`;
const sea = (sky, water) => `<rect width="200" height="200" fill="${sky}"/><rect y="112" width="200" height="88" fill="${water}"/><path d="M0 132q25-9 50 0t50 0 50 0 50 0M0 160q25-9 50 0t50 0 50 0 50 0" stroke="#fff" stroke-opacity=".45" stroke-width="4" fill="none"/>`;
const PICTURES = {
  hinata: back("#f3d9b8", "#a4683f") + `<path d="M58 84h74v34a34 34 0 0 1-34 34h-6a34 34 0 0 1-34-34z" fill="#fff"/><path d="M104 84h28v34a34 34 0 0 1-30 34z" fill="#e9e1d8"/><path d="M132 94h12a15 15 0 0 1 0 30h-13" fill="none" stroke="#fff" stroke-width="9"/><ellipse cx="95" cy="85" rx="37" ry="8" fill="#5d3520"/><path d="M82 66q-9-12 0-24M104 66q-9-12 0-24" stroke="#fff" stroke-width="5" stroke-linecap="round" fill="none"/>`,
  aoba: back("#f5c04f", "#8f3d2a") + `<path d="M42 96h116a58 58 0 0 1-116 0z" fill="#d8392b"/><path d="M110 96h48a58 58 0 0 1-52 57z" fill="#b32a1f"/><ellipse cx="100" cy="96" rx="58" ry="13" fill="#fbe3ad"/><circle cx="86" cy="94" r="10" fill="#fff"/><circle cx="86" cy="94" r="5" fill="#f59b22"/><path d="M118 92L168 40M126 95l50-46" stroke="#5d3520" stroke-width="5"/>`,
  glass: back("#cfe9ee", "#5b8b96") + `<path d="M78 60h44l-8 34q30 14 26 40a40 26 0 0 1-80 0q-4-26 26-40z" fill="#2f9fb0"/><path d="M108 60h14l-8 34q30 14 26 40a40 26 0 0 1-34 25q18-40 2-65z" fill="#1f7887"/><path d="M76 122q4-14 14-18" stroke="#fff" stroke-width="6" stroke-linecap="round" fill="none"/>`,
  expo: sea("#f4b394", "#2f5f86") + `<path d="M118 130l8-78h22l8 78z" fill="#fff"/><path d="M137 52h11l8 78h-15z" fill="#d6d2cd"/><path d="M121 100h32l2 16h-36zM124 70h26l1 14h-28z" fill="#d8392b"/><rect x="122" y="36" width="30" height="16" fill="#3a2f36"/><path d="M118 36l19-14 19 14z" fill="#d8392b"/><path d="M122 44L0 22v44z" fill="#fff2b8" opacity=".75"/>`,
  lamp: `<rect width="200" height="200" fill="#4d3b63"/><circle cx="100" cy="98" r="92" fill="#6d5280"/><circle cx="100" cy="98" r="64" fill="#a27a80"/><path d="M100 0v44" stroke="#241a30" stroke-width="5"/><rect x="84" y="42" width="32" height="24" rx="4" fill="#cfc7d6"/><path d="M84 66h32q0 14 12 24a38 38 0 1 1-56 0q12-10 12-24z" fill="#ffd86b"/><path d="M80 104a22 22 0 0 1 12-18" stroke="#fff" stroke-width="6" stroke-linecap="round" fill="none"/>`,
  drain: back("#d6eef0", "#7fb3bd") + `<circle cx="100" cy="104" r="52" fill="#eef6f7"/><circle cx="100" cy="104" r="36" fill="#8d9aa3"/><g fill="#49545c"><circle cx="100" cy="104" r="5"/><circle cx="82" cy="104" r="5"/><circle cx="118" cy="104" r="5"/><circle cx="91" cy="88" r="5"/><circle cx="109" cy="88" r="5"/><circle cx="91" cy="120" r="5"/><circle cx="109" cy="120" r="5"/></g><circle cx="154" cy="56" r="14" fill="#fff"/><circle cx="40" cy="60" r="9" fill="#fff"/>`,
  milk: back("#bcdcf5", "#6f9cc0") + `<path d="M70 72l12-26h36l12 26v92H70z" fill="#fff"/><path d="M112 72h18v92h-18z" fill="#dfe6ee"/><path d="M70 104h60v32H70z" fill="#3d7bf0"/><path d="M112 104h18v32h-18z" fill="#2c60c2"/>`,
  river: `<rect width="200" height="200" fill="#bfe0f2"/><path d="M0 120q60-34 110-14t90-10v40H0z" fill="#86b07a"/><rect y="138" width="200" height="62" fill="#4f93bb"/><path d="M46 84l54-34 54 34z" fill="#8a4a3a"/><rect x="54" y="84" width="92" height="56" fill="#fff"/><path d="M118 84h28v56h-28z" fill="#e2ddd8"/><g fill="#f2b45f"><path d="M64 140v-28a9 9 0 0 1 18 0v28zM91 140v-28a9 9 0 0 1 18 0v28zM121 140v-28a9 9 0 0 1 18 0v28z"/></g>`,
  garden: `<rect width="200" height="200" fill="#f9dcc0"/><circle cx="152" cy="46" r="20" fill="#f7a21b"/><path d="M0 128q70-54 200-14v86H0z" fill="#7ea65c"/><path d="M0 164q90-40 200-10v46H0z" fill="#55803f"/><path d="M74 150v-46a26 26 0 0 1 52 0v46" fill="none" stroke="#fff" stroke-width="8"/><g fill="#e86d8f"><circle cx="74" cy="104" r="8"/><circle cx="84" cy="84" r="9"/><circle cx="102" cy="77" r="8"/><circle cx="118" cy="87" r="9"/><circle cx="127" cy="106" r="8"/></g>`,
  aqua: `<rect width="200" height="200" fill="#1f6f9e"/><path d="M0 170q50-20 100-4t100-6v40H0z" fill="#d9b77c"/><path d="M50 90q34-34 76 0l26-20v44l-26-20q-42 32-76-4z" fill="#f79a3a"/><path d="M96 73q8 18 0 38" stroke="#fff" stroke-width="8" fill="none"/><circle cx="66" cy="88" r="4" fill="#1b1b1b"/><path d="M168 168q-10-24 0-44t0-36" stroke="#3aa37a" stroke-width="9" fill="none" stroke-linecap="round"/><circle cx="36" cy="60" r="6" fill="#bfe6f5"/><circle cx="48" cy="38" r="4" fill="#bfe6f5"/>`,
  cinema: `<rect width="200" height="200" fill="#5a1f2b"/><rect x="34" y="42" width="132" height="76" fill="#f6ecd2"/><circle cx="128" cy="68" r="14" fill="#f7a21b"/><path d="M34 118v-18q40-26 74-6t58-8v32z" fill="#5f8f7d"/><g fill="#2b0e14"><path d="M26 200v-36a18 18 0 0 1 36 0v36zM82 200v-36a18 18 0 0 1 36 0v36zM138 200v-36a18 18 0 0 1 36 0v36z"/></g>`,
  sea: sea("#ffd9a0", "#2e87a8") + `<circle cx="100" cy="104" r="34" fill="#f58a3c"/><rect y="112" width="200" height="30" fill="#2e87a8"/><path d="M84 124h32M76 136h48" stroke="#ffc98a" stroke-width="5" stroke-linecap="round"/>`,
  rice: back("#e6d3b3", "#6d4a35") + `<rect x="38" y="90" width="124" height="62" rx="26" fill="#3b3234"/><ellipse cx="100" cy="92" rx="62" ry="19" fill="#57494a"/><ellipse cx="100" cy="90" rx="50" ry="13" fill="#d99c4a"/><g fill="#6b3a1c"><circle cx="78" cy="90" r="6"/><circle cx="116" cy="94" r="7"/><circle cx="100" cy="85" r="4"/></g>`,
};

export function start(scenes, things) {
  let [scene, who, way] = [scenes[0], "me", 0];
  const worlds = Object.fromEntries(scenes.map((one) => [one.id, {}]));
  const now = () => worlds[scene.id];
  const words = (text) => text.replace(/\{(=?)([\w-]+)\}/g, (_, from, name) => {
    if (!from) return things[name] ?? `{${name}}`;
    const value = scene.calc?.(now())[name] ?? now()[name] ?? "";
    return { trip: "旅行", learn: "習いごと", later: "あとで" }[value] ?? value;
  });
  const isShown = ({ when }) => { if (!when) return true; const value = now()[when.key]; return when.not ? !value : "is" in when ? value === when.is : Boolean(value); };
  const change = (set) => { Object.assign(now(), set); draw(); };
  const key = (node, name) => { node.dataset.k = name; return node; };
  const DRAW = {
    text: (n) => el("div", `t ${n.look ?? ""}`, words(n.text)),
    said: (n) => { const said = el("div", "pill", words(n.text)); said.style.cssText = "align-self:flex-end;font-weight:400"; return said; },
    column: (n) => el("div", `col g-${n.gap}`, ...kids(n)), row: (n) => el("div", "row", ...kids(n)), list: (n) => el("div", "each", ...kids(n)), scroll: (n) => el("div", "side", ...kids(n)),
    grid: (n) => { const grid = el("div", "grid", ...kids(n)); grid.style.setProperty("--n", n.columns); return grid; },
    card: (n) => {
      if (!n.pick) return el("div", `card${n.flush ? " flush" : ""}`, ...kids(n));
      const { key: name, is, many } = n.pick, on = now()[name] === is;
      const card = key(el("button", `card${n.flush ? " flush" : ""}${on ? " on" : now()[name] && !many ? " quiet" : ""}`, ...kids(n)), name + is);
      card.ariaPressed = on; card.onclick = () => change({ [name]: many && on ? undefined : is }); return card;
    },
    photo: (n) => { const box = el("div", `photo ${n.shape}`); box.innerHTML = `<svg viewBox="0 0 200 200" preserveAspectRatio="xMidYMid slice" role="img">${PICTURES[n.of]}</svg>`; box.firstChild.setAttribute("aria-label", things[n.of]); return box; },
    faces: (n) => el("div", "faces", ...n.of.map((id) => { const face = el("span", "", FACES[id][0]); face.style.background = FACES[id][1]; return face; })),
    badge: (n) => el("span", "badge", n.text),
    meter: (n) => { const bar = el("i"); bar.style.width = `${scene.calc(now())[n.value.slice(1)] * 100}%`; return el("div", "meter", bar); },
    bars: (n) => { const most = Math.max(...n.items.map((item) => item.value)); return el("div", "bars", ...n.items.toSorted((a, b) => b.value - a.value).map((item) => { const bar = el("i"); bar.style.width = `${item.value / most * 100}%`; const on = now()[n.key] === item.id, line = key(el("button", "", el("span", "", item.name), el("span", "meter", bar), el("span", "t", `${item.value.toLocaleString("ja-JP")}円`)), item.id); line.ariaPressed = on; line.onclick = () => change({ [n.key]: on ? undefined : item.id }); return line; })); },
    timeline: (n) => el("div", "time", ...n.items.flatMap(({ at, text, was }) => [el("div", "t live", at), el("div", "t", words(text), was ? el("span", "small strike", `  ${was}`) : null)])),
    change: (n) => el("div", "col g-none", el("div", "t strike", n.from), el("div", "t huge", n.to)),
    weather: (n) => el("div", "sky", ...n.days.map(([day, sky, heat]) => { const one = el("div", "", day); one.insertAdjacentHTML("beforeend", `<svg viewBox="0 0 34 34" role="img" aria-label="${{ sun: "晴れ", cloud: "くもり", rain: "雨" }[sky]}">${SKY[sky]}</svg>`); one.append(heat); return one; })),
    button: (n) => { const button = key(el("button", n.look ?? "main", words(n.text)), n.text); button.onclick = () => change(n.set); return button; },
    choices: (n) => el("div", "chips", ...n.options.map(([id, text]) => { const chip = key(el("button", "pill", text), id); chip.onclick = () => change({ [n.key]: id }); return chip; })),
    check: (n) => { const on = Boolean(now()[n.key]), line = key(el("button", `row${on ? " quiet" : ""}`, el("span", "fix live", on ? "✓" : "○"), el("span", "", n.text)), n.key); line.style.textAlign = "left"; line.ariaPressed = on; line.onclick = () => change({ [n.key]: !on }); return line; },
    stepper: (n) => { const value = now()[n.key] ?? n.from, side = (sign, to, name) => { const button = key(el("button", "", sign), name); button.ariaLabel = name; button.disabled = to < n.min; button.onclick = () => change({ [n.key]: to }); return button; }; return el("div", "step", side("−", value - n.step, "減らす"), el("output", "", value.toLocaleString("ja-JP") + n.unit), side("+", value + n.step, "増やす")); },
    say: (n) => { const field = key(el("input"), "say"); field.id = "say"; field.placeholder = n.hint; field.ariaLabel = n.hint; field.maxLength = 40; const send = el("button", "", "送る"); const go = () => field.value.trim() && change({ [n.key]: field.value.trim() }); send.onclick = go; field.onkeydown = (event) => { if (event.key === "Enter" && !event.isComposing) go(); }; return el("div", "say", field, send); },
    done: (n) => { const undo = key(el("button", "live small fix", "元に戻す"), "undo"); undo.style.minHeight = "44px"; undo.onclick = () => change({ [n.undo]: undefined }); return el("div", "card row", el("div", "t", words(n.text)), undo); },
  };
  const kids = (n) => n.children.filter(isShown).map((child) => { const node = DRAW[child.part](child); if (child.grow === 0) node.classList.add("fix"); return node; });
  const ways = () => scene[who] ?? scene.me;
  function draw() {
    const was = document.activeElement?.dataset?.k, top = $("view").scrollTop;
    $("view").replaceChildren(DRAW[ways()[way].part](ways()[way])); $("view").scrollTop = top;
    if (was) [...$("view").querySelectorAll("[data-k]")].find((node) => node.dataset.k === was)?.focus({ preventScroll: true });
  }
  function show() {
    $("phone").style.setProperty("--a", scene.hue[0]); $("phone").style.setProperty("--b", scene.hue[1]);
    $("clock").textContent = scene.at; $("whose").textContent = who === "me" ? "私" : "ハル"; $("name").textContent = scene.tab; $("about").textContent = scene.about;
    $("back").replaceChildren(...scene.back.map(([kind, text]) => el("li", "", el("b", `k${kind}`, kind === 1 ? "だまってした" : "気をつけた所"), el("span", "", text))));
    $("spec").textContent = JSON.stringify(ways()[way], null, 1);
    const pill = (text, on, go) => { const button = el("button", "pill", text); if (on !== undefined) button.ariaPressed = on; button.onclick = go; return button; };
    $("ctl").replaceChildren(...(scene.haru ? [pill("私の画面", who === "me", () => { who = "me"; way = 0; show(); }), pill("ハルの画面", who === "haru", () => { who = "haru"; way = 0; show(); })] : []), ...(ways().length > 1 ? [pill(`別の組み方(${way + 1}/${ways().length})`, undefined, () => { way = (way + 1) % ways().length; show(); })] : []));
    for (const tab of $("tabs").children) tab.ariaPressed = tab.id === `tab-${scene.id}`;
    draw(); $("view").scrollTop = 0; $("view").firstChild.classList.add("in");
  }
  const open = (one) => { [scene, who, way] = [one, "me", 0]; show(); };
  $("tabs").append(...scenes.map((one) => { const tab = el("button", "", one.tab); tab.id = `tab-${one.id}`; tab.onclick = () => open(one); return tab; }));
  show();
}
