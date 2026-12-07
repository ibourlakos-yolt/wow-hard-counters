// The Quests page: draws the open quests and the Hall of supporters from site/data/*.json. Builds every element
// with textContent (the data is ours, but nothing is ever parsed as HTML). The rules are in quests.js.
import { POINTS, KIND_WORDS, check, tally, firstBy } from "./quests.js";

const DIAG_FORM = "https://github.com/ibourlakos-yolt/wow-hard-counters/issues/new?template=diagnostics.yml";

function el(tag, attrs, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs ?? {})) {
    if (k === "class") e.className = v;
    else e.setAttribute(k, v);
  }
  for (const kid of kids) if (kid != null) e.append(kid);
  return e;
}

function person(p) {
  if (p.handle) return el("a", { href: "https://github.com/" + encodeURIComponent(p.handle), rel: "nofollow" }, p.handle);
  return el("span", {}, p.name);
}

function questCard(q, first) {
  const card = el("article", { class: "card quest" + (q.status === "done" ? " done" : ""), id: q.id });
  card.append(el("p", { class: "quest-id" }, q.id + (q.status === "done" ? " · done" : "")));
  card.append(el("h3", {}, q.title));
  card.append(el("p", { class: "who" }, q.who));
  if (q.stop) card.append(el("p", { class: "stop" }, el("strong", {}, "Stop: "), q.stop));
  const ol = el("ol");
  for (const s of q.steps) ol.append(el("li", {}, s));
  card.append(ol);
  card.append(el("p", { class: "why" }, el("strong", {}, "Why it matters: "), q.why));
  if (first) card.append(el("p", { class: "first" }, "First to finish: ", person(first)));
  if (q.status === "open") {
    card.append(el("div", { class: "actions" }, el("a", { class: "button secondary", href: DIAG_FORM }, "Turn it in")));
  }
  return card;
}

function hallTable(rows) {
  const table = el("table", { class: "hall" });
  table.append(el("thead", {}, el("tr", {},
    el("th", { scope: "col" }, "#"), el("th", { scope: "col" }, "Supporter"), el("th", { scope: "col" }, "Points"),
    el("th", { scope: "col" }, "Quests"), el("th", { scope: "col" }, "Firsts"))));
  const body = el("tbody");
  rows.forEach((r, i) => {
    const kinds = Object.keys(POINTS).filter((k) => r.kinds[k]).map((k) => `${KIND_WORDS[k]} ${r.kinds[k]}`).join(", ");
    body.append(el("tr", {},
      el("td", {}, String(i + 1)),
      el("td", {}, person(r)),
      el("td", { title: kinds }, String(r.points)),
      el("td", {}, r.quests.join(", ") || "-"),
      el("td", {}, r.firsts.join(", ") || "-")));
  });
  table.append(body);
  return table;
}

async function load(name) {
  const res = await fetch(`data/${name}.json`, { cache: "no-cache" });
  if (!res.ok) throw new Error(`${name}.json: ${res.status}`);
  return res.json();
}

async function main() {
  const questsBox = document.getElementById("quests");
  const doneBox = document.getElementById("quests-done");
  const hallBox = document.getElementById("hall");
  const mentionsBox = document.getElementById("mentions");
  let quests, hall;
  try {
    [quests, hall] = await Promise.all([load("quests"), load("hall")]);
  } catch (err) {
    questsBox.replaceChildren(el("p", { class: "note" }, "The quest list didn't load. Try again in a minute."));
    console.error(err);
    return;
  }
  const errs = check(quests, hall);
  if (errs.length) console.warn("Quest data:", errs);

  const firsts = firstBy(hall.awards);
  const open = quests.quests.filter((q) => q.status === "open");
  const done = quests.quests.filter((q) => q.status === "done");
  questsBox.replaceChildren(...(open.length ? open.map((q) => questCard(q, firsts[q.id]))
    : [el("p", { class: "note" }, "No open quests right now. Check back after the next beta.")]));
  doneBox.hidden = done.length === 0;
  doneBox.querySelector(".cards").replaceChildren(...done.map((q) => questCard(q, firsts[q.id])));

  const rows = tally(hall.awards);
  hallBox.replaceChildren(rows.length ? hallTable(rows)
    : el("p", { class: "note" }, "Nobody yet. Finish a quest and the first line is yours."));

  const mentions = hall.mentions ?? [];
  mentionsBox.replaceChildren(...(mentions.length
    ? [el("ul", { class: "mentions" }, ...mentions.map((m) => el("li", {}, person(m), " - ", m.for, el("span", { class: "note" }, ` (${m.date})`))))]
    : [el("p", { class: "note" }, "None yet.")]));
}

main();
