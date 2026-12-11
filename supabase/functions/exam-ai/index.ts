// exam-ai: three AI helpers for exams. Each runs for a signed-in teacher or principal, and the
// database decides what that person may see. Refusals come back as { error } with status 200,
// because the app's functions.invoke hides the body of any other status.
//
//   { action: "suggest", class, section, subject_id, chapter_id?, written, mcq, fill, use_old }
//        -> { suggestions: [{ type, text, marks, sub_concept_id, topic, answer, why, source }] }
//        The teacher adds the ones she wants to her paper. Nothing is added by itself.
//   { action: "read_old_paper", id }   -> { ok, questions }     reads an uploaded old paper once
//   { action: "read_sheet", paper_id, image, mime }  -> { rows: [{ q_no, label, marks, code, sure }], total }
//        Reads the marks table of a front page photo. The photo is not stored. The teacher checks and saves.
//
// Secrets: GEMINI_API_KEY (required). EXAM_AI_MODEL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";

const DEFAULT_MODEL = "gemini-2.5-flash";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const clamp = (v: unknown, lo: number, hi: number) => Math.min(hi, Math.max(lo, Math.floor(Number(v) || 0)));
const isId = (v: unknown) => typeof v === "string" && /^[0-9a-f-]{36}$/i.test(v);
const TYPES = ["written", "mcq", "fill"];

async function gemini(apiKey: string, model: string, parts: unknown[], schema: unknown, maxTokens: number): Promise<any> {
  const generationConfig: Record<string, unknown> = { temperature: 0.4, responseMimeType: "application/json", responseSchema: schema, maxOutputTokens: maxTokens };
  if (model.startsWith("gemini-2.5-flash")) generationConfig.thinkingConfig = { thinkingBudget: 0 };
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 110000);
  let res: Response;
  try {
    res = await fetch("https://generativelanguage.googleapis.com/v1beta/models/" + encodeURIComponent(model) + ":generateContent", {
      method: "POST", signal: ctrl.signal, headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
      body: JSON.stringify({ contents: [{ role: "user", parts }], generationConfig }),
    });
  } catch (e) {
    throw new Error("The AI did not answer in time. Try again.");
  } finally { clearTimeout(timer); }
  if (!res.ok) throw new Error("The AI refused the request (" + res.status + ").");
  const out = await res.json();
  const cand = out && out.candidates && out.candidates[0];
  const text = cand && cand.content && Array.isArray(cand.content.parts)
    ? cand.content.parts.filter((p: any) => typeof p.text === "string" && !p.thought).map((p: any) => p.text).join("") : "";
  if (!text) throw new Error("The AI returned an empty answer. Try again.");
  try { return JSON.parse(text.trim().replace(/^```[a-zA-Z]*\s*/, "").replace(/```\s*$/, "")); }
  catch (e) { throw new Error("The AI answer could not be read. Try again."); }
}

const SUGGEST_SCHEMA = { type: "OBJECT", required: ["questions"], properties: { questions: { type: "ARRAY", items: { type: "OBJECT",
  required: ["type", "text", "marks", "topic_key", "answer", "why"],
  properties: { type: { type: "STRING" }, text: { type: "STRING" }, marks: { type: "NUMBER" }, topic_key: { type: "STRING" },
    options: { type: "ARRAY", items: { type: "STRING" } }, answer: { type: "STRING" }, why: { type: "STRING" }, old_ref: { type: "STRING" } } } } } };
const OLD_SCHEMA = { type: "OBJECT", required: ["questions"], properties: {
  questions: { type: "ARRAY", items: { type: "OBJECT", required: ["no", "text", "type"],
    properties: { no: { type: "STRING" }, text: { type: "STRING" }, marks: { type: "NUMBER" }, type: { type: "STRING" } } } },
  total_marks: { type: "NUMBER" },
  sections: { type: "ARRAY", items: { type: "OBJECT", properties: { name: { type: "STRING" }, questions: { type: "NUMBER" }, marks_each: { type: "NUMBER" }, type: { type: "STRING" } } } } } };
