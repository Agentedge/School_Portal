// Checks the Sakha after-school batch worker (supabase/functions/sakha-batch) without touching Google
// or the live database.
//   node tests/sakha_batch_test.mjs                      helpers only
//   SAKHA_BATCH_PSQL="psql -h /tmp/pgt -p 54329 -U postgres -d sakha_batch_test" node tests/sakha_batch_test.mjs
//                                                        also a whole school day, against the throwaway
//                                                        database from tests/sakha_batch/db_setup.sh and a
//                                                        pretend Google that lives in this file
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import {
  GEMINI, jobState, readResults, requestLine, resultFileName, runTick, worthRetry, generationConfig,
} from "../supabase/functions/sakha-batch/engine.ts";

let pass = 0, fail = 0;
const ok = (name, cond, extra) => {
  if (cond) { pass++; console.log("ok   " + name); }
  else { fail++; console.log("FAIL " + name + (extra === undefined ? "" : "\n       " + JSON.stringify(extra).slice(0, 700))); }
};

// ── 1. helpers ──────────────────────────────────────────────────────────────────────────────────
const here = new URL("../supabase/functions/", import.meta.url);
ok("the worker's copy of the prompt and parser is the same file as sakha-process uses",
  readFileSync(new URL("sakha-batch/process_logic.ts", here), "utf8") === readFileSync(new URL("sakha-process/logic.ts", here), "utf8"));
ok("job state: both spellings", jobState({ metadata: { state: "JOB_STATE_SUCCEEDED" } }) === "SUCCEEDED"
  && jobState({ metadata: { state: "BATCH_STATE_RUNNING" } }) === "RUNNING" && jobState({ state: "JOB_STATE_EXPIRED" }) === "EXPIRED" && jobState({}) === "");
ok("answer file name: both places", resultFileName({ response: { responsesFile: "files/o1" } }) === "files/o1"
  && resultFileName({ dest: { fileName: "files/o2" } }) === "files/o2" && resultFileName({}) === "");
{
  const r = readResults([
    JSON.stringify({ key: "a", response: { candidates: [] } }), "", "not json",
    JSON.stringify({ key: "b", error: { code: 429, message: "quota" } }),
    JSON.stringify({ metadata: { key: "c" }, response: { x: 1 } }), JSON.stringify({ response: {} }),
  ].join("\n"));
  ok("answers: by key, errors kept, rubbish lines skipped", Object.keys(r).join() === "a,b,c" && r.a.response && r.b.error === "quota" && r.c.response.x === 1, r);
}
{
  const item = { session_id: "s-1", class: "9", section: "T", subject: "Mathematics", mime: "audio/aac", gemini_file_uri: "https://g/files/f1",
    topics: [{ id: "t-1", subject: "Mathematics", chapter_no: 1, chapter_name: "Real Numbers", topic: "Rational numbers" }] };
  const { line, keyToId } = requestLine(item, "gemini-2.5-flash");
  const o = JSON.parse(line);
  ok("request line: one line, keyed by the recording, audio by address, same prompt and settings as the one-by-one path",
    !line.includes("\n") && o.key === "s-1" && o.request.contents[0].parts[0].file_data.file_uri === "https://g/files/f1"
    && o.request.contents[0].parts[0].file_data.mime_type === "audio/aac" && /Class 9T, subject: Mathematics/.test(o.request.contents[0].parts[1].text)
    && /T1: Rational numbers/.test(o.request.contents[0].parts[1].text) && keyToId.T1 === "t-1"
    && o.request.generation_config.responseMimeType === "application/json" && o.request.generation_config.thinkingConfig.thinkingBudget === 0
    && generationConfig("gemini-3.5-flash-lite").thinkingConfig === undefined, o);
}
ok("which failures get another try", worthRetry("The model reply was not valid JSON (it may have been cut off).") && worthRetry("The model returned no answer.")
  && !worthRetry("The transcript was cut off because the period is too long for one pass.") && !worthRetry("The model declined the audio (SAFETY)."));

