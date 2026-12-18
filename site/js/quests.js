// Playtest quests, the Hall of supporters and the Hall of legends: the rules for their two data files, apart from
// the page so CI can test them (tests/site/quests.test.mjs). The files are site/data/quests.json and
// site/data/hall.json, edited by hand when a turned-in report has been read: every award is a line in hall.json, so
// git keeps the history. Nothing here talks to the network.
//
// A quest is "soon" (announced: its check hasn't shipped), "open" (turn it in) or "retired" (removed: we know
// enough, or the feature changed). Quests are never deleted and ids never reused. Every report that teaches us
// something earns points, not only the first; the first finisher of a quest also gets an honorable mention. Points
// earned on open quests (and bugs found outside a quest) make the Hall of supporters; when a quest retires, the
// points earned on it move to the Hall of legends, for good.
//
// The rules an award must keep (check() below refuses a hall.json that breaks them, in CI):
//   - nobody on the team scores (hall.json "team": GitHub names);
//   - one person earns at most MAX_PER_QUEST quest awards (new or confirm) on one quest: other setups count, the
//     same thing sent again doesn't; bugs aren't capped, each needs its issue;
//   - a report is one person's: the same report (its checksum, the eight letters after "d:" in the string) can't
//     earn points for two people;
//   - "first" goes to the earliest award on a quest, and it can be an unnamed one ("anon": true: the report earned
//     its points, the player didn't ask to be listed). Unnamed awards count for the quest, never for a Hall.
// In game (Hard Counters newer than 0.5.0-beta6) a quest accepted in the quest log is named in the report itself:
// body.quests, read by fromReport() for the Check a report page.

/** Points for each kind of award. */
export const POINTS = Object.freeze({ new: 3, confirm: 1, bug: 5 });

/** How each kind reads on the page. */
export const KIND_WORDS = Object.freeze({
  new: "New insight",
  confirm: "Confirmed",
  bug: "Bug found",
});

/** Where a quest's answer shows: in the report, in what the player tells us, or both. */
export const PROOF_WORDS = Object.freeze({
  report: "Your report shows it",
  you: "Tell us what you saw",
  both: "Your report, and what you saw",
});

export const STATUSES = Object.freeze(["soon", "open", "retired"]);

/** What a quest can need ticked in the game's Packs tab, and how each reads. The game's list: Core/Quests.lua. */
export const NEEDS_WORDS = Object.freeze({
  diagnostics: "Diagnostics",
  traveler: "Traveler",
  farmer: "Farmer",
  stats: "Character Stats",
});

/** At most this many quest awards (new or confirm) for one person on one quest. */
export const MAX_PER_QUEST = 3;

/** Ranks in the Halls, by points: thanks with a name on it, nothing more. Highest first. */
export const RANKS = Object.freeze([
  Object.freeze({ min: 30, title: "Chronicler" }),
  Object.freeze({ min: 15, title: "Trailblazer" }),
  Object.freeze({ min: 5, title: "Pathfinder" }),
  Object.freeze({ min: 1, title: "Scout" }),
]);

/** The rank for a number of points ("Scout" from the first point). */
export function rank(points) {
  for (const r of RANKS) if (points >= r.min) return r.title;
  return "";
}

const QUEST_ID = /^Q-[1-9][0-9]*$/;
const CATEGORY_ID = /^[a-z][a-z-]*$/;
// GitHub's rule for user names: letters, digits and single hyphens, not at either end, at most 39 characters
const HANDLE = /^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$/;
const DATE = /^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/;
const CHECKSUM = /^[0-9a-f]{8}$/;
// a tracker's id in the game: its pack's namespace, a colon, its name ("hctravel:distance")
const TRACKER_ID = /^[a-z][a-z0-9]*:[a-z][a-z0-9.]*$/;

/**
 * The first version of Hard Counters with the quest log in it, or "" while no release has it. The page says
 * nothing of /hc quests until then: a command nobody can type is no help (quests.json "logSince").
 */
export function logSince(quests) {
  return typeof quests?.logSince === "string" ? quests.logSince.trim() : "";
}

const text = (v) => typeof v === "string" && v.trim() !== "";

/** "Q-12" sorts after "Q-9". */
export function byQuest(a, b) {
  return Number(a.slice(2)) - Number(b.slice(2));
}

