// The Sakha after-school batch worker, without any Deno or Supabase API in it, so the whole run
// can be tested with plain Node (tests/sakha_batch_test.mjs) against a pretend Google.
//
// One call of runTick() does whatever is due and then stops:
//   1. asks the database (sakha_batch_claim) to make batches for class-days that are over and to
//      hand out the open batches;
//   2. a batch being prepared ("staging"): each recording's audio goes to Google's Files API, then
//      one request list (JSONL) is uploaded and one batch job is created;
//   3. a batch already sent ("submitted"): asks Google how it stands; when it has finished, reads
//      the answers and stores each one through the database, exactly as the one-by-one path does.
// Every step is safe to repeat: the database remembers what is done, so a tick that runs out of
// time or loses its connection is simply continued by the next one.
import {
  buildPrompt, concatBytes, extractGeminiText, parseModelJson, pickMime, RESPONSE_SCHEMA, sortChunkNames, transcriptText,
} from "./process_logic.ts";

export const GEMINI = "https://generativelanguage.googleapis.com";
// One period at 24 kbps is about 8 MB. Anything far above that is not a class period.
export const MAX_AUDIO_BYTES = 100 * 1024 * 1024;
const MAX_STAGE_ERRORS = 5;

export type Deps = {
  rpc: (name: string, args: Record<string, unknown>) => Promise<any>;      // throws on a database error
  listAudio: (folder: string) => Promise<string[]>;                         // file names in sakha-audio/<folder>
  downloadAudio: (path: string) => Promise<Uint8Array>;
  fetch: (url: string, init?: any) => Promise<any>;
  apiKey: string;
  model: string;
  now?: () => number;
  budgetMs?: number;                                                        // stop starting new work after this
  log?: (...a: unknown[]) => void;
};

type Item = {
  session_id: string; attempt: number; outcome: string; gemini_file: string | null; gemini_file_uri: string | null;
  mime: string | null; key_map: Record<string, string> | null; audio_path: string | null;
  class: string; section: string; subject: string | null; topics: any[] | null;
};
type Batch = {
  id: string; state: "staging" | "submitted"; class: string; section: string; day: string; model: string | null;
  gemini_batch: string | null; gemini_input_file: string | null; submit_started_at: string | null;
  submitted_at: string | null; stage_errors: number; items: Item[];
};

// A reason the teacher can read. Retrying helps for some failures and not for others.
export class ItemError extends Error {
  retry: boolean;
  constructor(message: string, retry: boolean) { super(message); this.retry = retry; }
}

export function generationConfig(model: string): Record<string, unknown> {
  const cfg: Record<string, unknown> = {
    temperature: 0.1, responseMimeType: "application/json", responseSchema: RESPONSE_SCHEMA, maxOutputTokens: 60000,
  };
  if (model.startsWith("gemini-2.5-flash")) cfg.thinkingConfig = { thinkingBudget: 0 };
  return cfg;
}

// One line of the request list: the audio (by its Files API address) and the same prompt the one-by-one path sends.
export function requestLine(item: Item, model: string): { line: string; keyToId: Record<string, string> } {
  const { prompt, keyToId } = buildPrompt({
    class: item.class, section: item.section, subject: item.subject || "", topics: (item.topics || []) as any,
  });
  const line = JSON.stringify({
    key: item.session_id,
    request: {
      contents: [{ role: "user", parts: [{ file_data: { mime_type: item.mime, file_uri: item.gemini_file_uri } }, { text: prompt }] }],
      generation_config: generationConfig(model),
    },
  });
  return { line, keyToId };
}

// Google has spelled the state both JOB_STATE_X and BATCH_STATE_X; only X matters.
export function jobState(job: any): string {
  const raw = String((job && job.metadata && job.metadata.state) || (job && job.state) || "");
  const at = raw.indexOf("STATE_");
  return at >= 0 ? raw.slice(at + 6) : raw;
}

export function resultFileName(job: any): string {
  const r = (job && job.response) || {};
  const m = (job && job.metadata) || {};
  return String(r.responsesFile || r.responses_file || (m.output && m.output.responsesFile) ||
    (job && job.dest && (job.dest.fileName || job.dest.file_name)) || "");
}

