// The site's report decoder (site/js/hcreport.js) against reports the addon itself built.
// Runs in CI (the Pages workflow), on the Node that GitHub's runner already has; nothing to install on this computer.
// Fixtures: tests/site/make_fixtures.lua (in WSL) builds each report with ns.BuildReport and writes the body next
// to it as JSON; the decoder must give back exactly that body, and the storage report inside it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import {
  adler32, base64Decode, cborDecode, decodeReport, findReport, summarize, issueTitle, ReportError,
} from "../../site/js/hcreport.js";

const fixture = (name, ext) => readFile(new URL(`./fixtures/${name}.${ext}`, import.meta.url), "utf8");
const bytes = (...b) => new Uint8Array(b);

for (const name of ["plain", "full", "quest"]) {
  test(`decodes the ${name} report exactly as the addon built it`, async () => {
    const expected = JSON.parse(await fixture(name, "json"));
    const r = await decodeReport(await fixture(name, "txt"));
    assert.deepEqual(r.body, expected.body);
    assert.deepEqual(r.granary, expected.granary);
    assert.equal(r.granaryError, null);
    assert.ok(r.string.startsWith("!HCReport:1!d:") && r.string.endsWith("!End:HCReport:1!"));
  });
}

test("the summary says what the game's Problems & Feedback tab says, and flags the name", async () => {
  const full = await decodeReport(await fixture("full", "txt"));
  const lines = summarize(full.body).map((l) => l.text);
  assert.equal(lines[0], "Your note on what went wrong");
  assert.ok(lines.includes("Your class: MAGE"));
  assert.ok(lines.includes("Your addon list (2 addons)"));
  assert.ok(lines.some((l) => l.startsWith("Diagnostics: 2 API checks, 2 game events")));
  assert.deepEqual(summarize(full.body).filter((l) => l.flag === "private").map((l) => l.text), ["Your character: Tester-Test"]);
  const plain = summarize((await decodeReport(await fixture("plain", "txt"))).body).map((l) => l.text);
  assert.ok(plain.includes("No character name, realm or class"));
  assert.ok(plain.includes("No addon list"));
});

// (0.7) runs became bookmarks, and the timeline has its own line: the game's words (Core/Report.lua ReportSummary)
test("the summary counts bookmarks and names the timeline", () => {
  const lines = summarize({ hc: "0.7.0", packs: [{ name: "a" }, { name: "b" }], counters: 3,
    bookmarks: { kept: 2 }, marks: { lines: 7 } }).map((l) => l.text);
  assert.ok(lines.includes("2 packs, 3 counters, 2 bookmarks (no amounts)"));
  assert.ok(lines.includes("Your timeline: 7 lines by kind, how long drawing one takes, and what it could not explain (counts, no amounts)"));
  assert.ok(summarize({ hc: "0.7.0" }).some((l) => l.text === "0 packs, 0 counters, 0 bookmarks (no amounts)"));
});

test("a quest turn-in names its quests, in the order they were accepted, with what fired since", async () => {
  const { body } = await decodeReport(await fixture("quest", "txt"));
  assert.deepEqual(body.quests.map((q) => q.id), ["Q-9", "Q-12"]);
  assert.ok(body.quests[0].t < body.quests[1].t);
  assert.equal(body.quests[0].seen, undefined);
  assert.deepEqual(body.quests[1].seen, { "hctravel:taxi": 1, "hc:money": 3 });
  const lines = summarize(body).map((l) => l.text);
  assert.ok(lines.includes("Playtest quests you accepted: Q-9, Q-12 (and how often each tracker fired since: counts only)"));
});

// GitHub won't post an issue without a title: the checker's link always carries one, and each form has a default
test("the issue's title is filled in: the note, the quests, or what kind of report it is", async () => {
  const quest = (await decodeReport(await fixture("quest", "txt"))).body;
  assert.equal(issueTitle("diagnostics.yml", quest), `Quest turn-in: Q-9, Q-12 (${quest.hc}, mage)`);
  assert.equal(issueTitle("bug.yml", quest), `Bug report (${quest.hc}, mage)`);
  const full = (await decodeReport(await fixture("full", "txt"))).body;
  assert.equal(issueTitle("bug.yml", full), full.note.length > 80 ? full.note.slice(0, 77) + "..." : full.note);
  assert.equal(issueTitle("diagnostics.yml", full), `Diagnostics report (${full.hc}, mage)`);
  assert.equal(issueTitle("bug.yml", { note: "x".repeat(200) }).length, 80);
  assert.equal(issueTitle("bug.yml", { note: "   " }), "Bug report");
  assert.equal(issueTitle("diagnostics.yml", {}), "Diagnostics report");
  assert.equal(issueTitle("diagnostics.yml", null), "Diagnostics report");
  // only what looks like a quest number goes into a link, once each, six at most
  const odd = { hc: "0.5.0", who: { class: "<b>" }, quests: [{ id: "Q-3" }, { id: "Q-3" }, { id: "<script>" }, null, { id: "Q-0" },
    ...[11, 12, 13, 14, 15, 16, 17].map((n) => ({ id: `Q-${n}` }))] };
  assert.equal(issueTitle("diagnostics.yml", odd), "Quest turn-in: Q-3, Q-11, Q-12, Q-13, Q-14, Q-15 (0.5.0)");
  for (const file of [".github/ISSUE_TEMPLATE/bug.yml", ".github/ISSUE_TEMPLATE/diagnostics.yml", ".github/DISCUSSION_TEMPLATE/feedback.yml"]) {
    const form = await readFile(new URL(`../../${file}`, import.meta.url), "utf8");
    assert.match(form, /^title: "[^"]{8,}"\s*$/m, `${file} needs a default title`);
  }
});