const SHEET_SCHEMA = { type: "OBJECT", required: ["rows"], properties: {
  rows: { type: "ARRAY", items: { type: "OBJECT", required: ["label", "sure"],
    properties: { label: { type: "STRING" }, marks: { type: "NUMBER" }, empty: { type: "BOOLEAN" }, code: { type: "STRING" }, sure: { type: "BOOLEAN" } } } },
  total: { type: "NUMBER" } } };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return reply({ error: "Use POST." }, 405);
  const url = Deno.env.get("SUPABASE_URL"), serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const publicKey = req.headers.get("apikey") || Deno.env.get("SUPABASE_ANON_KEY") || "";
  const apiKey = Deno.env.get("GEMINI_API_KEY"), model = Deno.env.get("EXAM_AI_MODEL") || DEFAULT_MODEL;
  if (!url || !serviceKey || !publicKey) return reply({ error: "The server is not set up." });
  const auth = req.headers.get("Authorization") || "";
  if (!/^Bearer\s+\S+/i.test(auth)) return reply({ error: "Sign in first." });
  if (!apiKey) return reply({ error: "The AI helper is not switched on yet (GEMINI_API_KEY is not set)." });
  let body: any = null;
  try { body = await req.json(); } catch (e) { body = null; }
  if (!body || typeof body.action !== "string") return reply({ error: "Nothing was asked." });

  const asUser = createClient(url, publicKey, { db: { schema: "biz_001" }, auth: { persistSession: false }, global: { headers: { Authorization: auth } } });
  const admin = createClient(url, serviceKey, { db: { schema: "biz_001" }, auth: { persistSession: false } });

  try {
    // ── 1. Suggest questions for a paper ──
    if (body.action === "suggest") {
      if (!isId(body.subject_id)) return reply({ error: "Choose a subject first." });
      const want = { written: clamp(body.written, 0, 15), mcq: clamp(body.mcq, 0, 15), fill: clamp(body.fill, 0, 15) };
      const asked = want.written + want.mcq + want.fill;
      if (asked < 1 || asked > 25) return reply({ error: "Ask for between 1 and 25 questions." });
      const ctx = await asUser.rpc("paper_assist_context", { p_class: String(body.class || ""), p_section: String(body.section || ""),
        p_subject_id: body.subject_id, p_chapter_id: isId(body.chapter_id) ? body.chapter_id : null });
      if (ctx.error) return reply({ error: ctx.error.message });
      const c = ctx.data || {}, topics: any[] = (c.topics || []).slice(0, 160);
      if (!topics.length) return reply({ error: "No topics are loaded for this subject yet, so the assistant has nothing to write from." });
      const keyOf: Record<string, any> = {};
      const topicLines = topics.map((t, i) => {
        keyOf["T" + (i + 1)] = t;
        return "T" + (i + 1) + ": Ch " + t.chapter_no + " " + t.chapter + " - " + t.topic +
          (Number(t.gaps) > 0 ? "  [" + t.gaps + " students still weak here" + ((t.mistakes || []).length ? "; mistakes: " + t.mistakes.join(", ") : "") + "]" : "");
      });
      const old: any[] = body.use_old ? (c.old || []) : [];
      const oldRef: Record<string, string> = {}, oldLines: string[] = [];
      old.forEach((p, i) => {
        oldLines.push("PAPER P" + (i + 1) + ": " + p.title + (p.year ? " (" + p.year + ")" : "") + ", " + (p.kind === "board" ? "board paper" : "school paper") +
          (p.pattern ? ". Pattern: " + JSON.stringify(p.pattern).slice(0, 400) : ""));
        (p.questions || []).forEach((q: any, j: number) => {
          const ref = "P" + (i + 1) + "Q" + (j + 1); oldRef[ref] = String(q.text || "");
          oldLines.push("  " + ref + " [" + (q.type || "written") + (q.marks ? ", " + q.marks + " marks" : "") + "]: " + String(q.text || "").slice(0, 400));
        });
      });
      const prompt = [
        "You help a school teacher in Telangana, India set an exam paper. The school follows the Telangana state (SCERT) syllabus.",
        "Class " + c.class + ", subject " + c.subject + ". Write exactly: " + want.written + " written-answer questions, " + want.mcq +
          " multiple-choice questions (4 options, one right), " + want.fill + " fill-in-the-blank questions.",
        "",
        "Rules:",
        "- Every question tests ONE topic from the list. Give its key (T1, T2, ...) exactly.",
        "- Prefer topics marked with students still weak, and write those questions so that the listed mistake would show up.",
        "- Stay at the level of the class and inside the state syllabus. Plain exam English. No page or exercise numbers.",
        "- marks: 1 for multiple choice and fill in the blank; 2, 4 or 8 for written answers depending on length.",
        "- answer: the right answer (for written answers, the key points a full answer must have).",
        "- why: one short sentence for the teacher on why this question was chosen.",
        "- For multiple choice put the four options in options, not in the text.",
        old.length ? "- You may reuse a question from the old papers below WORD FOR WORD when it fits; then give its reference in old_ref (for example P1Q3). Also follow the old papers' pattern for marks and style. Write the others fresh."
                   : "- Leave old_ref empty.",
        "",
        "TOPICS", ...topicLines,
        ...(old.length ? ["", "OLD PAPERS", ...oldLines] : []),
      ].join("\n");
      const out = await gemini(apiKey, model, [{ text: prompt }], SUGGEST_SCHEMA, 12000);
      const suggestions: any[] = [];
      for (const q of (out && Array.isArray(out.questions) ? out.questions : [])) {
        const t = keyOf[String(q.topic_key || "").trim().toUpperCase()];
        const type = TYPES.includes(q.type) ? q.type : /choice|mcq/i.test(String(q.type)) ? "mcq" : /fill|blank/i.test(String(q.type)) ? "fill" : "written";
        let text = String(q.text || "").trim();
        const marks = Number(q.marks);
        if (!t || text.length < 5 || !(marks > 0) || marks > 20) continue;
        const ref = String(q.old_ref || "").trim().toUpperCase(), fromOld = !!oldRef[ref];
        if (fromOld) text = oldRef[ref].trim();
        const opts = Array.isArray(q.options) ? q.options.filter((x: unknown) => typeof x === "string" && x.trim()).slice(0, 4) : [];
        if (type === "mcq" && !fromOld) { if (opts.length !== 4) continue; text += "\n" + opts.map((o: string, i: number) => "(" + "abcd"[i] + ") " + o.trim()).join("   "); }
        suggestions.push({ type, text: text.slice(0, 1900), marks, sub_concept_id: t.id, topic: t.topic, chapter_no: t.chapter_no, chapter: t.chapter,
          gaps: Number(t.gaps) || 0, answer: String(q.answer || "").slice(0, 600), why: String(q.why || "").slice(0, 240), source: fromOld ? "old_paper" : "ai" });
        if (suggestions.length >= asked + 2) break;
      }
      const who = await asUser.auth.getUser();
      if (who.data && who.data.user) {
        const logged = await admin.rpc("paper_assist_log_add", { p_auth: who.data.user.id, p_class: String(body.class || ""), p_section: String(body.section || ""),
          p_subject_id: body.subject_id, p_asked: asked, p_returned: suggestions.length, p_from_old: suggestions.filter((s) => s.source === "old_paper").length, p_model: model });
        if (logged.error) console.error("[exam-ai] log failed", logged.error.message);
      }
      if (!suggestions.length) return reply({ error: "The assistant did not return usable questions. Try again." });
      return reply({ suggestions, old_papers: old.length });
    }

    // ── 2. Read an uploaded old paper once ──
    if (body.action === "read_old_paper") {
      if (!isId(body.id)) return reply({ error: "Which paper?" });
      const info = await asUser.rpc("old_paper_for_read", { p_id: body.id });
      if (info.error) return reply({ error: info.error.message });
      const fail = async (reason: string) => { await admin.rpc("old_paper_store", { p_id: body.id, p_ok: false, p_questions: null, p_pattern: null, p_reason: reason }); return reply({ error: reason }); };
      const file = await admin.storage.from("old-papers").download(info.data.path);
      if (file.error || !file.data) return await fail("The file could not be opened. Upload it again.");
      const bytes = new Uint8Array(await file.data.arrayBuffer());
      if (bytes.length > 8 * 1024 * 1024) return await fail("The file is larger than 8 MB.");
      const path = String(info.data.path), mime = path.endsWith(".pdf") ? "application/pdf" : path.endsWith(".png") ? "image/png" : "image/jpeg";
      let out: any;
      try {
        out = await gemini(apiKey, model, [{ inlineData: { mimeType: mime, data: encodeBase64(bytes) } }, { text: [
          "This is an old question paper: Class " + info.data.class + ", " + info.data.subject + ".",
          "Copy every question exactly as printed, word for word. Give sub-parts as separate questions with their own numbers (for example 3(a)).",
          "For each question give: no, text, marks (leave out if not printed), type (written, mcq or fill). For multiple choice keep the options inside the text.",
          "Also give the pattern: total_marks and sections (name, number of questions, marks_each, type). Do not add or correct anything. JSON only.",
        ].join("\n") }], OLD_SCHEMA, 16000);
      } catch (e) { return await fail(e instanceof Error ? e.message : "The paper could not be read."); }
      const questions = (out && Array.isArray(out.questions) ? out.questions : [])
        .map((q: any) => ({ no: String(q.no || "").slice(0, 12), text: String(q.text || "").trim().slice(0, 1900),
          marks: Number(q.marks) > 0 ? Number(q.marks) : null, type: TYPES.includes(q.type) ? q.type : "written" }))
        .filter((q: any) => q.text.length >= 5).slice(0, 150);
      if (!questions.length) return await fail("No questions could be read from this file. A clearer scan may work.");
      const pattern = { total_marks: Number(out.total_marks) > 0 ? Number(out.total_marks) : null, sections: Array.isArray(out.sections) ? out.sections.slice(0, 12) : [] };
      const stored = await admin.rpc("old_paper_store", { p_id: body.id, p_ok: true, p_questions: questions, p_pattern: pattern, p_reason: null });
      if (stored.error) return reply({ error: "The paper was read but could not be saved: " + stored.error.message });
      return reply({ ok: true, questions: questions.length });
    }

    // ── 3. Read the marks table from a photo of a front page. Nothing is stored here. ──
    if (body.action === "read_sheet") {
      if (!isId(body.paper_id)) return reply({ error: "Which paper?" });
      const image = typeof body.image === "string" ? body.image : "";
      if (image.length < 2000 || image.length > 6000000) return reply({ error: "The photo is missing or too large. Take it again." });
      const sheet = await asUser.rpc("exam_results_sheet", { p_paper_id: body.paper_id });
      if (sheet.error) return reply({ error: sheet.error.message });
      const d = sheet.data || {};
      if (!d.can_edit) return reply({ error: "Only the teacher of this paper can enter its marks." });
      const qs: any[] = d.questions || [], codes: string[] = (d.codes || []).map((c: any) => String(c.code));
      const out = await gemini(apiKey, model, [{ inlineData: { mimeType: body.mime === "image/png" ? "image/png" : "image/jpeg", data: image } }, { text: [
        "This photo shows the printed front page of a student's answer sheet. It has a marks table with one row per question.",
        "Each row has: the question number, a box where the teacher wrote the marks by hand, then small circles in this order from left to right: " + codes.join(", ") + ".",
        "A circle that is filled in or shaded is the selected one. At most one circle per row is selected.",
        "The rows, top to bottom: " + qs.map((q) => "Q" + q.label + " (max " + Number(q.max_marks) + ")").join("; ") + ".",
        "For each row give: label (the question number as listed), marks (the number in the box), empty (true when the box has nothing written),",
        "code (the selected circle's code, or an empty string when none is filled), sure (false when the writing or the circle is unclear).",
        "Also give total: the number written in the Total row. Never guess: when something is unclear, leave marks out and set sure to false. JSON only.",
      ].join("\n") }], SHEET_SCHEMA, 4000);
      const byLabel: Record<string, any> = {};
      (out && Array.isArray(out.rows) ? out.rows : []).forEach((r: any) => { byLabel[String(r.label || "").replace(/^Q\s*/i, "").trim().toLowerCase()] = r; });
      const rows = qs.map((q) => {
        const r = byLabel[String(q.label).trim().toLowerCase()] || null, max = Number(q.max_marks);
        const has = r && !r.empty && typeof r.marks === "number" && r.marks >= 0 && r.marks <= max;
        const code = r && codes.includes(String(r.code || "").trim().toUpperCase()) ? String(r.code).trim().toUpperCase() : "";
        return { q_no: q.q_no, label: q.label, marks: has ? r.marks : null, empty: !!(r && r.empty), code, sure: !!(r && r.sure && (has || r.empty)) };
      });
      return reply({ rows, total: out && typeof out.total === "number" ? out.total : null });
    }
    return reply({ error: "Unknown request." });
  } catch (e) {
    const reason = e instanceof Error ? e.message : String(e);
    console.error("[exam-ai] failed", body.action, reason);
    return reply({ error: reason });
  }
});
