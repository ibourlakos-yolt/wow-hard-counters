// The Quests page: draws the quests by category, the Hall of supporters and the Hall of legends from
// site/data/*.json. Builds every element with textContent (the data is ours, but nothing is ever parsed as HTML).
// The rules are in quests.js.
import { POINTS, KIND_WORDS, PROOF_WORDS, check, halls, firstBy, byCategory } from "./quests.js";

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
  const card = el("article", { class: `card quest ${q.status}`, id: q.id });
  card.append(el("p", { class: "quest-id" }, q.id + (q.status === "soon" ? " · coming" : "")));
  card.append(el("h3", {}, q.title));
  card.append(el("p", { class: "who" }, q.who));
  if (q.stop) card.append(el("p", { class: "stop" }, el("strong", {}, "Stop: "), q.stop));
  const ol = el("ol");
  for (const s of q.steps) ol.append(el("li", {}, s));
  card.append(ol);
  card.append(el("p", { class: "why" }, el("strong", {}, "Why it matters: "), q.why));
  if (q.status === "open") card.append(el("p", { class: "proof" }, PROOF_WORDS[q.proof]));
  if (first) card.append(el("p", { class: "first" }, "First to finish: ", person(first)));
  if (q.status === "open") {
    card.append(el("div", { class: "actions" }, el("a", { class: "button secondary", href: DIAG_FORM }, "Turn it in")));
  }
  return card;
}

function groups(quests, status, firsts) {
  // ids by status: a category can show under open and under soon at once (Future features does)
  return byCategory(quests, status).map(({ category, quests: list }) => el("section", { class: "quest-group", id: `${status}-${category.id}` },
    el("h3", { class: "group-title" }, category.title),
    el("p", { class: "note" }, category.blurb),
    el("div", { class: "cards" }, ...list.map((q) => questCard(q, firsts[q.id])))));
}

function hallTable(rows, titles) {
  const table = el("table", { class: "hall" });
  table.append(el("thead", {}, el("tr", {},
    el("th", { scope: "col" }, "#"), el("th", { scope: "col" }, "Supporter"), el("th", { scope: "col" }, "Points"),
    el("th", { scope: "col" }, "Quests"), el("th", { scope: "col" }, "Firsts"))));
  const name = (id) => (titles[id] ? `${id} ${titles[id]}` : id);
  const body = el("tbody");
  rows.forEach((r, i) => {
    const kinds = Object.keys(POINTS).filter((k) => r.kinds[k]).map((k) => `${KIND_WORDS[k]} ${r.kinds[k]}`).join(", ");
    body.append(el("tr", {},
      el("td", {}, String(i + 1)),
      el("td", {}, person(r)),
      el("td", { title: kinds }, String(r.points)),
      el("td", {}, r.quests.map(name).join(", ") || "-"),
      el("td", {}, r.firsts.map(name).join(", ") || "-")));
  });
  table.append(body);
  return table;
}

async function load(name) {
  const res = await fetch(`data/${name}.json`, { cache: "no-cache" });
  if (!res.ok) throw new Error(`${name}.json: ${res.status}`);
  return res.json();
}

function fill(id, nodes) {
  document.getElementById(id).replaceChildren(...nodes);
}

async function main() {
  let quests, hall;
  try {
    [quests, hall] = await Promise.all([load("quests"), load("hall")]);
  } catch (err) {
    fill("quests", [el("p", { class: "note" }, "The quest list didn't load. Try again in a minute.")]);
    console.error(err);
    return;
  }
  const errs = check(quests, hall);
  if (errs.length) console.warn("Quest data:", errs);

  const firsts = firstBy(hall.awards);
  const open = groups(quests, "open", firsts);
  fill("quests", open.length ? open : [el("p", { class: "note" }, "No open quests right now. Check back after the next beta.")]);
  const soon = groups(quests, "soon", firsts);
  document.getElementById("future").hidden = soon.length === 0;
  fill("quests-soon", soon);

  const titles = Object.fromEntries(quests.quests.map((q) => [q.id, q.title]));
  const { supporters, legends } = halls(quests, hall.awards);
  fill("hall", [supporters.length ? hallTable(supporters, titles)
    : el("p", { class: "note" }, "Nobody yet. Finish a quest and the first line is yours.")]);

  const retired = quests.quests.filter((q) => q.status === "retired");
  fill("legends", [
    legends.length ? hallTable(legends, titles)
      : el("p", { class: "note" }, "No quest has retired yet. When one does, everyone who earned points on it is listed here for good."),
    ...(retired.length ? [el("p", { class: "note" }, "Retired quests: " + retired.map((q) => `${q.id} ${q.title}`).join(", "))] : []),
  ]);

  const mentions = hall.mentions ?? [];
  fill("mentions", mentions.length
    ? [el("ul", { class: "mentions" }, ...mentions.map((m) => el("li", {}, person(m), " - ", m.for, el("span", { class: "note" }, ` (${m.date})`))))]
    : [el("p", { class: "note" }, "None yet.")]);
}

main();