// Turns Google's answer file (or inlined answers) into { session id -> answer or error text }.
export function readResults(text: string): Record<string, { response?: any; error?: string }> {
  const out: Record<string, { response?: any; error?: string }> = {};
  for (const raw of String(text || "").split("\n")) {
    const line = raw.trim();
    if (!line) continue;
    let obj: any;
    try { obj = JSON.parse(line); } catch (e) { continue; }
    const key = obj && typeof obj.key === "string" ? obj.key
      : (obj && obj.metadata && typeof obj.metadata.key === "string" ? obj.metadata.key : "");
    if (!key) continue;
    if (obj.response && typeof obj.response === "object") out[key] = { response: obj.response };
    else {
      const err = obj.error || obj.status || {};
      out[key] = { error: String(err.message || err.code || "Google gave no answer for this recording.").slice(0, 300) };
    }
  }
  return out;
}

// Which failures are worth another try. A period that is too long, or audio the model declined,
// will fail the same way again, so those stop at once.
export function worthRetry(message: string): boolean {
  return !/too long for one pass|declined the audio|not supported|No audio was uploaded|must be \.aac files|is empty|too large/i.test(message);
}

async function okJson(res: any, what: string): Promise<any> {
  if (!res || !res.ok) {
    let detail = "";
    try { detail = (await res.text()).slice(0, 300); } catch (e) { detail = ""; }
    throw new Error(what + " (" + (res ? res.status : "no reply") + "): " + detail);
  }
  return await res.json();
}

// Files API, two calls: say what is coming, then send it.
export async function uploadFile(d: Deps, bytes: Uint8Array, mime: string, displayName: string): Promise<{ name: string; uri: string }> {
  const start = await d.fetch(GEMINI + "/upload/v1beta/files", {
    method: "POST",
    headers: {
      "x-goog-api-key": d.apiKey, "X-Goog-Upload-Protocol": "resumable", "X-Goog-Upload-Command": "start",
      "X-Goog-Upload-Header-Content-Length": String(bytes.length), "X-Goog-Upload-Header-Content-Type": mime,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ file: { display_name: displayName } }),
  });
  if (!start || !start.ok) {
    let detail = "";
    try { detail = (await start.text()).slice(0, 300); } catch (e) { detail = ""; }
    throw new Error("Google did not accept the upload (" + (start ? start.status : "no reply") + "): " + detail);
  }
  const uploadUrl = start.headers && start.headers.get ? start.headers.get("x-goog-upload-url") : "";
  if (!uploadUrl) throw new Error("Google did not say where to upload the file.");
  const done = await okJson(await d.fetch(uploadUrl, {
    method: "POST",
    headers: { "Content-Length": String(bytes.length), "X-Goog-Upload-Offset": "0", "X-Goog-Upload-Command": "upload, finalize" },
    body: bytes,
  }), "Google did not take the file");
  const f = (done && done.file) || {};
  if (!f.name || !f.uri) throw new Error("Google's reply to the upload has no file name.");
  return { name: String(f.name), uri: String(f.uri) };
}

async function deleteFile(d: Deps, name: string | null) {
  if (!name) return;
  try { await d.fetch(GEMINI + "/v1beta/" + name, { method: "DELETE", headers: { "x-goog-api-key": d.apiKey } }); }
  catch (e) { (d.log || (() => {}))("[sakha-batch] could not delete", name); }
}

// Reads one recording's parts from storage, in order, as one piece.
async function readAudio(d: Deps, item: Item): Promise<{ bytes: Uint8Array; mime: string }> {
  const folder = String(item.audio_path || item.session_id + "/").replace(/\/+$/, "");
  const names = sortChunkNames((await d.listAudio(folder)).filter((n) => n && !n.startsWith(".")));
  const picked = pickMime(names);
  if ("error" in picked) throw new ItemError(picked.error, false);
  const parts: Uint8Array[] = [];
  let total = 0;
  for (const name of names) {
    const bytes = await d.downloadAudio(folder + "/" + name);
    total += bytes.length;
    if (total > MAX_AUDIO_BYTES) throw new ItemError("This recording is too large to send (" + Math.round(total / 1048576) + " MB so far).", false);
    parts.push(bytes);
  }
  if (total === 0) throw new ItemError("The uploaded audio is empty.", false);
  return { bytes: concatBytes(parts), mime: picked.mime };
}

