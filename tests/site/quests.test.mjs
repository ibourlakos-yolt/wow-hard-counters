// The playtest quests and the two Halls (site/js/quests.js) against the site's own data files, the Diagnostics
// issue form's quest list against the open quests, and the game's copy of the quests (Core/QuestData.lua) against
// the site's. Runs in CI (the Pages workflow), like the decoder's.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import {
  POINTS, MAX_PER_QUEST, RANKS, rank, check, tally, halls, firstBy, reportsBy, fromReport, byQuest, byCategory, formOrder,
  logSince,
} from "../../site/js/quests.js";
import { summarize } from "../../site/js/hcreport.js";

const read = (path) => readFile(new URL(`../../${path}`, import.meta.url), "utf8");
const data = async (name) => JSON.parse(await read(`site/data/${name}.json`));

test("the site's quest and hall files are sound", async () => {
  assert.deepEqual(check(await data("quests"), await data("hall")), []);
});

// (HC-103) The playtest quests sleep while quests.json says "dormant": true. That one field decides what the tests
// below expect: while dormant, nothing outside the game shows a quest (the site's pages hide them, the Pages workflow
// leaves quests.html out, the issue form asks for none, README.md keeps its paragraph in a comment), and the form's
// quest parts wait in .github/dormant/diagnostics-quests.yml, held to the same checks as the live form. To wake
// them: set "dormant" to false, put the stashed parts back (that file says where), drop the hidden
// data-dormant="quests" attributes; these tests then say what is still asleep.
const STASH = ".github/dormant/diagnostics-quests.yml";
const exists = (path) => read(path).then(() => true, () => false);
const isDormant = async () => (await data("quests")).dormant === true;

// The quest parts of the Diagnostics form, wherever they are now: the live form when awake, the stash while dormant.
test("the Diagnostics form's quest list is exactly the open quests, by category then id, and takes several", async () => {
  const form = await read((await isDormant()) ? STASH : ".github/ISSUE_TEMPLATE/diagnostics.yml");
  const listed = [...form.matchAll(/^\s*- "(Q-\d+) ([^"]+)"\s*$/gm)].map((m) => `${m[1]} ${m[2]}`);
  assert.deepEqual(listed, formOrder(await data("quests")));
  assert.match(form, /^\s*multiple: true\s*$/m);
  assert.match(form, /- label: List me in the Hall of supporters/);
});

test("the quests' dormancy is one field, and the Pages workflow reads it the way the file writes it", async () => {
  const quests = await data("quests");
  assert.ok(quests.dormant === undefined || typeof quests.dormant === "boolean", "quests.json: dormant is true or false");
  // the workflow greps for it (no JSON tool in the step): the text must say it exactly so
  const text = await read("site/data/quests.json");
  assert.equal(/"dormant": true/.test(text), quests.dormant === true);
  const yml = await read(".github/workflows/pages.yml");
  assert.match(yml, /grep -q '"dormant": true' site\/data\/quests\.json/);
  assert.match(yml, /rm -f _site\/quests\.html _site\/js\/questspage\.js _site\/data\/hall\.json/);
  assert.match(yml, /cp -r site _site/);
  assert.match(yml, /^\s*path: _site\s*$/m);
});

