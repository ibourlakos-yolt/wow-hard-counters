// Decode a Hard Counters report (!HCReport:1!...!End:HCReport:1!) in the browser, and the storage report inside it.
// A port of tools/decode_report.lua and LibGranaryDB's Codec (adler32, strict Base64, CBOR with limits):
//   !HCReport:1!<d|n>:<adler32 of the CBOR, 8 hex>:<Base64 of (raw Deflate of) the CBOR>!End:HCReport:1!
// Nothing here talks to the network. CI tests it (tests/site/hcreport.test.mjs).

export const HC_REPORT = { name: "HCReport", prefix: "!HCReport:1!", suffix: "!End:HCReport:1!" };
export const GRANARY_REPORT = { name: "GranaryDBReport", prefix: "!GranaryDBReport:1!", suffix: "!End:GranaryDBReport:1!" };

// Wider than decode_report.lua's (10 deep, 64 KB strings, 50,000 items) so a bigger report still opens; the
// addon caps a report at 24,000 characters, so a real one never comes near these.
const LIMITS = { maxDepth: 16, maxString: 1 << 20, maxItems: 200000, maxInflated: 8 << 20 };

/** A problem with the pasted text, worded for the person who pasted it. */
export class ReportError extends Error {
  constructor(code, message) {
    super(message);
    this.name = "ReportError";
    this.code = code;
  }
}

/** Adler-32 of bytes as 8 lowercase hex digits, as LibGranaryDB's Codec.adler32 writes it. */
export function adler32(bytes) {
  let a = 1, b = 0;
  for (let i = 0; i < bytes.length; i += 1024) {
    const end = Math.min(i + 1024, bytes.length);
    for (let k = i; k < end; k++) { a += bytes[k]; b += a; }
    a %= 65521; b %= 65521;
  }
  return ((b * 65536 + a) >>> 0).toString(16).padStart(8, "0");
}