// Was a batch job with this name already created at Google by a tick that died before writing it down?
async function findJob(d: Deps, displayName: string): Promise<string> {
  try {
    const res = await d.fetch(GEMINI + "/v1beta/batches?pageSize=100", { headers: { "x-goog-api-key": d.apiKey } });
    if (!res || !res.ok) return "";
    const body = await res.json();
    const list: any[] = (body && (body.operations || body.batches)) || [];
    for (const job of list) {
      const name = (job && job.metadata && (job.metadata.displayName || job.metadata.display_name)) || (job && (job.displayName || job.display_name));
      if (name === displayName && job.name && !/FAILED|CANCELLED|EXPIRED/.test(jobState(job))) return String(job.name);
    }
  } catch (e) { (d.log || (() => {}))("[sakha-batch] could not list batch jobs", e instanceof Error ? e.message : e); }
  return "";
}

async function stage(d: Deps, b: Batch, outOfTime: () => boolean): Promise<string> {
  const pending = b.items.filter((i) => i.outcome === "pending");
  for (const item of pending) {
    if (item.gemini_file_uri) continue;
    if (outOfTime()) { await d.rpc("sakha_batch_touch", { p_batch: b.id, p_remote_state: "", p_error: null }); return "more audio to send"; }
    try {
      const audio = await readAudio(d, item);
      const file = await uploadFile(d, audio.bytes, audio.mime, "sakha-" + item.session_id);
      await d.rpc("sakha_batch_item_staged", {
        p_batch: b.id, p_session: item.session_id, p_file: file.name, p_uri: file.uri, p_mime: audio.mime, p_bytes: audio.bytes.length,
      });
      item.gemini_file = file.name; item.gemini_file_uri = file.uri; item.mime = audio.mime;
    } catch (e) {
      if (!(e instanceof ItemError)) throw e;                       // network or Google trouble: the whole batch waits
      await d.rpc("sakha_batch_item_fail", { p_batch: b.id, p_session: item.session_id, p_reason: e.message, p_retry: e.retry });
      item.outcome = "failed";
    }
  }
  const ready = b.items.filter((i) => i.outcome === "pending" && i.gemini_file_uri);
  if (!ready.length) {
    await d.rpc("sakha_batch_finish", { p_batch: b.id, p_ok: true, p_error: null, p_retry: false });
    return "nothing to send";
  }
  const displayName = "sakha-" + b.id;
  const before = await d.rpc("sakha_batch_submitting", { p_batch: b.id });
  const keyMaps: Record<string, Record<string, string>> = {};
  const lines: string[] = [];
  for (const item of ready) {
    const made = requestLine(item, d.model);
    keyMaps[item.session_id] = made.keyToId;
    lines.push(made.line);
  }
  let jobName = before ? await findJob(d, displayName) : "";
  let inputFile = "";
  if (!jobName) {
    const input = await uploadFile(d, new TextEncoder().encode(lines.join("\n") + "\n"), "application/jsonl", displayName + "-requests");
    inputFile = input.name;
    const job = await okJson(await d.fetch(GEMINI + "/v1beta/models/" + encodeURIComponent(d.model) + ":batchGenerateContent", {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": d.apiKey },
      body: JSON.stringify({ batch: { display_name: displayName, input_config: { file_name: input.name } } }),
    }), "Google did not accept the batch");
    jobName = String((job && job.name) || "");
    if (!jobName) throw new Error("Google's reply to the batch has no job name.");
  }
  await d.rpc("sakha_batch_submitted", {
    p_batch: b.id, p_gemini_batch: jobName, p_input_file: inputFile, p_model: d.model, p_key_maps: keyMaps,
  });
  return "sent " + ready.length + " recording(s) as " + jobName;
}

async function storeOne(d: Deps, b: Batch, item: Item, got: { response?: any; error?: string } | undefined): Promise<string> {
  try {
    if (!got) throw new ItemError("Sakha did not get an answer for this recording.", true);
    if (got.error) throw new ItemError("Google could not read this recording: " + got.error, true);
    let result;
    try { result = parseModelJson(extractGeminiText(got.response), item.key_map || {}); }
    catch (e) { const m = e instanceof Error ? e.message : String(e); throw new ItemError(m, worthRetry(m)); }
    const usage = (got.response && got.response.usageMetadata) || {};
    return await d.rpc("sakha_batch_item_store", {
      p_batch: b.id, p_session: item.session_id, p_provider: b.model || d.model, p_language: result.language,
      p_transcript: transcriptText(result.segments), p_segments: result.segments, p_covered: result.covered,
      p_tokens_in: Number(usage.promptTokenCount) || null,
      p_tokens_out: (Number(usage.candidatesTokenCount) || 0) + (Number(usage.thoughtsTokenCount) || 0) || null,
      p_model_version: String((got.response && got.response.modelVersion) || ""),
    });
  } catch (e) {
    if (!(e instanceof ItemError)) throw e;
    return await d.rpc("sakha_batch_item_fail", { p_batch: b.id, p_session: item.session_id, p_reason: e.message, p_retry: e.retry });
  }
}

