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

const QUEST_ID = /^Q-[1-9][0-9]*$/;
const CATEGORY_ID = /^[a-z][a-z-]*$/;
// GitHub's rule for user names: letters, digits and single hyphens, not at either end, at most 39 characters
const HANDLE = /^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$/;
const DATE = /^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/;

const text = (v) => typeof v === "string" && v.trim() !== "";

/** "Q-12" sorts after "Q-9". */
export function byQuest(a, b) {
  return Number(a.slice(2)) - Number(b.slice(2));
}

/** The person an award or mention is for: a GitHub user name, or a name they chose (testers without GitHub). */
export function who(entry) {
  if (entry && typeof entry.handle === "string") return { key: "gh:" + entry.handle.toLowerCase(), handle: entry.handle };
  if (entry && typeof entry.name === "string") return { key: "name:" + entry.name.toLowerCase(), name: entry.name };
  return null;
}

function checkWho(entry, at, errs) {
  const hasHandle = entry.handle !== undefined, hasName = entry.name !== undefined;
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
    }
    if (q?.stop !== undefined && !text(q.stop)) errs.push(`${at}: an empty stop line`);
  }

  if (!hall || !Array.isArray(hall.awards) || !Array.isArray(hall.mentions)) {
    errs.push("hall.json needs an awards list and a mentions list");
  }
  const firsts = new Set();
  for (const [i, a] of (hall?.awards ?? []).entries()) {
    const at = `award ${i + 1}`;
    checkWho(a ?? {}, at, errs);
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
 * of each kind. Every award counts, first or not.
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
    .map(({ key, ...r }) => ({ ...r, quests: [...r.quests].sort(byQuest), firsts: [...r.firsts].sort(byQuest) }))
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

/** Who finished each quest first, by quest id. */
export function firstBy(awards) {
  const out = {};
  for (const a of awards ?? []) if (a.first && a.quest && !out[a.quest]) out[a.quest] = who(a);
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