/** The person an award or mention is for: a GitHub user name, or a name they chose (testers without GitHub). */
export function who(entry) {
  if (entry && entry.anon === true) return null;
  if (entry && typeof entry.handle === "string") return { key: "gh:" + entry.handle.toLowerCase(), handle: entry.handle };
  if (entry && typeof entry.name === "string") return { key: "name:" + entry.name.toLowerCase(), name: entry.name };
  return null;
}

function checkWho(entry, at, errs, mayBeAnon) {
  const hasHandle = entry.handle !== undefined, hasName = entry.name !== undefined;
  if (mayBeAnon && entry.anon !== undefined) {
    if (entry.anon !== true) errs.push(`${at}: anon is true or left out`);
    else if (hasHandle || hasName) errs.push(`${at}: an unnamed award has no handle and no name`);
    return;
  }
  if (hasHandle === hasName) { errs.push(`${at}: give a handle or a name, one of the two`); return; }
  if (hasHandle && !HANDLE.test(String(entry.handle))) errs.push(`${at}: "${entry.handle}" is not a GitHub user name`);
  if (hasName && !(text(entry.name) && entry.name.length <= 40)) errs.push(`${at}: the name must be 1 to 40 characters`);
}

/** What is wrong with the two data files, one sentence each; an empty list when they are sound. */
export function check(quests, hall) {
  const errs = [];
  const cats = new Set();
  for (const [i, c] of (quests?.categories ?? []).entries()) {
    const at = `category ${c?.id ?? i + 1}`;
    if (!CATEGORY_ID.test(c?.id ?? "")) errs.push(`${at}: the id must be lower-case words with hyphens`);
    else if (cats.has(c.id)) errs.push(`${at}: listed twice`);
    cats.add(c?.id);
    if (!text(c?.title) || !text(c?.blurb)) errs.push(`${at}: needs a title and a blurb`);
  }
  if (!cats.size) errs.push("quests.json needs a categories list");
  if (quests?.logSince !== undefined && typeof quests.logSince !== "string") {
    errs.push('quests.json: logSince is the first version with the quest log ("0.5.0-beta7"), or "" until one is out');
  }

  const status = {};
  if (!quests || !Array.isArray(quests.quests)) errs.push("quests.json needs a quests list");
  for (const [i, q] of (quests?.quests ?? []).entries()) {
    const at = `quest ${q?.id ?? i + 1}`;
    if (!QUEST_ID.test(q?.id ?? "")) errs.push(`${at}: the id must look like Q-1`);
    else if (status[q.id]) errs.push(`${at}: listed twice`);
    if (!STATUSES.includes(q?.status)) errs.push(`${at}: status must be ${STATUSES.join(", ")}`);
    if (q?.id) status[q.id] = q.status ?? "?";
    if (!cats.has(q?.category)) errs.push(`${at}: no category ${q?.category}`);
    if (!text(q?.title)) errs.push(`${at}: needs a title`);
    if (q?.status !== "retired") {
      for (const field of ["who", "why"]) if (!text(q?.[field])) errs.push(`${at}: needs a ${field}`);
      if (!Object.hasOwn(PROOF_WORDS, q?.proof)) errs.push(`${at}: proof must be ${Object.keys(PROOF_WORDS).join(", ")}`);
      if (!(Array.isArray(q?.steps) && q.steps.length && q.steps.every(text))) errs.push(`${at}: needs steps`);
      if (!(Number.isInteger(q?.rev) && q.rev > 0)) errs.push(`${at}: rev must be a number from 1 (add 1 when the steps change)`);
      if (!(Array.isArray(q?.needs) && q.needs.every((n) => Object.hasOwn(NEEDS_WORDS, n)))) {
        errs.push(`${at}: needs must list ${Object.keys(NEEDS_WORDS).join(", ")} (or nothing)`);
      } else if (q.proof !== "you" && !q.needs.includes("diagnostics")) {
        errs.push(`${at}: a quest the report shows needs diagnostics`);
      }
      if (q.status === "open" && !(Number.isInteger(q.minutes) && q.minutes > 0)) errs.push(`${at}: an open quest says how many minutes it takes`);
      if (q.trackers !== undefined && !(Array.isArray(q.trackers) && q.trackers.length && q.trackers.every((t) => TRACKER_ID.test(String(t))))) {
        errs.push(`${at}: trackers must list tracker ids like hcfarm:fishing (or be left out)`);
      }
    }
    if (q?.stop !== undefined && !text(q.stop)) errs.push(`${at}: an empty stop line`);
  }

  if (!hall || !Array.isArray(hall.awards) || !Array.isArray(hall.mentions)) {
    errs.push("hall.json needs an awards list and a mentions list");
  }
  const team = new Set();
  for (const h of hall?.team ?? []) {
    if (!HANDLE.test(String(h))) errs.push(`team: "${h}" is not a GitHub user name`);
    team.add(String(h).toLowerCase());
  }
  const firsts = new Set();
  const earliest = {}, perQuest = new Map(), reports = new Map();
  for (const a of hall?.awards ?? []) {
    if (a?.quest !== undefined && DATE.test(a?.date ?? "") && !(earliest[a.quest] <= a.date)) earliest[a.quest] = a.date;
  }
  for (const [i, a] of (hall?.awards ?? []).entries()) {
    const at = `award ${i + 1}`;
    checkWho(a ?? {}, at, errs, true);
    const id = who(a);
    if (id?.handle && team.has(id.handle.toLowerCase())) errs.push(`${at}: ${id.handle} is on the team, and the team doesn't score`);
    if (a?.kind === "bug" && a?.issue === undefined) errs.push(`${at}: a bug award needs its issue`);
    if (id && a?.quest !== undefined && (a.kind === "new" || a.kind === "confirm")) {
      const key = `${id.key} ${a.quest}`;
      perQuest.set(key, (perQuest.get(key) ?? 0) + 1);
      if (perQuest.get(key) === MAX_PER_QUEST + 1) errs.push(`${at}: more than ${MAX_PER_QUEST} quest awards for one person on ${a.quest}`);
    }
    if (a?.report !== undefined) {
      if (!CHECKSUM.test(String(a.report))) errs.push(`${at}: report is the checksum in the report string, eight letters of 0-9 a-f`);
      else {
        // an unnamed player is one owner per report: their one report may cover several quests
        const owner = id ? id.key : "unnamed";
        if (reports.has(a.report) && reports.get(a.report) !== owner) errs.push(`${at}: report ${a.report} already earned points for someone else`);
        else reports.set(a.report, owner);
      }
    }
    if (!Object.hasOwn(POINTS, a?.kind)) errs.push(`${at}: kind must be one of ${Object.keys(POINTS).join(", ")}`);
    if (a?.quest !== undefined) {
      if (!status[a.quest]) errs.push(`${at}: no quest ${a.quest}`);
      else if (status[a.quest] === "soon") errs.push(`${at}: ${a.quest} hasn't opened yet`);
    }
    if (a?.issue !== undefined && !(Number.isInteger(a.issue) && a.issue > 0)) errs.push(`${at}: issue must be a number`);
    if (!DATE.test(a?.date ?? "")) errs.push(`${at}: the date must be YYYY-MM-DD`);
    if (!text(a?.note)) errs.push(`${at}: needs a note on what it showed`);
    if (a?.first !== undefined && a.first !== true) errs.push(`${at}: first is true or left out`);
    if (a?.first) {
      if (a.quest === undefined) errs.push(`${at}: first needs a quest`);
      else if (firsts.has(a.quest)) errs.push(`${at}: ${a.quest} already has a first`);
      else if (DATE.test(a.date ?? "") && earliest[a.quest] < a.date) errs.push(`${at}: first goes to the earliest award on ${a.quest}`);
      firsts.add(a.quest);
    }
  }
  for (const [i, m] of (hall?.mentions ?? []).entries()) {
    const at = `mention ${i + 1}`;
    checkWho(m ?? {}, at, errs);
    if (!text(m?.for)) errs.push(`${at}: needs what it is for`);
    if (!DATE.test(m?.date ?? "")) errs.push(`${at}: the date must be YYYY-MM-DD`);
  }
  return errs;
}

