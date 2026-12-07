// The playtest quests and the two Halls (site/js/quests.js) against the site's own data files, and the Diagnostics
// issue form's quest list against the open quests. Runs in CI (the Pages workflow), like the decoder's.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { POINTS, check, tally, halls, firstBy, byQuest, byCategory, formOrder } from "../../site/js/quests.js";

const read = (path) => readFile(new URL(`../../${path}`, import.meta.url), "utf8");
const data = async (name) => JSON.parse(await read(`site/data/${name}.json`));

test("the site's quest and hall files are sound", async () => {
  assert.deepEqual(check(await data("quests"), await data("hall")), []);
});

test("the Diagnostics form lists exactly the open quests, by category then id", async () => {
  const form = await read(".github/ISSUE_TEMPLATE/diagnostics.yml");
  const listed = [...form.matchAll(/^\s*- "(Q-\d+) ([^"]+)"\s*$/gm)].map((m) => `${m[1]} ${m[2]}`);
  assert.deepEqual(listed, formOrder(await data("quests")));
  assert.match(form, /- "None: a check we asked for"/);
  assert.match(form, /- label: List me in the Hall of supporters/);
});

test("every quest on the site sits in a category that has quests to show", async () => {
  const quests = await data("quests");
  const shown = new Set([...byCategory(quests, "open"), ...byCategory(quests, "soon"), ...byCategory(quests, "retired")]
    .flatMap((g) => g.quests.map((q) => q.id)));
  assert.equal(shown.size, quests.quests.length);
});

test("points are 3 for a new insight, 1 for a confirmation, 5 for a bug", () => {
  assert.deepEqual({ ...POINTS }, { new: 3, confirm: 1, bug: 5 });
});

const quest = (id, category, status, more) => ({ id, category, status, title: id, who: "x", why: "y", proof: "report", steps: ["s"], ...more });
const QUESTS = {
  categories: [
    { id: "roads", title: "Roads", blurb: "b" },
    { id: "boards", title: "Boards", blurb: "b" },
  ],
  quests: [
    quest("Q-1", "boards", "open"),
    quest("Q-2", "roads", "retired"),
    quest("Q-10", "roads", "open"),
    quest("Q-3", "roads", "open"),
    quest("Q-4", "boards", "soon"),
  ],
};
const award = (o) => ({ date: "2026-12-10", note: "n", ...o });

test("the Hall adds points per person, case-blind, most first, ties to whoever got there first", () => {
  const rows = tally([
    award({ handle: "Alice", kind: "new", quest: "Q-1", first: true, date: "2026-12-09" }),
    award({ handle: "bob", kind: "confirm", quest: "Q-1" }),
    award({ handle: "bob", kind: "confirm", quest: "Q-10", date: "2026-12-11" }),
    award({ handle: "bob", kind: "confirm", quest: "Q-2", date: "2026-12-08" }),
    award({ handle: "alice", kind: "confirm", quest: "Q-2", date: "2026-12-12" }),
    award({ name: "Kleo", kind: "new", quest: "Q-10", date: "2026-12-10" }),
    award({ handle: "carol", kind: "bug" }),
  ]);
  assert.deepEqual(rows.map((r) => [r.handle ?? r.name, r.points]), [["carol", 5], ["Alice", 4], ["Kleo", 3], ["bob", 3]]);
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
    award({ handle: "c", kind: "bug" }),
  ]);
  assert.deepEqual(supporters.map((r) => [r.handle, r.points]), [["c", 5], ["a", 1]]);
  assert.deepEqual(legends.map((r) => [r.handle, r.points, r.firsts]), [["a", 3, ["Q-2"]], ["b", 1, []]]);
  assert.deepEqual(halls(QUESTS, []), { supporters: [], legends: [] });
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

test("check catches bad data, one sentence each", () => {
  const hall = {
    awards: [
      award({ handle: "-bad-", kind: "new", quest: "Q-1" }),
      award({ handle: "ok", name: "also", kind: "new" }),
      award({ handle: "ok", kind: "gold", quest: "Q-9", issue: 0, date: "2026-13-01", note: "" }),
      award({ handle: "ok", kind: "new", quest: "Q-1", first: true }),
      award({ handle: "ok2", kind: "new", quest: "Q-1", first: true }),
      award({ handle: "ok", kind: "new", quest: "Q-4" }),
    ],
    mentions: [{ handle: "ok", date: "2026-12-10" }],
  };
  const errs = check(QUESTS, hall);
  for (const bit of ["not a GitHub user name", "one of the two", "kind must be", "no quest Q-9", "issue must be",
    "YYYY-MM-DD", "needs a note", "already has a first", "needs what it is for", "Q-4 hasn't opened yet"]) {
    assert.ok(errs.some((e) => e.includes(bit)), `expected an error with "${bit}" in ${JSON.stringify(errs)}`);
  }
  const none = { awards: [], mentions: [] };
  assert.deepEqual(check(QUESTS, none), []);
  const dup = { ...QUESTS, quests: [...QUESTS.quests, { ...QUESTS.quests[0] }] };
  assert.ok(check(dup, none).some((e) => e.includes("listed twice")));
  const bad = { ...QUESTS, quests: [quest("Q-1", "nowhere", "done", { proof: "vibes", steps: [] })] };
  const badErrs = check(bad, none);
  for (const bit of ["status must be", "no category nowhere", "proof must be", "needs steps"]) {
    assert.ok(badErrs.some((e) => e.includes(bit)), `expected an error with "${bit}" in ${JSON.stringify(badErrs)}`);
  }
  assert.ok(check({ quests: [] }, none).some((e) => e.includes("categories")));
  // a retired quest keeps only its id, category, title and status
  assert.deepEqual(check({ ...QUESTS, quests: [{ id: "Q-2", category: "roads", status: "retired", title: "Old" }] }, none), []);
});