test("a report wrapped over several lines still decodes", async () => {
  const text = await fixture("full", "txt");
  const wrapped = text.replace(/(.{60})/g, "$1\n");
  const r = await decodeReport(wrapped);
  assert.equal(r.body.note, JSON.parse(await fixture("full", "json")).body.note);
});

test("says what is wrong with a bad paste", async () => {
  const text = await fixture("full", "txt");
  const str = findReport(text);
  const code = async (t) => {
    try { await decodeReport(t); } catch (e) { assert.ok(e instanceof ReportError, String(e)); return e.code; }
    return "decoded";
  };
  assert.equal(await code("hello"), "missing");
  assert.equal(await code(str.slice(0, -20)), "truncated");
  assert.equal(await code(str.replace("!HCReport:1!", "!HCReport:2!")), "version");
  // one letter changed in the middle: Deflate or the checksum catches it
  const mid = str.indexOf(":", 15) + 40;
  const flipped = str.slice(0, mid) + (str[mid] === "A" ? "B" : "A") + str.slice(mid + 1);
  assert.ok(["inflate", "checksum", "cbor"].includes(await code(flipped)));
  assert.equal(await code(str.replace(/^(!HCReport:1!d:)[0-9a-f]{8}/, "$100000000")), "checksum");
  assert.equal(await code(str.replace(/:([A-Za-z0-9+/]{4})/, ":$1*")), "header");
});

test("Adler-32 and Base64 match LibGranaryDB's", () => {
  assert.equal(adler32(new TextEncoder().encode("Wikipedia")), "11e60398");
  assert.equal(adler32(new Uint8Array(0)), "00000001");
  assert.deepEqual(base64Decode("aGk="), bytes(104, 105));
  assert.throws(() => base64Decode("aGk"), ReportError);
  assert.throws(() => base64Decode("a-k="), ReportError);
});

test("CBOR: the forms the game's own encoder may use", () => {
  assert.equal(cborDecode(bytes(0xf9, 0x3c, 0x00)), 1); // half float
  assert.equal(cborDecode(bytes(0xf9, 0xc4, 0x00)), -4);
  assert.equal(cborDecode(bytes(0xfa, 0x3e, 0x80, 0x00, 0x00)), 0.25); // single float
  assert.equal(cborDecode(bytes(0x3a, 0x00, 0x01, 0x00, 0x00)), -65537); // negative, 4-byte
  assert.equal(cborDecode(bytes(0x1b, 0, 0, 0, 1, 0, 0, 0, 0)), 4294967296); // 8-byte unsigned
  assert.equal(cborDecode(bytes(0x43, 0x61, 0x62, 0x63)), "abc"); // byte string reads as text, as in Lua
  assert.deepEqual(cborDecode(bytes(0x9f, 0x01, 0x02, 0xff)), [1, 2]); // indefinite array
  assert.deepEqual(cborDecode(bytes(0xbf, 0x61, 0x61, 0x01, 0xff)), { a: 1 }); // indefinite map
  assert.equal(cborDecode(bytes(0x7f, 0x62, 0x61, 0x62, 0x61, 0x63, 0xff)), "abc"); // indefinite string
  assert.equal(cborDecode(bytes(0xc1, 0x1a, 0x5f, 0x5e, 0x10, 0x00)), 1600000000); // tag skipped
  assert.deepEqual(cborDecode(bytes(0xa1, 0x19, 0x05, 0x95, 0x02)), { 1429: 2 }); // number key
  assert.equal(cborDecode(bytes(0xf6)), null);
});

test("CBOR: refuses what LibGranaryDB refuses", () => {
  const bad = (...b) => assert.throws(() => cborDecode(bytes(...b)), ReportError);
  bad(0xa2, 0x61, 0x61, 0x01, 0x61, 0x61, 0x02); // duplicate key
  bad(0x01, 0x02); // trailing bytes
  bad(0x62, 0x61); // cut short
  bad(0x9a, 0xff, 0xff, 0xff, 0xff); // a length the input can't hold
  bad(0xff); // a lone end marker
  bad(0xa1, 0x80, 0x01); // an array as a key
  const deep = new Uint8Array(40).fill(0x81);
  assert.throws(() => cborDecode(new Uint8Array([...deep, 0x01])), ReportError);
  // "__proto__" stays a plain key
  const o = cborDecode(bytes(0xa1, 0x69, ...new TextEncoder().encode("__proto__"), 0x01));
  assert.equal(Object.getPrototypeOf(o), Object.prototype);
  assert.equal(o["__proto__"], 1);
});