/**
 * One row per supporter, most points first; on equal points, whoever got there first (the earlier last award), then
 * by name. Each row: who, points, the quests they took part in, the quests they finished first, and how many awards
 * of each kind, and their rank. Every award counts, first or not; unnamed awards (anon) are in no row.
 */
export function tally(awards) {
  const rows = new Map();
  for (const a of awards ?? []) {
    const id = who(a);
    if (!id || !Object.hasOwn(POINTS, a.kind)) continue;
    let r = rows.get(id.key);
    if (!r) {
      r = { ...id, points: 0, quests: new Set(), firsts: new Set(), kinds: { new: 0, confirm: 0, bug: 0 }, last: a.date };
      rows.set(id.key, r);
    }
    r.points += POINTS[a.kind];
    r.kinds[a.kind] += 1;
    if (a.quest) r.quests.add(a.quest);
    if (a.first && a.quest) r.firsts.add(a.quest);
    if (a.date > r.last) r.last = a.date;
  }
  const label = (r) => (r.handle ?? r.name).toLowerCase();
  return [...rows.values()]
    .map(({ key, ...r }) => ({ ...r, rank: rank(r.points), quests: [...r.quests].sort(byQuest), firsts: [...r.firsts].sort(byQuest) }))
    .sort((x, y) => y.points - x.points || (x.last < y.last ? -1 : x.last > y.last ? 1 : 0) || (label(x) < label(y) ? -1 : 1));
}