async function check(d: Deps, b: Batch): Promise<string> {
  const job = await okJson(await d.fetch(GEMINI + "/v1beta/" + b.gemini_batch, { headers: { "x-goog-api-key": d.apiKey } }),
    "Google did not say how the batch stands");
  const state = jobState(job);
  if (state === "SUCCEEDED") {
    let results: Record<string, { response?: any; error?: string }> = {};
    const inlined = job.response && (job.response.inlinedResponses || job.response.inlined_responses);
    if (inlined) {
      const list: any[] = Array.isArray(inlined) ? inlined : (inlined.inlinedResponses || []);
      results = readResults(list.map((x) => JSON.stringify(x)).join("\n"));
    } else {
      const file = resultFileName(job);
      if (!file) throw new Error("Google says the batch succeeded but names no answer file.");
      const res = await d.fetch(GEMINI + "/download/v1beta/" + file + ":download?alt=media", { headers: { "x-goog-api-key": d.apiKey } });
      if (!res || !res.ok) throw new Error("Could not download the answers (" + (res ? res.status : "no reply") + ").");
      results = readResults(await res.text());
    }
    const tally: Record<string, number> = {};
    for (const item of b.items.filter((i) => i.outcome === "pending")) {
      const what = await storeOne(d, b, item, results[item.session_id]);
      tally[what] = (tally[what] || 0) + 1;
    }
    await d.rpc("sakha_batch_finish", { p_batch: b.id, p_ok: true, p_error: null, p_retry: true });
    // Children's voices should not sit at Google longer than needed (it deletes them itself after 48 hours).
    for (const item of b.items) await deleteFile(d, item.gemini_file);
    await deleteFile(d, b.gemini_input_file);
    return "finished: " + JSON.stringify(tally);
  }
  if (state === "FAILED" || state === "CANCELLED" || state === "EXPIRED") {
    const why = state === "EXPIRED" ? "Google did not get to this batch within two days."
      : "Google could not run the batch" + (job.error && job.error.message ? ": " + String(job.error.message).slice(0, 200) : ".");
    await d.rpc("sakha_batch_finish", { p_batch: b.id, p_ok: false, p_error: why, p_retry: true });
    return "ended " + state;
  }
  await d.rpc("sakha_batch_touch", { p_batch: b.id, p_remote_state: state || "UNKNOWN", p_error: null });
  return "still " + (state || "UNKNOWN");
}

export async function runTick(d: Deps): Promise<{ mode: string; new_batches: number; worked: { batch: string; did: string }[] }> {
  const now = d.now || (() => Date.now());
  const started = now();
  const outOfTime = () => now() - started > (d.budgetMs || 100000);
  const claim = await d.rpc("sakha_batch_claim", {});
  const worked: { batch: string; did: string }[] = [];
  for (const b of ((claim && claim.batches) || []) as Batch[]) {
    if (outOfTime()) {
      await d.rpc("sakha_batch_touch", { p_batch: b.id, p_remote_state: "", p_error: null });
      worked.push({ batch: b.id, did: "left for the next run" });
      continue;
    }
    try {
      worked.push({ batch: b.id, did: b.state === "staging" ? await stage(d, b, outOfTime) : await check(d, b) });
    } catch (e) {
      const reason = e instanceof Error ? e.message : String(e);
      (d.log || (() => {}))("[sakha-batch] batch", b.id, reason);
      try {
        if (b.state === "staging" && b.stage_errors + 1 >= MAX_STAGE_ERRORS) {
          await d.rpc("sakha_batch_finish", { p_batch: b.id, p_ok: false, p_error: "Sakha could not send the recordings to Google. " + reason.slice(0, 200), p_retry: true });
        } else {
          await d.rpc("sakha_batch_touch", { p_batch: b.id, p_remote_state: "", p_error: reason });
        }
      } catch (e2) { (d.log || (() => {}))("[sakha-batch] could not note the problem", e2 instanceof Error ? e2.message : e2); }
      worked.push({ batch: b.id, did: "problem: " + reason });
    }
  }
  return { mode: String((claim && claim.mode) || ""), new_batches: Number(claim && claim.new_batches) || 0, worked };
}