// ── 2. a pretend Google ─────────────────────────────────────────────────────────────────────────
// Only what the worker uses: Files API (two-step upload, delete), batchGenerateContent, batches get/list, download.
function pretendGoogle() {
  const g = { files: {}, jobs: {}, calls: [], n: 0, uploads: {}, failUploads: 0, answers: {}, problems: [] };
  const json = (status, body, headers) => ({ ok: status >= 200 && status < 300, status, headers: { get: (k) => (headers || {})[k.toLowerCase()] || null },
    json: async () => body, text: async () => (typeof body === "string" ? body : JSON.stringify(body)) });
  // what the model "says" for one request; tests override per recording through g.answers[key]
  const answer = (key) => {
    const a = g.answers[key] || "good";
    if (a === "missing") return null;
    if (a === "error") return JSON.stringify({ key, error: { code: 500, message: "internal" } });
    const text = a === "bad json" ? "{\"language\":\"en\",\"segments\":[{\"speaker\":\"teacher\",\"te"
      : JSON.stringify({ language: "en+te", segments: [{ speaker: "teacher", text: "Open your books." }, { speaker: "student", text: "[unclear]" }], covered: [{ key: "T1", confidence: 0.92 }, { key: "T99", confidence: 0.5 }] });
    return JSON.stringify({ key, response: {
      candidates: [{ content: { parts: [{ text }] }, finishReason: a === "too long" ? "MAX_TOKENS" : "STOP" }],
      usageMetadata: { promptTokenCount: 77000, candidatesTokenCount: 8000 }, modelVersion: "gemini-3.5-flash-lite" } });
  };
  g.fetch = async (url, init = {}) => {
    const method = init.method || "GET";
    g.calls.push(method + " " + url.replace(GEMINI, ""));
    if (init.headers && "x-goog-api-key" in init.headers && init.headers["x-goog-api-key"] !== "test-key") g.problems.push("wrong key on " + url);
    if (url === GEMINI + "/upload/v1beta/files" && method === "POST") {
      if (g.failUploads > 0) { g.failUploads--; return json(503, "busy"); }
      const id = "u" + (++g.n);
      g.uploads[id] = { mime: init.headers["X-Goog-Upload-Header-Content-Type"], size: Number(init.headers["X-Goog-Upload-Header-Content-Length"]), name: JSON.parse(init.body).file.display_name };
      if (init.headers["X-Goog-Upload-Protocol"] !== "resumable" || init.headers["X-Goog-Upload-Command"] !== "start") g.problems.push("bad upload start");
      return json(200, {}, { "x-goog-upload-url": GEMINI + "/upload/session/" + id });
    }
    if (url.startsWith(GEMINI + "/upload/session/") && method === "POST") {
      const up = g.uploads[url.split("/").pop()];
      if (!up || init.headers["X-Goog-Upload-Command"] !== "upload, finalize" || init.body.length !== up.size) { g.problems.push("bad upload body"); return json(400, "bad upload"); }
      const name = "files/f" + (++g.n);
      g.files[name] = { ...up, bytes: init.body };
      return json(200, { file: { name, uri: GEMINI + "/v1beta/" + name, mimeType: up.mime, state: "ACTIVE" } });
    }
    let m = url.match(/\/v1beta\/models\/([^:]+):batchGenerateContent$/);
    if (m && method === "POST") {
      const body = JSON.parse(init.body).batch;
      const input = g.files[body.input_config.file_name];
      if (!input || input.mime !== "application/jsonl") { g.problems.push("batch without a request list"); return json(400, "no input file"); }
      const requests = new TextDecoder().decode(input.bytes).trim().split("\n").map((l) => JSON.parse(l));
      for (const r of requests) {
        const part = r.request.contents[0].parts[0].file_data;
        const f = g.files[String(part.file_uri).replace(GEMINI + "/v1beta/", "")];
        if (!f || !/^audio\//.test(f.mime) || f.mime !== part.mime_type) g.problems.push("request " + r.key + " points at no audio");
      }
      const name = "batches/b" + (++g.n);
      g.jobs[name] = { name, model: decodeURIComponent(m[1]), displayName: body.display_name, state: "JOB_STATE_PENDING", requests, input: body.input_config.file_name };
      return json(200, { name, metadata: { state: "JOB_STATE_PENDING", displayName: body.display_name } });
    }
    if (url.startsWith(GEMINI + "/v1beta/batches?") && method === "GET") {
      return json(200, { operations: Object.values(g.jobs).map((j) => ({ name: j.name, metadata: { displayName: j.displayName, state: j.state } })) });
    }
    m = url.match(/\/v1beta\/(batches\/[^/?:]+)$/);
    if (m && method === "GET") {
      const j = g.jobs[m[1]];
      if (!j) return json(404, "no such batch");
      const out = { name: j.name, metadata: { state: j.state, displayName: j.displayName }, done: /SUCCEEDED|FAILED|EXPIRED|CANCELLED/.test(j.state) };
      if (j.state === "JOB_STATE_SUCCEEDED") {
        if (!j.out) { j.out = "files/out" + (++g.n); g.files[j.out] = { mime: "application/jsonl", text: j.requests.map((r) => answer(r.key)).filter(Boolean).join("\n") + "\n" }; }
        out.response = { responsesFile: j.out };
      }
      if (j.state === "JOB_STATE_FAILED") out.error = { message: "model overloaded" };
      return json(200, out);
    }
    m = url.match(/\/download\/v1beta\/(files\/[^:]+):download\?alt=media$/);
    if (m && method === "GET") { const f = g.files[m[1]]; return f ? json(200, f.text) : json(404, "gone"); }
    m = url.match(/\/v1beta\/(files\/[^/?:]+)$/);
    if (m && method === "DELETE") { delete g.files[m[1]]; return json(200, {}); }
    g.problems.push("unexpected call " + method + " " + url);
    return json(404, "not found");
  };
  g.audioFiles = () => Object.keys(g.files).filter((n) => /^audio\//.test(g.files[n].mime));
  g.jobList = () => Object.values(g.jobs);
  g.reset = () => { g.calls.length = 0; };
  return g;
}

// ── 3. a whole day against the throwaway database ───────────────────────────────────────────────
const PSQL = process.env.SAKHA_BATCH_PSQL;
if (!PSQL) {
  console.log("skip the school-day run (SAKHA_BATCH_PSQL is not set)");
} else {
  const [bin, ...args] = PSQL.split(/\s+/);
  const sql = (text) => execFileSync(bin, [...args, "-v", "ON_ERROR_STOP=1", "-qAt", "-c", text], { encoding: "utf8" }).trim();
  const lit = (v) => {
    if (v === null || v === undefined) return "NULL";
    const s = typeof v === "object" ? JSON.stringify(v) : String(v);
    return "$lit$" + s.replaceAll("$lit$", "") + "$lit$";
  };
  const rpc = async (name, a) => {
    const out = sql("SELECT row_to_json(r) FROM (SELECT biz_001." + name + "(" + Object.keys(a).map((k) => k + " => " + lit(a[k])).join(", ") + ") AS v) r");
    const v = JSON.parse(out).v;
    return v === "" ? null : v;
  };
  const one = (text) => sql(text);

  // storage stand-in: <session id>/chunk-000N.aac
  const store = {};
  const listAudio = async (folder) => Object.keys(store).filter((p) => p.startsWith(folder + "/")).map((p) => p.slice(folder.length + 1));
  const downloadAudio = async (path) => store[path];

  const A = "a0000000-0000-0000-0000-000000000001", B = "b0000000-0000-0000-0000-000000000002";
  const MA = "50000000-0000-0000-0000-000000000001", SC = "50000000-0000-0000-0000-000000000002";
  const dow = Number(one("SELECT extract(isodow FROM (now() AT TIME ZONE 'Asia/Kolkata'))"));
  one(`TRUNCATE biz_001.sakha_batches, biz_001.sakha_batch_items, biz_001.sakha_sessions, biz_001.timetable, net.posted CASCADE;
       DELETE FROM ae_curriculum.sub_concepts; DELETE FROM ae_curriculum.chapters; DELETE FROM biz_001.subjects;
       DELETE FROM auth.users; DELETE FROM biz_001.entities; DELETE FROM biz_001.sakha_consents;
       UPDATE biz_001.school_settings SET value = '"batch"' WHERE key = 'sakha_mode';
       UPDATE biz_001.school_settings SET value = '{}' WHERE key = 'sakha_day_end';
       INSERT INTO auth.users VALUES ('${A}'), ('${B}');
       INSERT INTO biz_001.entities (id) VALUES ('e0000000-0000-0000-0000-000000000001');
       INSERT INTO biz_001.sakha_consents (id) VALUES ('d0000000-0000-0000-0000-000000000001');
       INSERT INTO biz_001.subjects VALUES ('${MA}', 'Mathematics'), ('${SC}', 'Science');
       INSERT INTO ae_curriculum.chapters VALUES ('c1000000-0000-0000-0000-000000000001', 9, 'Mathematics', 1, 'Real Numbers'), ('c1000000-0000-0000-0000-000000000002', 9, 'Science', 1, 'Matter');
       INSERT INTO ae_curriculum.sub_concepts VALUES
         ('70000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'Rational numbers', 1),
         ('70000000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000002', 'States of matter', 1);`);
  if (dow <= 6) one(`INSERT INTO biz_001.timetable (teacher_id, auth_user_id, weekday, period_number, class, section, subject_id) VALUES
       ('e0000000-0000-0000-0000-000000000001', '${A}', ${dow}, 1, '9', 'T', '${MA}'), ('e0000000-0000-0000-0000-000000000001', '${B}', ${dow}, 2, '9', 'T', '${SC}'),
       ('e0000000-0000-0000-0000-000000000001', '${A}', ${dow}, 3, '9', 'T', '${MA}'), ('e0000000-0000-0000-0000-000000000001', '${B}', ${dow}, 4, '9', 'T', '${SC}')`);
  // one recorded period: a row like the app leaves after upload, plus its one-minute parts in "storage"
  const record = (teacher, subject, minutesAgo, parts = 3) => {
    const id = one(`INSERT INTO biz_001.sakha_sessions (teacher_id, auth_user_id, class, section, subject_id, consent_id, status, started_at, ended_at, duration_seconds, audio_chunks, audio_bytes)
      VALUES ('e0000000-0000-0000-0000-000000000001', '${teacher}', '9', 'T', '${subject}', 'd0000000-0000-0000-0000-000000000001', 'uploaded',
              now() - interval '${minutesAgo} minutes', now() - interval '${minutesAgo - 1} minutes', 2400, ${parts}, ${parts * 180000}) RETURNING id`);
    one(`UPDATE biz_001.sakha_sessions SET audio_path = id::text || '/' WHERE id = '${id}'`);
    for (let i = 1; i <= parts; i++) store[id + "/chunk-" + String(i).padStart(4, "0") + ".aac"] = new Uint8Array(180000).fill(i);
    return id;
  };
  const status = (id) => one(`SELECT status FROM biz_001.sakha_sessions WHERE id = '${id}'`);
  const reason = (id) => one(`SELECT failure_reason FROM biz_001.sakha_sessions WHERE id = '${id}'`);
  const letTimePass = () => one(`UPDATE biz_001.sakha_batches SET next_check_at = now() - interval '1 second' WHERE state = 'submitted';
                                 UPDATE biz_001.sakha_batch_items SET retry_at = now() - interval '1 second' WHERE retry_at IS NOT NULL`);

  const g = pretendGoogle();
  let failRpcOnce = "";
  const deps = { rpc: async (n, a) => { if (n === failRpcOnce) { failRpcOnce = ""; throw new Error(n + ": connection lost"); } return rpc(n, a); },
    listAudio, downloadAudio, fetch: g.fetch, apiKey: "test-key", model: "gemini-2.5-flash", log: () => {} };

  if (dow > 6) {
    console.log("skip the school-day run (today is Sunday in India; the timetable has no Sunday)");
  } else {
    // Morning: three periods recorded. Nothing goes to Google.
    const s1 = record(A, MA, 9), s2 = record(B, SC, 7), s3 = record(A, MA, 5);
    let t = await runTick(deps);
    ok("day: while the day is running nothing is sent", t.mode === "batch" && t.new_batches === 0 && g.calls.length === 0 && status(s1) === "uploaded", { t, calls: g.calls });

    // The last period is in: one batch, four audio files, one request list, one job.
    const s4 = record(B, SC, 2);
    t = await runTick(deps);
    const job = g.jobList()[0];
    ok("day: after the last period one batch job goes out with all four recordings",
      t.new_batches === 1 && g.jobList().length === 1 && job.requests.length === 4 && g.audioFiles().length === 4
      && job.requests.map((r) => r.key).join() === [s1, s2, s3, s4].join() && job.model === "gemini-2.5-flash", { t, calls: g.calls });
    ok("day: each recording's parts were joined in order (3 x 180,000 bytes)", g.audioFiles().every((n) => g.files[n].size === 540000 && g.files[n].bytes[0] === 1 && g.files[n].bytes[539999] === 3));
    ok("day: the four recordings show as being read", [s1, s2, s3, s4].every((s) => status(s) === "processing"));
    ok("day: database has the job name and the topic keys", one(`SELECT state || ' ' || gemini_batch || ' ' || (SELECT count(*) FROM biz_001.sakha_batch_items i WHERE i.batch_id = b.id AND i.key_map ? 'T1') FROM biz_001.sakha_batches b`) === "submitted " + job.name + " 4");

    // Straight after: Google is not asked again for five minutes.
    g.reset(); t = await runTick(deps);
    ok("day: Google is not asked again within five minutes", g.calls.length === 0, g.calls);
    letTimePass(); job.state = "JOB_STATE_RUNNING"; g.reset(); t = await runTick(deps);
    ok("day: still running: one question to Google, nothing stored", g.calls.length === 1 && t.worked[0].did === "still RUNNING" && status(s1) === "processing", { t, calls: g.calls });

    // Google has finished: two good answers, one cut off, one missing.
    g.answers[s3] = "bad json"; g.answers[s4] = "missing";
    letTimePass(); job.state = "JOB_STATE_SUCCEEDED"; g.reset(); t = await runTick(deps);
    ok("day: good answers are stored and wait for the teacher's review", status(s1) === "needs_review" && status(s2) === "needs_review", t);
    ok("day: transcript, proposed topic and token counts are saved",
      one(`SELECT transcript FROM biz_001.sakha_transcripts WHERE session_id = '${s1}'`) === "Teacher: Open your books.\nStudent: [unclear]"
      && one(`SELECT count(*) || ' ' || max(sub_concept_id::text) FROM biz_001.sakha_coverage WHERE session_id = '${s1}'`) === "1 70000000-0000-0000-0000-000000000001"
      && one(`SELECT tokens_in || ' ' || tokens_out || ' ' || model_version FROM biz_001.sakha_batch_items WHERE session_id = '${s1}'`) === "77000 8000 gemini-3.5-flash-lite");
    ok("day: a cut-off answer and a missing answer put their recordings back in the queue", status(s3) === "uploaded" && status(s4) === "uploaded");
    ok("day: the audio and the request list are removed from Google afterwards", g.audioFiles().length === 0 && !g.files[job.input], Object.keys(g.files));
    g.reset(); t = await runTick(deps);
    ok("day: the second try waits (30 minutes)", t.new_batches === 0 && g.calls.length === 0, t);

    // Second try: Google lets the job expire. Third try: both good.
    letTimePass(); t = await runTick(deps);
    const job2 = g.jobList()[1];
    ok("day: second try goes out as its own job with the two recordings", t.new_batches === 1 && job2 && job2.requests.length === 2, t);
    letTimePass(); job2.state = "JOB_STATE_EXPIRED"; t = await runTick(deps);
    ok("day: an expired job puts its recordings back again", status(s3) === "uploaded" && status(s4) === "uploaded" && t.worked[0].did === "ended EXPIRED", t);
    delete g.answers[s3]; delete g.answers[s4];
    letTimePass(); t = await runTick(deps);
    const job3 = g.jobList()[2];
    letTimePass(); job3.state = "JOB_STATE_SUCCEEDED"; t = await runTick(deps);
    ok("day: third try succeeds; every recording of the day is ready for review", [s1, s2, s3, s4].every((s) => status(s) === "needs_review"), t);

    // Three failures in a row end in a plain message for the teacher.
    const s5 = record(B, SC, 1);
    g.answers[s5] = "error";
    for (let i = 0; i < 3; i++) { letTimePass(); await runTick(deps); letTimePass(); g.jobList().at(-1).state = "JOB_STATE_SUCCEEDED"; await runTick(deps); }
    ok("day: after three tries the teacher sees why", status(s5) === "failed" && reason(s5) === "Google could not read this recording: internal. Sakha tried 3 times.", reason(s5));

    // A period too long for one pass fails at once: another try would cost money and fail again.
    const s6 = record(B, SC, 1);
    g.answers[s6] = "too long";
    await runTick(deps); letTimePass(); g.jobList().at(-1).state = "JOB_STATE_SUCCEEDED"; await runTick(deps);
    ok("day: a period too long for one pass fails at once, with no second try", status(s6) === "failed" && /too long for one pass/.test(reason(s6))
      && one(`SELECT count(*) FROM biz_001.sakha_batch_items WHERE session_id = '${s6}'`) === "1", reason(s6));

    // A recording with no audio in storage fails by itself; the rest of its batch still goes.
    const s7 = record(B, SC, 1), s8 = record(B, SC, 1);
    for (const p of Object.keys(store)) if (p.startsWith(s7 + "/")) delete store[p];
    t = await runTick(deps);
    ok("day: a recording with no audio fails by itself; the other one still goes", status(s7) === "failed" && reason(s7) === "No audio was uploaded for this recording."
      && status(s8) === "processing" && g.jobList().at(-1).requests.length === 1, { t, r: reason(s7) });
    letTimePass(); g.jobList().at(-1).state = "JOB_STATE_SUCCEEDED"; await runTick(deps);

    // The connection drops right after Google created the job: the next run finds that job, it does not pay twice.
    const s9 = record(B, SC, 1);
    const before = g.jobList().length;
    failRpcOnce = "sakha_batch_submitted";
    t = await runTick(deps);
    ok("crash: the job exists at Google but was not written down", g.jobList().length === before + 1 && /connection lost/.test(t.worked[0].did)
      && one(`SELECT state FROM biz_001.sakha_batches ORDER BY created_at DESC LIMIT 1`) === "staging", t);
    one(`UPDATE biz_001.sakha_batches SET locked_until = NULL WHERE state = 'staging'`);
    t = await runTick(deps);
    ok("crash: the next run adopts the same job instead of creating a second one", g.jobList().length === before + 1
      && one(`SELECT gemini_batch FROM biz_001.sakha_batches ORDER BY created_at DESC LIMIT 1`) === g.jobList().at(-1).name, t);
    letTimePass(); g.jobList().at(-1).state = "JOB_STATE_SUCCEEDED"; await runTick(deps);
    ok("crash: and its answer is stored", status(s9) === "needs_review");

    // Google refuses uploads for five runs: the batch is given up and its recording waits for a later try.
    const s10 = record(B, SC, 1);
    g.failUploads = 99;
    for (let i = 0; i < 5; i++) { one(`UPDATE biz_001.sakha_batches SET locked_until = NULL WHERE state = 'staging'`); t = await runTick(deps); }
    ok("outage: after five failed runs the batch is closed and the recording is queued again", status(s10) === "uploaded"
      && one(`SELECT state || ' ' || stage_errors FROM biz_001.sakha_batches ORDER BY created_at DESC LIMIT 1`) === "failed 4"
      && one(`SELECT outcome FROM biz_001.sakha_batch_items WHERE session_id = '${s10}'`) === "retry", t);
    g.failUploads = 0; letTimePass(); await runTick(deps); letTimePass(); g.jobList().at(-1).state = "JOB_STATE_SUCCEEDED"; await runTick(deps);
    ok("outage: when Google is back the recording goes through", status(s10) === "needs_review");

    // Out of time: a run that has used up its time stops cleanly and the next one carries on.
    const s11 = record(B, SC, 1), s12 = record(B, SC, 1);
    let clock = 0;
    t = await runTick({ ...deps, now: () => (clock += 60000), budgetMs: 150000 });
    ok("time: a run stops when its time is up", /more audio to send|left for the next run/.test(t.worked[0].did) && status(s12) === "processing", t);
    t = await runTick(deps);
    letTimePass(); g.jobList().at(-1).state = "JOB_STATE_SUCCEEDED"; await runTick(deps);
    ok("time: the next run finishes the job", status(s11) === "needs_review" && status(s12) === "needs_review", t);

    ok("the pretend Google saw only calls it understands", g.problems.length === 0, g.problems);
    const cost = one(`SELECT sum(tokens_in) || ' ' || sum(tokens_out) || ' ' || count(*) FROM biz_001.sakha_batch_items WHERE outcome = 'stored'`).split(" ");
    console.log("       stored " + cost[2] + " recordings; token counts kept for the real bill: " + cost[0] + " in, " + cost[1] + " out");
  }
}

console.log(pass + " passed, " + fail + " failed");
if (fail) process.exit(1);