/** Strict Base64 (standard alphabet, '=' padding): anything outside the alphabet fails. */
export function base64Decode(text) {
  if (text.length % 4 !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(text)) {
    throw new ReportError("base64", "The report's text is damaged (it has letters a report never has). Copy it again from the game.");
  }
  const bin = atob(text);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function inflateRaw(bytes) {
  let stream;
  try {
    stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
  } catch {
    throw new ReportError("browser", "This browser can't unpack reports. Try a current Chrome, Edge, Firefox or Safari.");
  }
  const chunks = [];
  let total = 0;
  try {
    for await (const chunk of stream) {
      total += chunk.length;
      if (total > LIMITS.maxInflated) throw new ReportError("size", "The report unpacks to far more than a report can hold.");
      chunks.push(chunk);
    }
  } catch (e) {
    if (e instanceof ReportError) throw e;
    throw new ReportError("inflate", "The report's text is damaged and won't unpack. Copy it again from the game.");
  }
  const out = new Uint8Array(total);
  let at = 0;
  for (const c of chunks) { out.set(c, at); at += c.length; }
  return out;
}

const utf8 = new TextDecoder("utf-8");

/**
 * Decode one CBOR item, as LibGranaryDB's Codec.cborDecode does: Lua makes no difference between text and bytes,
 * so both string types come back as text; tags are skipped; maps take string or number keys (numbers become
 * strings, as in JSON); duplicate keys, trailing bytes and anything past the limits are errors.
 */
export function cborDecode(bytes, limits = LIMITS) {
  const BREAK = Symbol("break");
  const n = bytes.length;
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let pos = 0, items = 0;
  const fail = (msg) => { throw new ReportError("cbor", `The report's contents are damaged (${msg}).`); };
  const need = (k) => { if (pos + k > n) fail("cut short"); };

  function readUint(info) {
    if (info < 24) return info;
    if (info === 24) { need(1); return bytes[pos++]; }
    if (info === 25) { need(2); const v = view.getUint16(pos); pos += 2; return v; }
    if (info === 26) { need(4); const v = view.getUint32(pos); pos += 4; return v; }
    if (info === 27) { need(8); const v = Number(view.getBigUint64(pos)); pos += 8; return v; }
    fail(`bad length ${info}`);
  }

  function half(bits) {
    const exp = (bits >> 10) & 0x1f, mant = bits & 0x3ff, sign = bits & 0x8000 ? -1 : 1;
    if (exp === 0) return sign * mant * 2 ** -24;
    if (exp === 31) return mant ? NaN : sign * Infinity;
    return sign * (1 + mant / 1024) * 2 ** (exp - 15);
  }

  function item(depth) {
    if (pos >= n) fail("cut short");
    if (depth > limits.maxDepth) fail(`nested deeper than ${limits.maxDepth}`);
    const ib = bytes[pos++];
    const major = ib >> 5, info = ib & 31;
    switch (major) {
      case 0: return readUint(info);
      case 1: return -1 - readUint(info);
      case 2: case 3: {
        if (info === 31) {
          let s = "";
          for (;;) {
            if (pos >= n) fail("cut short");
            if (bytes[pos] === 0xff) { pos++; return s; }
            const chunk = item(depth + 1);
            if (typeof chunk !== "string") fail("bad string piece");
            s += chunk;
            if (s.length > limits.maxString) fail("string too long");
          }
        }
        const len = readUint(info);
        if (len > limits.maxString) fail("string too long");
        need(len);
        const s = utf8.decode(bytes.subarray(pos, pos + len));
        pos += len;
        return s;
      }
      case 4: case 5: {
        const indefinite = info === 31;
        let len = 0;
        if (!indefinite) {
          len = readUint(info);
          if (len * (major === 5 ? 2 : 1) > n - pos) fail("container longer than the report");
        }
        const out = major === 4 ? [] : {};
        for (let i = 0; ; i++) {
          if (indefinite) {
            if (pos >= n) fail("cut short");
            if (bytes[pos] === 0xff) { pos++; break; }
          } else if (i >= len) break;
          if (++items > limits.maxItems) fail("too many items");
          if (major === 4) {
            const v = item(depth + 1);
            if (v === BREAK) fail("unexpected end marker");
            out.push(v);
          } else {
            const k = item(depth + 1);
            if (typeof k !== "string" && typeof k !== "number") fail("unsupported key");
            if (Number.isNaN(k)) fail("NaN key");
            const v = item(depth + 1);
            if (v === BREAK) fail("unexpected end marker");
            const key = String(k);
            if (Object.prototype.hasOwnProperty.call(out, key)) fail("duplicate key");
            // defineProperty, not out[key] =: a key named "__proto__" stays a plain key
            Object.defineProperty(out, key, { value: v, enumerable: true, writable: true, configurable: true });
          }
        }
        return out;
      }
      case 6: readUint(info); return item(depth + 1); // tags are ignored
      default: // major 7
        if (info === 20) return false;
        if (info === 21) return true;
        if (info === 22 || info === 23) return null;
        if (info === 25) { need(2); const v = half(view.getUint16(pos)); pos += 2; return v; }
        if (info === 26) { need(4); const v = view.getFloat32(pos); pos += 4; return v; }
        if (info === 27) { need(8); const v = view.getFloat64(pos); pos += 8; return v; }
        if (info === 31) return BREAK;
        if (info < 20) return info;
        if (info === 24) { need(1); return bytes[pos++]; }
        fail("bad simple value");
    }
  }

  const v = item(0);
  if (v === BREAK) fail("unexpected end marker");
  if (pos !== n) fail("extra bytes at the end");
  return v;
}

/**
 * Find a report string in pasted text (chat lines, a forum post, a SavedVariables file). Whitespace inside the
 * string is dropped, as LibGranaryDB's unwrap does, since a paste can wrap a long line.
 * Returns the string, or throws a ReportError that says what is wrong.
 */
export function findReport(text, kind = HC_REPORT) {
  const start = text.indexOf(kind.prefix);
  if (start < 0) {
    const other = text.match(/!(\w+):(\d+)!/);
    if (other && other[1] === kind.name) {
      throw new ReportError("version", `This is a format ${other[2]} report; this page reads format 1. Tell us on GitHub: the page needs an update.`);
    }
    throw new ReportError("missing", "There's no Hard Counters report in this text. In game, type /hc report (the Problems & Feedback tab), click Select all under the report, press Ctrl+C, and paste here.");
  }
  const end = text.indexOf(kind.suffix, start);
  if (end < 0) {
    throw new ReportError("truncated", `The report is cut off: its end (${kind.suffix}) is missing. Copy it again: Select all in the game, then Ctrl+C.`);
  }
  return text.slice(start, end + kind.suffix.length).replace(/\s+/g, "");
}

/** Unwrap and verify one string of the given kind. Returns the decoded body. */
export async function decodeString(str, kind = HC_REPORT) {
  const inner = str.slice(kind.prefix.length, str.length - kind.suffix.length);
  const m = inner.match(/^([dn]):([0-9a-fA-F]{8}):([A-Za-z0-9+/=]*)$/);
  if (!str.startsWith(kind.prefix) || !str.endsWith(kind.suffix) || !m) {
    throw new ReportError("header", "The start of the report is damaged. Copy it again from the game.");
  }
  const [, mode, checksum, b64] = m;
  let bytes = base64Decode(b64);
  if (mode === "d") bytes = await inflateRaw(bytes);
  if (adler32(bytes) !== checksum.toLowerCase()) {
    throw new ReportError("checksum", "The report doesn't match its own checksum: some of it changed on the way. Copy it again from the game.");
  }
  const body = cborDecode(bytes);
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    throw new ReportError("cbor", "The report's contents are damaged (not a report).");
  }
  return body;
}

/**
 * Decode pasted text. Returns { string, body, granary, granaryError }: the report string found, its body, and the
 * storage report inside it decoded (or why it couldn't be). A broken storage report never hides the rest.
 */
