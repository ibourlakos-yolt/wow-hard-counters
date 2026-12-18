// The Quests page: draws the quest log (the quests by category), the Hall of supporters and the Hall of legends
// from site/data/*.json. Builds every element with textContent (the data is ours, but nothing is ever parsed as
// HTML). The rules are in quests.js.
import {
  POINTS, KIND_WORDS, PROOF_WORDS, NEEDS_WORDS, RANKS, check, halls, firstBy, reportsBy, byCategory, logSince,
} from "./quests.js";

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
  if (p.anon) return el("span", { class: "unnamed" }, "a supporter who stays unnamed");
  if (p.handle) return el("a", { href: "https://github.com/" + encodeURIComponent(p.handle), rel: "nofollow" }, p.handle);
  return el("span", {}, p.name);
}

const minutes = (n) => (n === 1 ? "about a minute" : `about ${n} minutes`);

function questCard(q, first, reports) {
  const open = q.status === "open";
  const card = el("article", { class: `quest ${q.status}`, id: q.id });
  // the marker the game puts over a quest giver's head: gold when the quest is open, grey when it is still to come
  card.append(el("span", { class: "quest-mark", "aria-hidden": "true" }, "!"));
  const body = el("div", { class: "quest-body" });
  body.append(el("p", { class: "quest-id" }, q.id + (open ? "" : " · coming")));
  body.append(el("h3", {}, q.title));
  body.append(el("p", { class: "who" }, q.who));

  const chips = el("ul", { class: "chips", "aria-label": "What it takes" });
  if (q.minutes) chips.append(el("li", { class: "chip time" }, minutes(q.minutes)));
  for (const n of q.needs ?? []) chips.append(el("li", { class: "chip" }, "needs " + (NEEDS_WORDS[n] ?? n)));
  if (chips.children.length) body.append(chips);

  if (q.stop) body.append(el("p", { class: "stop" }, el("strong", {}, "Stop: "), q.stop));
  body.append(el("p", { class: "label" }, "Objectives"));
  const ol = el("ol");
  for (const s of q.steps) ol.append(el("li", {}, s));
  body.append(ol);
  body.append(el("p", { class: "why" }, el("strong", {}, "Why it matters: "), q.why));
  if (open) body.append(el("p", { class: "proof" }, PROOF_WORDS[q.proof]));

  const foot = el("div", { class: "quest-foot" });
  if (open) {
    const tally = reports ? (reports === 1 ? "1 report so far" : `${reports} reports so far`) : "No report yet: be the first";
    foot.append(el("p", { class: "tally" }, tally, first ? " · first to finish: " : null, first ? person(first) : null));
    // the issue's title comes filled in, so the player has none to think up
    const form = `${DIAG_FORM}&title=${encodeURIComponent(`Quest turn-in: ${q.id} ${q.title}`)}`;
    // (a link, not a plate: it goes to the form, as a Link goes to another tab in the game)
    foot.append(el("a", { class: "go", href: form }, "Turn it in"));
  }
  if (foot.children.length) body.append(foot);
  card.append(body);
  return card;
}

function groups(quests, status, firsts, reports) {
  // ids by status: a category can show under open and under soon at once (Future features does)
  return byCategory(quests, status).map(({ category, quests: list }) => el("section", { class: "quest-group", id: `${status}-${category.id}` },
    el("h3", { class: "group-title" }, category.title, el("span", { class: "count" }, String(list.length))),
    el("p", { class: "note" }, category.blurb),
    el("div", { class: "quest-list" }, ...list.map((q) => questCard(q, firsts[q.id], reports[q.id])))));
}

/** Links to each category of open quests, with how many it holds. */
function jumpNav(quests) {
  return byCategory(quests, "open").map(({ category, quests: list }) =>
    el("a", { class: "pill", href: `#open-${category.id}` }, category.title, el("span", { class: "count" }, String(list.length))));
}

function hallTable(rows, titles) {
  const table = el("table", { class: "hall" });
  table.append(el("thead", {}, el("tr", {},
    el("th", { scope: "col" }, "#"), el("th", { scope: "col" }, "Supporter"), el("th", { scope: "col" }, "Rank"),
    el("th", { scope: "col" }, "Points"), el("th", { scope: "col" }, "Quests"), el("th", { scope: "col" }, "Firsts"))));
  const name = (id) => (titles[id] ? `${id} ${titles[id]}` : id);
  const body = el("tbody");
  rows.forEach((r, i) => {
    const kinds = Object.keys(POINTS).filter((k) => r.kinds[k]).map((k) => `${KIND_WORDS[k]} ${r.kinds[k]}`).join(", ");
    body.append(el("tr", {},
      el("td", {}, String(i + 1)),
      el("td", {}, person(r)),
      el("td", {}, el("span", { class: "rank rank-" + r.rank.toLowerCase() }, r.rank)),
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
  const reports = reportsBy(hall.awards);
  const open = groups(quests, "open", firsts, reports);
  fill("quests", open.length ? open : [el("p", { class: "note" }, "No open quests right now. Check back after the next update.")]);
  fill("jump", jumpNav(quests));
  // the game's quest log: said only once a release has it (quests.json "logSince")
  const since = logSince(quests);
  for (const node of document.querySelectorAll(".log-since")) node.textContent = since;
  for (const node of document.querySelectorAll(".log-only")) node.hidden = since === "";
  const soon = groups(quests, "soon", firsts, reports);
  document.getElementById("future").hidden = soon.length === 0;
  fill("quests-soon", soon);

  fill("ranks", RANKS.slice().reverse().map((r) =>
    el("li", {}, el("span", { class: "rank rank-" + r.title.toLowerCase() }, r.title), ` from ${r.min} ${r.min === 1 ? "point" : "points"}`)));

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

  // a link straight to a quest (quests.html#Q-12) lands on it once the cards exist
  const target = location.hash && document.getElementById(decodeURIComponent(location.hash.slice(1)));
  if (target) target.scrollIntoView();
}

main();