/**
 * The two halls: awards on retired quests make the Hall of legends, the rest (open quests, and bugs found outside a
 * quest) the Hall of supporters. A person can be in both.
 */
export function halls(quests, awards) {
  const retired = new Set((quests?.quests ?? []).filter((q) => q.status === "retired").map((q) => q.id));
  const legend = (a) => a.quest !== undefined && retired.has(a.quest);
  return {
    supporters: tally((awards ?? []).filter((a) => !legend(a))),
    legends: tally((awards ?? []).filter(legend)),
  };
}

/** Who finished each quest first, by quest id: the person, or { anon: true } for one who didn't ask to be listed. */
export function firstBy(awards) {
  const out = {};
  for (const a of awards ?? []) if (a.first && a.quest && !out[a.quest]) out[a.quest] = who(a) ?? { anon: true };
  return out;
}

/** How many awards each quest has drawn so far, by quest id (named or not). */
export function reportsBy(awards) {
  const out = {};
  for (const a of awards ?? []) if (a.quest) out[a.quest] = (out[a.quest] ?? 0) + 1;
  return out;
}

/**
 * The quests a decoded report says it is for (body.quests, written by the game's quest log), each matched against
 * the site's list: [{ id, title, status, note }]. status is the quest's, or "unknown" for an id the site doesn't
 * have; note says what the player should know (a retired quest, a quest whose steps changed since, one not open).
 */
export function fromReport(body, quests) {
  const list = Array.isArray(body?.quests) ? body.quests : [];
  const byId = new Map((quests?.quests ?? []).map((q) => [q.id, q]));
  const out = [], seen = new Set();
  for (const e of list) {
    const id = typeof e?.id === "string" ? e.id : "";
    if (!QUEST_ID.test(id) || seen.has(id)) continue;
    seen.add(id);
    const q = byId.get(id);
    let note = null;
    if (!q) note = "We don't know this quest: check its number on the Quests page.";
    else if (q.status === "retired") note = "This quest has retired: we know enough, and a report on it earns nothing new. Everyone who earned points on it is in the Hall of legends.";
    else if (q.status === "soon") note = "This quest isn't open yet.";
    else if (Number.isInteger(e.rev) && e.rev > 0 && e.rev !== q.rev) note = "This quest's steps changed since your version of Hard Counters: read them again on the Quests page.";
    out.push({ id, title: q ? q.title : "", status: q ? q.status : "unknown", note });
  }
  return out;
}

/** The quests of one status, grouped by category in the file's order: [{ category, quests }], empty groups left out. */
export function byCategory(quests, status) {
  return (quests?.categories ?? [])
    .map((category) => ({
      category,
      quests: (quests.quests ?? []).filter((q) => q.category === category.id && q.status === status)
        .sort((a, b) => byQuest(a.id, b.id)),
    }))
    .filter((g) => g.quests.length);
}

/** The open quests in the order the issue form lists them: by category, then by id. */
export function formOrder(quests) {
  return byCategory(quests, "open").flatMap((g) => g.quests.map((q) => `${q.id} ${q.title}`));
}
