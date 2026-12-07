// The report helper page: paste, decode in the browser (hcreport.js), show what the report holds, then copy it and
// open a GitHub form. Nothing is sent anywhere; the forms get only a title, the player's note and the version in the link
// (a report is far longer than a link can carry, so the player pastes it).
import { decodeReport, summarize, issueTitle, ReportError } from "./hcreport.js";
import { fromReport } from "./quests.js";

const REPO = "https://github.com/ibourlakos-yolt/wow-hard-counters";
const $ = (id) => document.getElementById(id);

let current = null; // { string, body, granary }

function showError(message) {
  current = null;
  $("result").hidden = true;
  $("error-text").textContent = message;
  $("error").hidden = false;
}

// The site's quest list, fetched once and only when a report names quests (a turn-in from the game's quest log).
let questList = null;
async function quests() {
  if (questList) return questList;
  try {
    const res = await fetch("data/quests.json", { cache: "no-cache" });
    if (res.ok) questList = await res.json();
  } catch { /* offline: the quests show by number alone */ }
  return questList;
}

// A turn-in: say which quests the report names, and make the diagnostics form the first button.
async function renderTurnIn(r) {
  const named = Array.isArray(r.body.quests) && r.body.quests.length > 0;
  $("turnin").hidden = !named;
  $("copy-diag").classList.toggle("secondary", !named);
  $("copy-bug").classList.toggle("secondary", named);
  if (!named) return;
  const list = $("turnin-list");
  list.replaceChildren();
  const known = await quests();
  if (current !== r) return;                       // another report was read meanwhile
  const rows = known ? fromReport(r.body, known) : r.body.quests.map((q) => ({ id: String(q.id), title: "", note: null }));
  for (const q of rows) {
    const li = document.createElement("li");
    const name = document.createElement("strong");
    name.textContent = q.title ? `${q.id} ${q.title}` : q.id;
    li.append(name);
    if (q.note) li.append(" " + q.note);
    list.append(li);
  }
}

function render(r) {
  current = r;
  $("error").hidden = true;
  $("status").textContent = "";

  const note = $("note");
  note.hidden = r.body.note == null;
  note.textContent = r.body.note == null ? "" : `“${r.body.note}”`;

  const holds = $("holds");
  holds.replaceChildren();
  const lines = summarize(r.body);
  for (const l of lines) {
    const li = document.createElement("li");
    li.textContent = l.text;
    if (l.flag) li.className = l.flag;
    holds.append(li);
  }
  $("private").hidden = !lines.some((l) => l.flag === "private");
  renderTurnIn(r);

  const shown = { ...r.body };
  if (r.granary) shown.granary = "(the storage report, below)";
  $("full").textContent = JSON.stringify(shown, null, 2);
  $("granary-box").hidden = !r.granary && !r.granaryError;
  $("granary").textContent = r.granary ? JSON.stringify(r.granary, null, 2) : (r.granaryError || "");

  $("result").hidden = false;
  $("result").scrollIntoView({ behavior: "smooth", block: "start" });
}

async function read() {
  const text = $("paste").value;
  if (!text.trim()) { showError("Paste your report in the box first."); return; }
  try {
    render(await decodeReport(text));
  } catch (e) {
    showError(e instanceof ReportError ? e.message : `Something unexpected went wrong reading it: ${e}`);
  }
}

// Copy through a selected hidden text box: synchronous, so it happens inside the click, while the page still has
// focus (the form's tab takes focus the moment it opens, and the async clipboard refuses an unfocused page).
function copySync(text) {
  const ta = document.createElement("textarea");
  ta.value = text;
  ta.setAttribute("readonly", "");
  ta.style.position = "fixed";
  ta.style.opacity = "0";
  document.body.append(ta);
  ta.select();
  let ok = false;
  try { ok = document.execCommand("copy"); } catch { ok = false; }
  ta.remove();
  return ok;
}

async function copy() {
  if (!current) return false;
  if (copySync(current.string)) return true;
  try {
    await navigator.clipboard.writeText(current.string);
    return true;
  } catch {
    return false;
  }
}

function formLink(template) {
  const b = current.body;
  const p = new URLSearchParams({ template });
  // the title is always filled in: nobody should have to think one up to post a report
  p.set("title", issueTitle(template, b));
  if (template === "bug.yml" && b.note) p.set("what", b.note);
  if (b.hc) p.set("version", String(b.hc));
  return `${REPO}/issues/new?${p}`;
}

async function copyAndOpen(template) {
  // copy first, while this page has focus; then open the form (still inside the click, so no pop-up blocker)
  const ok = await copy();
  // (no "noopener" feature: with it window.open returns null, and a blocked tab can't be told from an open one)
  const tab = template ? window.open(formLink(template), "_blank") : null;
  if (tab) tab.opener = null;
  $("status").textContent = ok
    ? (template ? "Copied. Paste it into the form's report box with Ctrl+V." : "Copied.")
    : "Couldn't copy automatically: select the text in the box above and press Ctrl+C.";
  if (template && !tab) $("status").textContent += " (Your browser blocked the new tab: allow pop-ups for this page.)";
}

$("read").addEventListener("click", read);
$("paste").addEventListener("paste", () => setTimeout(read, 0));
$("clear").addEventListener("click", () => {
  $("paste").value = "";
  $("result").hidden = true;
  $("error").hidden = true;
  current = null;
  $("paste").focus();
});
$("copy-bug").addEventListener("click", () => copyAndOpen("bug.yml"));
$("copy-diag").addEventListener("click", () => copyAndOpen("diagnostics.yml"));
$("copy").addEventListener("click", () => copyAndOpen(null));