export async function decodeReport(text) {
  const string = findReport(String(text ?? ""));
  const body = await decodeString(string, HC_REPORT);
  let granary = null, granaryError = null;
  if (typeof body.granary === "string" && body.granary.startsWith(GRANARY_REPORT.prefix)) {
    try {
      granary = await decodeString(findReport(body.granary, GRANARY_REPORT), GRANARY_REPORT);
    } catch (e) {
      granaryError = e instanceof ReportError ? e.message : String(e);
    }
  }
  return { string, body, granary, granaryError };
}

const count = (t) => (t && typeof t === "object" ? Object.keys(t).length : 0);

/**
 * What a report holds, in plain lines: the same lines as the game's Problems & Feedback tab (ns.ReportSummary in
 * Core/Report.lua). Each line is { text, flag }, flag "private" for what names the player.
 */
export function summarize(body) {
  const out = [];
  const line = (text, flag) => out.push({ text, flag: flag || null });
  if (body.note != null) line("Your note on what went wrong");
  if (Array.isArray(body.quests) && body.quests.length > 0) {
    line(`Playtest quests you accepted: ${body.quests.map((q) => String(q.id)).join(", ")} (and how often each tracker fired since: counts only)`);
  }
  const c = body.client || {};
  line(`Versions: Hard Counters ${body.hc}, game client ${c.version} (${c.build}), ${c.locale}`);
  if (c.game) {
    line(`Which game: ${c.game}, and the ${Array.isArray(c.missing) ? c.missing.length : 0} game events it lacks (their names only)`);
  }
  line(`Error and warning counts, and the last ${(body.warn || []).length} warnings`);
  line(`${count(body.packs)} packs, ${body.counters || 0} counters, ${body.bookmarks?.kept || 0} bookmarks (no amounts)`);
  if (body.marks && typeof body.marks === "object") {
    line(`Your timeline: ${body.marks.lines || 0} lines by kind, how long drawing one takes, and what it could not explain (counts, no amounts)`);
  }
  if (body.granary) line("Storage health (sizes and counts, no values)");
  if (Array.isArray(body.field) && body.field.length > 0) {
    line(`${body.field.length} field notes: moments of play (login, instances, levels, errors) with counts, no values`);
  }
  const d = body.diag;
  if (d && typeof d === "object") {
    const parts = [`${count(d.funcs)} API checks`];
    if (d.events) parts.push(`${count(d.events)} game events`);
    if (d.strings) parts.push("client strings");
    if (d.samplers) parts.push("play counts (travel, casts, combat outcomes: zone, map and spell IDs; no positions, no names)");
    line("Diagnostics: " + parts.join(", "));
  } else if (d) {
    line(String(d));
  } else {
    line("Diagnostics: not loaded (enable Hard Counters: Diagnostics for a fuller report)");
  }
  if (body.addons) line(`Your addon list (${count(body.addons)} addons)`);
  const who = body.who;
  if (who?.name) line(`Your character: ${who.name}-${who.realm}`, "private");
  if (who?.class) line(`Your class: ${who.class}`);
  if (!(who && (who.name || who.class))) line("No character name, realm or class");
  else if (!who.name) line("No character name or realm");
  if (!body.addons && !body.truncated) line("No addon list");
  if (body.truncated) line("Shortened to fit: the oldest parts were left out");
  return out;
}

/**
 * The title for the GitHub issue a report goes into, so the player never has to think one up (GitHub won't post
 * an issue without a title). template is "bug.yml" or "diagnostics.yml".
 *   a bug          the player's own note, cut to 80 letters; without one, "Bug report (0.5.0-beta6, mage)"
 *   a turn-in      "Quest turn-in: Q-9, Q-12 (0.5.0-beta6, mage)", from the quests the report names
 *   diagnostics    "Diagnostics report (0.5.0-beta6, mage)"
 * The version and the class are in the report already (the class only if the player left it ticked); nothing
 * else of the report goes into the link.
 */
export function issueTitle(template, body) {
  const b = body && typeof body === "object" ? body : {};
  const about = [];
  if (b.hc != null && String(b.hc).trim() !== "") about.push(String(b.hc).trim().slice(0, 24));
  const cls = b.who && typeof b.who.class === "string" ? b.who.class.trim().toLowerCase() : "";
  if (/^[a-z ]{1,20}$/.test(cls)) about.push(cls);
  const tail = about.length ? ` (${about.join(", ")})` : "";
  if (template === "bug.yml") {
    const note = typeof b.note === "string" ? b.note.trim() : "";
    if (note) return note.length > 80 ? note.slice(0, 77) + "..." : note;
    return "Bug report" + tail;
  }
  const ids = [];
  for (const q of Array.isArray(b.quests) ? b.quests : []) {
    const id = q && typeof q.id === "string" ? q.id : "";
    if (/^Q-[1-9][0-9]{0,5}$/.test(id) && !ids.includes(id) && ids.length < 6) ids.push(id);
  }
  if (ids.length) return `Quest turn-in: ${ids.join(", ")}` + tail;
  return "Diagnostics report" + tail;
}
