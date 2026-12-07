// The playtest quests and the Hall of supporters (site/js/quests.js) against the site's own data files, and the
// Diagnostics issue form's quest list against the open quests. Runs in CI (the Pages workflow), like the decoder's.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { POINTS, check, tally, firstBy, byQuest } from "../../site/js/quests.js";

const read = (path) => readFile(new URL(`../../${path}`, import.meta.url), "utf8");
const data = async (name) => JSON.parse(await read(`site/data/${name}.json`));

test("the site's quest and hall files are sound", async () => {
  assert.deepEqual(check(await data("quests"), await data("hall")), []);
});

test("the Diagnostics form lists exactly the open quests, by id and title", async () => {
  const form = await read(".github/ISSUE_TEMPLATE/diagnostics.yml");
  const listed = [...form.matchAll(/^\s*- "(Q-\d+) ([^"]+)"\s*$/gm)].map((m) => `${m[1]} ${m[2]}`);
  const open = (await data("quests")).quests.filter((q) => q.status === "open").map((q) => `${q.id} ${q.title}`);
  assert.deepEqual(listed, open);
  assert.match(form, /- "None: a check we asked for"/);
  assert.match(form, /- label: List me in the Hall of supporters/);
});

test("points are 3 for a new insight, 1 for a confirmation, 5 for a bug", () => {
  assert.deepEqual({ ...POINTS }, { new: 3, confirm: 1, bug: 5 });
});

const QUESTS = {
  quests: [
    { id: "Q-1", title: "A", status: "open", who: "x", why: "y", steps: ["s"] },
    { id: "Q-2", title: "B", status: "done", who: "x", why: "y", steps: ["s"] },
    { id: "Q-10", title: "C", status: "open", who: "x", why: "y", steps: ["s"] },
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
    ],
    mentions: [{ handle: "ok", date: "2026-12-10" }],
  };
  const errs = check(QUESTS, hall);
  for (const bit of ["not a GitHub user name", "one of the two", "kind must be", "no quest Q-9", "issue must be",
    "YYYY-MM-DD", "needs a note", "already has a first", "needs what it is for"]) {
    assert.ok(errs.some((e) => e.includes(bit)), `expected an error with "${bit}" in ${JSON.stringify(errs)}`);
  }
  assert.deepEqual(check(QUESTS, { awards: [], mentions: [] }), []);
  const dup = { quests: [...QUESTS.quests, { ...QUESTS.quests[0] }] };
  assert.ok(check(dup, { awards: [], mentions: [] }).some((e) => e.includes("listed twice")));
});