test("while dormant, the live Diagnostics form asks for no quest; awake, the stash is gone", async () => {
  // (what the form shows: its YAML comments left out)
  const form = (await read(".github/ISSUE_TEMPLATE/diagnostics.yml")).replace(/^\s*#.*$/gm, "");
  if (await isDormant()) {
    assert.doesNotMatch(form, /^\s*- "Q-\d+/m, "the live form lists a quest");
    assert.doesNotMatch(form, /id: quest\b/);
    assert.doesNotMatch(form, /Hall of supporters/);
    assert.doesNotMatch(form, /quests\.html|playtest|Tell us/i);
    assert.ok(await exists(STASH), `${STASH} keeps the form's quest parts while dormant`);
  } else {
    assert.match(form, /id: quest\b/);
    assert.ok(!(await exists(STASH)), `${STASH}: its parts are back in the form; delete it`);
  }
});

/** The page without every element marked data-dormant="quests" (and what is inside it). */
function awakeOnly(html) {
  let out = html;
  for (;;) {
    const open = out.match(/<([a-z][a-z0-9]*)\b[^>]*\bdata-dormant="quests"[^>]*>/i);
    if (!open) return out;
    const tag = open[1].toLowerCase();
    const re = new RegExp(`<(/?)${tag}\\b[^>]*>`, "gi");
    re.lastIndex = open.index + open[0].length;
    let depth = 1, end = out.length;
    for (let m; depth > 0 && (m = re.exec(out));) {
      depth += m[1] ? -1 : 1;
      if (depth === 0) end = m.index + m[0].length;
    }
    out = out.slice(0, open.index) + out.slice(end);
  }
}

const PAGES = ["site/index.html", "site/report.html", "site/privacy.html"];

test("while dormant, the published pages hide every quest; awake, nothing is held back", async () => {
  const dormant = await isDormant();
  for (const page of PAGES) {
    const html = await read(page);
    const marked = [...html.matchAll(/<[a-z][a-z0-9]*\b[^>]*\bdata-dormant="quests"[^>]*>/gi)].map((m) => m[0]);
    if (!dormant) {
      assert.deepEqual(marked, [], `${page}: drop data-dormant="quests" (and its hidden) now the quests are awake`);
      continue;
    }
    assert.ok(marked.length > 0, page);
    for (const tag of marked) assert.match(tag, /\shidden[\s>]/, `${page}: ${tag} is not hidden`);
    const rest = awakeOnly(html);
    assert.doesNotMatch(rest, /quests\.html/, `${page}: a link to the Quests page outside a dormant element`);
    assert.doesNotMatch(rest, /playtest quest|Hall of supporters|>\s*Quests\s*</i, `${page}: words about the quests outside a dormant element`);
  }
  // no CSS rule may show a hidden element
  assert.match(await read("site/css/site.css"), /\[hidden\]\s*\{\s*display:\s*none\s*!important;\s*\}/);
  // nor may a script that stays published link to the page that doesn't
  if (dormant) {
    for (const js of ["site/js/report.js", "site/js/hcreport.js", "site/js/quests.js"]) {
      assert.doesNotMatch(await read(js), /quests\.html/, js);
    }
  }
});

test("while dormant, README.md links to the Quests page only inside an HTML comment", async () => {
  if (!(await isDormant())) return;
  const readme = (await read("README.md")).replace(/<!--[\s\S]*?-->/g, "");
  assert.doesNotMatch(readme, /quests\.html/, "README.md: keep the playtest quest paragraph in <!-- dormant: ... -->");
});

// "description: with Hard Counters: Diagnostics loaded" is not YAML (a second ": " in a plain value), and GitHub
// drops a form it can't parse. Main carried exactly that line from 2026-11-28 to 2026-12-07.
test("no form has a plain value with a second colon in it", async () => {
  for (const file of [".github/ISSUE_TEMPLATE/diagnostics.yml", ".github/ISSUE_TEMPLATE/bug.yml", ".github/DISCUSSION_TEMPLATE/feedback.yml"]) {
    const lines = (await read(file)).split(/\r?\n/);
    let block = -1;                                   // the indent of a "key: |" block, whose lines are free text
    for (const [i, line] of lines.entries()) {
      const indent = line.search(/\S/);
      if (indent < 0) continue;
      if (block >= 0 && indent > block) continue;
      block = -1;
      const m = line.match(/^\s*(?:- )?[\w-]+:\s+(.*)$/);
      if (!m) continue;
      const value = m[1];
      if (/^[|>]/.test(value)) { block = indent; continue; }
      if (/^["'[{]/.test(value)) continue;
      assert.ok(!/: | #/.test(value), `${file}:${i + 1}: quote this value: ${value}`);
    }
  }
});

test("every quest on the site sits in a category that has quests to show", async () => {
  const quests = await data("quests");
  const shown = new Set([...byCategory(quests, "open"), ...byCategory(quests, "soon"), ...byCategory(quests, "retired")]
    .flatMap((g) => g.quests.map((q) => q.id)));
  assert.equal(shown.size, quests.quests.length);
});

// HardCounters/Core/QuestData.lua is written from quests.json by tools\gen-quests.ps1: the two must say the same
test("the game's quest list is the site's (run tools\\gen-quests.ps1 after editing quests.json)", async () => {
  const quests = await data("quests");
  const lua = (await read("HardCounters/Core/QuestData.lua")).replace(/\r\n/g, "\n");
  assert.match(lua, new RegExp(`^  version = ${quests.version},$`, "m"));
  // the game's fonts have no arrow glyph: the generator writes ">" for the site's menu arrow
  const q = (s) => `"${s.replaceAll("▸", ">").replaceAll("\\", "\\\\").replaceAll('"', '\\"')}"`;
  const heads = [...lua.matchAll(/^    \{ id = "(Q-\d+)", category = "([a-z-]+)", title = (".*"), status = "([a-z]+)", rev = (\d+),$/gm)]
    .map((m) => ({ id: m[1], category: m[2], title: m[3], status: m[4], rev: Number(m[5]) }));
  const want = quests.quests.slice().sort((a, b) => byQuest(a.id, b.id))
    .map((x) => ({ id: x.id, category: x.category, title: q(x.title), status: x.status, rev: x.rev ?? 1 }));
  assert.deepEqual(heads, want);
  for (const x of quests.quests) {
    if (x.status === "retired") continue;
    for (const line of [x.who, x.why, ...x.steps, ...(x.stop ? [x.stop] : [])]) {
      assert.ok(lua.includes(q(line)), `${x.id}: the game's list lacks ${q(line)}`);
    }
  }
  for (const c of quests.categories) assert.ok(lua.includes(`{ id = ${q(c.id)}, title = ${q(c.title)}, blurb = ${q(c.blurb)} }`), c.id);
});

test("points are 3 for a new insight, 1 for a confirmation, 5 for a bug; ranks start at the first point", () => {
  assert.deepEqual({ ...POINTS }, { new: 3, confirm: 1, bug: 5 });
  assert.equal(rank(0), "");
  assert.equal(rank(1), "Scout");
  assert.equal(rank(5), "Pathfinder");
  assert.equal(rank(14), "Pathfinder");
  assert.equal(rank(15), "Trailblazer");
  assert.equal(rank(300), "Chronicler");
  assert.deepEqual(RANKS.map((r) => r.min), RANKS.map((r) => r.min).slice().sort((a, b) => b - a));
});

const quest = (id, category, status, more) => ({
  id, category, status, title: id, who: "x", why: "y", proof: "report", rev: 1, needs: ["diagnostics"], steps: ["s"],
  ...(status === "open" ? { minutes: 5 } : {}), ...more,
});
const QUESTS = {
  categories: [
    { id: "roads", title: "Roads", blurb: "b" },
    { id: "boards", title: "Boards", blurb: "b" },
  ],
  quests: [
    quest("Q-1", "boards", "open"),
    quest("Q-2", "roads", "retired"),
    quest("Q-10", "roads", "open"),
    quest("Q-3", "roads", "open", { rev: 2 }),
    quest("Q-4", "boards", "soon"),
  ],
};
const award = (o) => ({ date: "2026-12-10", note: "n", ...o });
const none = { awards: [], mentions: [] };

test("the Hall adds points per person, case-blind, most first, ties to whoever got there first", () => {
  const rows = tally([
    award({ handle: "Alice", kind: "new", quest: "Q-1", first: true, date: "2026-12-09" }),
    award({ handle: "bob", kind: "confirm", quest: "Q-1" }),
    award({ handle: "bob", kind: "confirm", quest: "Q-10", date: "2026-12-11" }),
    award({ handle: "bob", kind: "confirm", quest: "Q-2", date: "2026-12-08" }),
    award({ handle: "alice", kind: "confirm", quest: "Q-2", date: "2026-12-12" }),
    award({ name: "Kleo", kind: "new", quest: "Q-10", date: "2026-12-10" }),
    award({ handle: "carol", kind: "bug", issue: 7 }),
  ]);
  assert.deepEqual(rows.map((r) => [r.handle ?? r.name, r.points, r.rank]),
    [["carol", 5, "Pathfinder"], ["Alice", 4, "Scout"], ["Kleo", 3, "Scout"], ["bob", 3, "Scout"]]);
  const alice = rows[1];
  assert.deepEqual(alice.quests, ["Q-1", "Q-2"]);
  assert.deepEqual(alice.firsts, ["Q-1"]);
  assert.deepEqual(alice.kinds, { new: 1, confirm: 1, bug: 0 });
  assert.deepEqual(rows[3].quests, ["Q-1", "Q-2", "Q-10"]);
  assert.deepEqual(tally([]), []);
});

test("every report earns its points, not only the first", () => {
  const rows = tally([
    award({ handle: "a", kind: "new", quest: "Q-1", first: true }),
    award({ handle: "b", kind: "new", quest: "Q-1" }),
    award({ handle: "c", kind: "confirm", quest: "Q-1" }),
  ]);
  assert.deepEqual(rows.map((r) => [r.handle, r.points, r.firsts]), [["a", 3, ["Q-1"]], ["b", 3, []], ["c", 1, []]]);
});

test("points on a retired quest go to the Hall of legends, the rest to the Hall of supporters", () => {
  const { supporters, legends } = halls(QUESTS, [
    award({ handle: "a", kind: "new", quest: "Q-2", first: true }),
    award({ handle: "a", kind: "confirm", quest: "Q-1" }),
    award({ handle: "b", kind: "confirm", quest: "Q-2" }),
    award({ handle: "c", kind: "bug", issue: 3 }),
  ]);
  assert.deepEqual(supporters.map((r) => [r.handle, r.points]), [["c", 5], ["a", 1]]);
  assert.deepEqual(legends.map((r) => [r.handle, r.points, r.firsts]), [["a", 3, ["Q-2"]], ["b", 1, []]]);
  assert.deepEqual(halls(QUESTS, []), { supporters: [], legends: [] });
});

test("an unnamed award counts for its quest and can be the first, and is in no Hall", () => {
  const awards = [
    award({ anon: true, kind: "new", quest: "Q-1", first: true, date: "2026-12-08" }),
    award({ handle: "b", kind: "confirm", quest: "Q-1" }),
  ];
  assert.deepEqual(check(QUESTS, { awards, mentions: [] }), []);
  assert.deepEqual(tally(awards).map((r) => r.handle), ["b"]);
  assert.deepEqual(firstBy(awards), { "Q-1": { anon: true } });
  assert.deepEqual(reportsBy(awards), { "Q-1": 2 });
  assert.ok(check(QUESTS, { awards: [award({ anon: true, handle: "x", kind: "new" })], mentions: [] })
    .some((e) => e.includes("no handle and no name")));
});

test("quests group by category in the file's order, by id inside, and the form follows", () => {
  const open = byCategory(QUESTS, "open");
  assert.deepEqual(open.map((g) => [g.category.id, g.quests.map((q) => q.id)]), [["roads", ["Q-3", "Q-10"]], ["boards", ["Q-1"]]]);
  assert.deepEqual(byCategory(QUESTS, "soon").map((g) => g.category.id), ["boards"]);
  assert.deepEqual(formOrder(QUESTS), ["Q-3 Q-3", "Q-10 Q-10", "Q-1 Q-1"]);
});

test("firsts are kept per quest", () => {
  const f = firstBy([award({ handle: "a", kind: "new", quest: "Q-1", first: true }), award({ handle: "b", kind: "new", quest: "Q-2" })]);
  assert.deepEqual(f, { "Q-1": { key: "gh:a", handle: "a" } });
  assert.deepEqual(["Q-10", "Q-2", "Q-1"].sort(byQuest), ["Q-1", "Q-2", "Q-10"]);
});

test("a report that names its quests is matched against the site's list", () => {
  const body = { quests: [
    { id: "Q-1", rev: 1, t: 1 }, { id: "Q-3", rev: 1, t: 2 }, { id: "Q-2", rev: 1, t: 3 }, { id: "Q-4", rev: 1, t: 4 },
    { id: "Q-77", rev: 0, t: 5 }, { id: "Q-1", rev: 1, t: 6 }, { id: "<b>", rev: 1, t: 7 }, "junk",
  ] };
  const got = fromReport(body, QUESTS);
  assert.deepEqual(got.map((q) => [q.id, q.status, q.note === null]), [
    ["Q-1", "open", true], ["Q-3", "open", false], ["Q-2", "retired", false], ["Q-4", "soon", false], ["Q-77", "unknown", false],
  ]);
  assert.match(got[1].note, /steps changed/);
  assert.deepEqual(fromReport({}, QUESTS), []);
  assert.deepEqual(fromReport({ quests: "x" }, QUESTS), []);
  // and the checker's summary says so in the game's own words (Core/Report.lua, ns.ReportSummary)
  const lines = summarize({ hc: "0.5.0", quests: [{ id: "Q-1" }, { id: "Q-3" }] }).map((l) => l.text);
  assert.ok(lines.includes("Playtest quests you accepted: Q-1, Q-3 (and how often each tracker fired since: counts only)"));
});

test("check catches bad data, one sentence each", () => {
  const hall = {
    awards: [
      award({ handle: "-bad-", kind: "new", quest: "Q-1" }),
      award({ handle: "ok", name: "also", kind: "new" }),
      award({ handle: "ok", kind: "gold", quest: "Q-9", issue: 0, date: "2026-13-01", note: "" }),
      award({ handle: "ok", kind: "new", quest: "Q-1", first: true }),
      award({ handle: "ok2", kind: "new", quest: "Q-1", first: true }),
      award({ handle: "ok", kind: "new", quest: "Q-4" }),
      award({ handle: "ok", kind: "bug" }),
    ],
    mentions: [{ handle: "ok", date: "2026-12-10" }],
  };
  const errs = check(QUESTS, hall);
  for (const bit of ["not a GitHub user name", "one of the two", "kind must be", "no quest Q-9", "issue must be",
    "YYYY-MM-DD", "needs a note", "already has a first", "needs what it is for", "Q-4 hasn't opened yet",
    "a bug award needs its issue"]) {
    assert.ok(errs.some((e) => e.includes(bit)), `expected an error with "${bit}" in ${JSON.stringify(errs)}`);
  }
  assert.deepEqual(check(QUESTS, none), []);
  const dup = { ...QUESTS, quests: [...QUESTS.quests, { ...QUESTS.quests[0] }] };
  assert.ok(check(dup, none).some((e) => e.includes("listed twice")));
  const bad = { ...QUESTS, quests: [quest("Q-1", "nowhere", "done", { proof: "vibes", steps: [], rev: 0, needs: ["luck"] })] };
  const badErrs = check(bad, none);
  for (const bit of ["status must be", "no category nowhere", "proof must be", "needs steps", "rev must be", "needs must list"]) {
    assert.ok(badErrs.some((e) => e.includes(bit)), `expected an error with "${bit}" in ${JSON.stringify(badErrs)}`);
  }
  const more = check({ ...QUESTS, quests: [quest("Q-1", "roads", "open", { needs: [], minutes: 0 })] }, none);
  for (const bit of ["needs diagnostics", "how many minutes"]) {
    assert.ok(more.some((e) => e.includes(bit)), `expected an error with "${bit}" in ${JSON.stringify(more)}`);
  }
  assert.ok(check({ quests: [] }, none).some((e) => e.includes("categories")));
  // a retired quest keeps only its id, category, title and status
  assert.deepEqual(check({ ...QUESTS, quests: [{ id: "Q-2", category: "roads", status: "retired", title: "Old" }] }, none), []);
});

test("the award rules: the team doesn't score, caps per quest, one report one person, first is the earliest", () => {
  const errs = (awards, extra) => check(QUESTS, { awards, mentions: [], ...extra });
  assert.ok(errs([award({ handle: "Boss", kind: "new", quest: "Q-1" })], { team: ["boss"] }).some((e) => e.includes("on the team")));
  assert.deepEqual(errs([award({ handle: "guest", kind: "new", quest: "Q-1" })], { team: ["boss"] }), []);

  const many = [1, 2, 3, 4].map((d) => award({ handle: "keen", kind: "confirm", quest: "Q-1", date: `2026-12-1${d}` }));
  assert.equal(MAX_PER_QUEST, 3);
  assert.deepEqual(errs(many.slice(0, 3)), []);
  assert.ok(errs(many).some((e) => e.includes("more than 3 quest awards")));
  // other quests, and bugs, don't count toward the cap
  assert.deepEqual(errs([...many.slice(0, 3), award({ handle: "keen", kind: "confirm", quest: "Q-10" }),
    award({ handle: "keen", kind: "bug", quest: "Q-1", issue: 9 })]), []);

  const same = [award({ handle: "a", kind: "new", quest: "Q-1", report: "0a1b2c3d" }), award({ handle: "b", kind: "confirm", quest: "Q-1", report: "0a1b2c3d" })];
  assert.ok(errs(same).some((e) => e.includes("already earned points for someone else")));
  // one report can cover several quests for the same person
  assert.deepEqual(errs([same[0], award({ handle: "A", kind: "new", quest: "Q-10", report: "0a1b2c3d" })]), []);
  assert.ok(errs([award({ handle: "a", kind: "new", quest: "Q-1", report: "XYZ" })]).some((e) => e.includes("checksum")));

  const late = [award({ handle: "a", kind: "new", quest: "Q-1", date: "2026-12-09" }), award({ handle: "b", kind: "new", quest: "Q-1", first: true, date: "2026-12-10" })];
  assert.ok(errs(late).some((e) => e.includes("first goes to the earliest award")));

  // an unnamed player's one report may cover several quests; it still can't also score for a named person
  const unnamed = [award({ anon: true, kind: "new", quest: "Q-1", report: "0a1b2c3d" }), award({ anon: true, kind: "confirm", quest: "Q-10", report: "0a1b2c3d" })];
  assert.deepEqual(errs(unnamed), []);
  assert.ok(errs([...unnamed, award({ handle: "b", kind: "confirm", quest: "Q-3", report: "0a1b2c3d" })])
    .some((e) => e.includes("already earned points for someone else")));
});

test("a quest may name the trackers it needs, and the page speaks of the game's quest log only once a release has it", () => {
  const withTrackers = (trackers) => check({ ...QUESTS, quests: [quest("Q-1", "roads", "open", { trackers })] }, none);
  assert.deepEqual(withTrackers(["hcfarm:fishing", "hctravel:distance"]), []);
  for (const bad of [[], ["Fishing"], "hcfarm:fishing", ["hcfarm:"], [7]]) {
    assert.ok(withTrackers(bad).some((e) => e.includes("trackers must list")), JSON.stringify(bad));
  }
  assert.equal(logSince(QUESTS), "");
  assert.equal(logSince({ ...QUESTS, logSince: "" }), "");
  assert.equal(logSince({ ...QUESTS, logSince: " 0.5.0-beta7 " }), "0.5.0-beta7");
  assert.deepEqual(check({ ...QUESTS, logSince: "0.5.0-beta7" }, none), []);
  assert.ok(check({ ...QUESTS, logSince: 7 }, none).some((e) => e.includes("logSince")));
});

// the page: nothing of /hc quests shows until quests.json names the version that has it
test("the Quests page keeps every word about the in-game log behind logSince", async () => {
  const page = await read("site/quests.html");
  for (const m of page.matchAll(/<[^>]*>[^<]*\/hc quests[^<]*/g)) {
    const before = page.slice(0, m.index);
    const open = before.lastIndexOf('class="egg log-only"');
    assert.ok(open >= 0 && before.indexOf("</aside>", open) < 0, `"/hc quests" outside the log-only block: ${m[0].slice(0, 60)}`);
  }
  assert.match(page, /<aside class="egg log-only"[^>]*hidden>/);
  for (const m of page.matchAll(/class="log-only"[^>]*>/g)) assert.match(m[0], /hidden/);
});
