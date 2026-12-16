// paper-plan: plans a whole exam paper at a level the teacher chooses (easy, medium, tough).
//
//   { class, section, subject_id, level, written, mcq, fill, chapter_id? }
//     -> { plan: { level, total_marks, weak_marks, has_data, class_size, hardness: { easy, medium, hard }, weak_topics: [{ topic, gaps }], notes: [] },
//          suggestions: [{ type, text, marks, sub_concept_id, topic, chapter_no, chapter, gaps, hardness, weak, answer, why, source: "ai" }] }
//
// What makes a paper tough is decided HERE, by arithmetic the teacher can read, not by the AI:
//   1. the share of marks placed on topics where this class still has open learning gaps, and
//   2. how hard each question is (one step / two steps / several ideas together).
// The AI only writes the wording of each planned question. The teacher reads every one and adds what she wants.
// The database decides what the caller may see (paper_plan_context serves a teacher of that subject only).
// Refusals come back as { error } with status 200. Secrets: GEMINI_API_KEY, optional EXAM_AI_MODEL.
import { createClient } from "npm:@supabase/supabase-js@2";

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

const SCHEMA = { type: "OBJECT", required: ["questions"], properties: { questions: { type: "ARRAY", items: { type: "OBJECT",
  required: ["slot", "text", "answer"],
  properties: { slot: { type: "STRING" }, text: { type: "STRING" }, options: { type: "ARRAY", items: { type: "STRING" } }, answer: { type: "STRING" } } } } } };

async function gemini(apiKey: string, model: string, prompt: string): Promise<any> {
  const generationConfig: Record<string, unknown> = { temperature: 0.4, responseMimeType: "application/json", responseSchema: SCHEMA, maxOutputTokens: 14000 };
  if (model.startsWith("gemini-2.5-flash")) generationConfig.thinkingConfig = { thinkingBudget: 0 };
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 110000);
  let res: Response;
  try {
    res = await fetch("https://generativelanguage.googleapis.com/v1beta/models/" + encodeURIComponent(model) + ":generateContent", {
      method: "POST", signal: ctrl.signal, headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
      body: JSON.stringify({ contents: [{ role: "user", parts: [{ text: prompt }] }], generationConfig }),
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

// PLAN-START (plain JavaScript on purpose: tests/plan_test.js runs this block as it is)
// share of QUESTIONS aimed at the class's weak topics, and the mix of easy / medium / hard questions
const LEVELS = {
  easy:   { weak: 0.15, mix: [0.5, 0.4, 0.1], name: "Easy" },
  medium: { weak: 0.35, mix: [0.25, 0.5, 0.25], name: "Medium" },
  tough:  { weak: 0.6, mix: [0.15, 0.35, 0.5], name: "Tough" },
};
const WRITTEN_MARKS = [2, 2, 4, 4, 8];
const HARD_TEXT = {
  easy: "EASY: direct recall or one step.",
  medium: "MEDIUM: two steps, or the idea applied to a case the textbook does not show.",
  hard: "HARD: combines more than one idea, works backwards, or asks the student to judge a method. Never just bigger numbers.",
};

// The plan: which topic, which kind, how many marks and how hard, for every question. No AI here.
function buildPlan(topics, classSize, levelKey, want) {
  const level = LEVELS[levelKey] || LEVELS.medium;
  const slots = [];
  for (let i = 0; i < want.mcq; i++) slots.push({ type: "mcq", marks: 1 });
  for (let i = 0; i < want.fill; i++) slots.push({ type: "fill", marks: 1 });
  for (let i = 0; i < want.written; i++) slots.push({ type: "written", marks: WRITTEN_MARKS[i % WRITTEN_MARKS.length] });
  const n = slots.length;
  const hasData = topics.some((t) => Number(t.tested) > 0);
  const weak = topics.filter((t) => Number(t.gaps) > 0).sort((a, b) => Number(b.gaps) - Number(a.gaps));
  const rest = topics.filter((t) => !(Number(t.gaps) > 0));
  let nWeak = hasData && weak.length ? Math.round(n * level.weak) : 0;
  if (levelKey === "tough" && weak.length && nWeak < 1) nWeak = 1;
  if (!rest.length) nWeak = n;
  nWeak = Math.min(nWeak, n);
  // tough: the weak topics carry the biggest questions; easy: the smallest; medium: spread across all sizes
  const sorted = slots.map((_, i) => i).sort((x, y) => slots[y].marks - slots[x].marks);
  const weakIdx = levelKey === "tough" ? sorted.slice(0, nWeak) : levelKey === "easy" ? sorted.slice(n - nWeak)
    : Array.from({ length: nWeak }, (_, k) => sorted[Math.floor((k + 0.5) * n / nWeak)]);
  const restIdx = sorted.filter((i) => weakIdx.indexOf(i) < 0);
  weakIdx.forEach((si, k) => { slots[si].topic = weak[k % weak.length]; slots[si].weak = true; });
  restIdx.forEach((si, j) => {
    const pool = rest.length ? rest : weak;
    slots[si].topic = pool[Math.min(pool.length - 1, Math.floor((j + 0.5) * pool.length / restIdx.length))]; slots[si].weak = false;
  });
  // hardness: the hard questions go to the questions with the most marks
  const nHard = Math.round(n * level.mix[2]), nEasy = Math.round(n * level.mix[0]);
  const byMarks = slots.map((_, i) => i).sort((a, b) => slots[b].marks - slots[a].marks);
  byMarks.forEach((si, k) => { slots[si].hardness = k < nHard ? "hard" : k >= n - nEasy ? "easy" : "medium"; });
  const total = slots.reduce((a, s) => a + s.marks, 0), weakMarks = slots.filter((s) => s.weak).reduce((a, s) => a + s.marks, 0);
  const used = {};
  slots.filter((s) => s.weak).forEach((s) => { used[s.topic.id] = { topic: s.topic.topic, gaps: Number(s.topic.gaps) }; });
  const notes = [];
  if (!hasData) notes.push("No exam of this class has been marked question by question yet, so the app does not know its weak topics. This paper's level comes only from how hard the questions are. After the first marked exam, the level will also use the class's weak topics.");
  else if (!weak.length) notes.push("This class has no open learning gap in the chosen chapters, so no question could be aimed at a weak topic. The level comes only from how hard the questions are.");
  return { slots, plan: { level: levelKey in LEVELS ? levelKey : "medium", level_name: level.name, questions: n, total_marks: total, weak_marks: weakMarks, weak_questions: slots.filter((s) => s.weak).length,
    has_data: hasData, class_size: classSize,
    hardness: { easy: slots.filter((s) => s.hardness === "easy").length, medium: slots.filter((s) => s.hardness === "medium").length, hard: slots.filter((s) => s.hardness === "hard").length },
    weak_topics: Object.values(used), notes } };
}

// PLAN-END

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
  if (!body || !isId(body.subject_id)) return reply({ error: "Choose a subject first." });
  if (!LEVELS[String(body.level)]) return reply({ error: "Choose Easy, Medium or Tough." });
  const want = { written: clamp(body.written, 0, 20), mcq: clamp(body.mcq, 0, 20), fill: clamp(body.fill, 0, 20) };
  const asked = want.written + want.mcq + want.fill;
  if (asked < 3 || asked > 30) return reply({ error: "A planned paper needs between 3 and 30 questions." });

  const asUser = createClient(url, publicKey, { db: { schema: "biz_001" }, auth: { persistSession: false }, global: { headers: { Authorization: auth } } });
  const admin = createClient(url, serviceKey, { db: { schema: "biz_001" }, auth: { persistSession: false } });
  try {
    const ctx = await asUser.rpc("paper_plan_context", { p_class: String(body.class || ""), p_section: String(body.section || ""), p_subject_id: body.subject_id });
    if (ctx.error) return reply({ error: ctx.error.message });
    const c = ctx.data || {};
    let topics: any[] = c.topics || [];
    if (isId(body.chapter_id)) topics = topics.filter((t) => t.chapter_id === body.chapter_id);
    if (!topics.length) return reply({ error: "No topics are loaded for this subject or chapter yet, so there is nothing to plan from." });
    const { slots, plan } = buildPlan(topics, Number(c.class_size) || 0, String(body.level), want);

    const lines = slots.map((s, i) => "S" + (i + 1) + ": " + (s.type === "mcq" ? "multiple choice (4 options, one right)" : s.type === "fill" ? "fill in the blank" : "written answer") +
      ", " + s.marks + " mark" + (s.marks === 1 ? "" : "s") + ", " + s.hardness.toUpperCase() + ". Topic: Chapter " + s.topic.chapter_no + " " + s.topic.chapter + " - " + s.topic.topic);
    const prompt = [
      "You help a school teacher in Telangana, India set an exam paper. The school follows the Telangana state (SCERT) syllabus.",
      "Class " + c.class + ", subject " + c.subject + ". Write exactly one question for each slot below. Keep the slot's kind, marks, topic and level.",
      "",
      "Levels:", "- " + HARD_TEXT.easy, "- " + HARD_TEXT.medium, "- " + HARD_TEXT.hard,
      "",
      "Rules:",
      "- Stay at the level of the class and inside the state syllabus. Plain exam English. No page or exercise numbers.",
      "- A written answer worth more marks needs a longer answer, not a harder idea than the slot's level.",
      "- For multiple choice put the four options in options, not in the text. The wrong options must be answers a student gets from a real mistake.",
      "- answer: the right answer (for written answers, the key points a full answer must have).",
      "- slot: the slot key exactly (S1, S2, ...).",
      "",
      "SLOTS", ...lines,
    ].join("\n");
    const out = await gemini(apiKey, model, prompt);
    const bySlot: Record<string, any> = {};
    for (const q of (out && Array.isArray(out.questions) ? out.questions : [])) bySlot[String(q.slot || "").trim().toUpperCase()] = q;
    const suggestions: any[] = [];
    slots.forEach((s, i) => {
      const q = bySlot["S" + (i + 1)];
      if (!q) return;
      let text = String(q.text || "").trim();
      if (text.length < 5) return;
      const opts = Array.isArray(q.options) ? q.options.filter((x: unknown) => typeof x === "string" && x.trim()).slice(0, 4) : [];
      if (s.type === "mcq") { if (opts.length !== 4) return; text += "\n" + opts.map((o: string, k: number) => "(" + "abcd"[k] + ") " + o.trim()).join("   "); }
      const gaps = Number(s.topic.gaps) || 0, tested = Number(s.topic.tested) || 0;
      const why = s.weak ? gaps + " of " + plan.class_size + " students have an open gap on this topic"
        : tested > 0 ? "Tested before; " + (gaps ? gaps + " student(s) still have a gap" : "no open gap in this class") : "Not tested in this class yet";
      suggestions.push({ type: s.type, text: text.slice(0, 1900), marks: s.marks, sub_concept_id: s.topic.id, topic: s.topic.topic, chapter_no: s.topic.chapter_no, chapter: s.topic.chapter,
        gaps, hardness: s.hardness, weak: !!s.weak, answer: String(q.answer || "").slice(0, 600), why, source: "ai" });
    });
    const who = await asUser.auth.getUser();
    if (who.data && who.data.user) {
      const logged = await admin.rpc("paper_assist_log_add", { p_auth: who.data.user.id, p_class: String(body.class || ""), p_section: String(body.section || ""),
        p_subject_id: body.subject_id, p_asked: asked, p_returned: suggestions.length, p_from_old: 0, p_model: model });
      if (logged.error) console.error("[paper-plan] log failed", logged.error.message);
    }
    if (!suggestions.length) return reply({ error: "The assistant did not return usable questions. Try again." });
    if (suggestions.length < slots.length) plan.notes.push((slots.length - suggestions.length) + " planned question(s) came back unusable and were left out. Ask again or write them yourself.");
    return reply({ plan, suggestions });
  } catch (e) {
    console.error("[paper-plan]", e);
    return reply({ error: String((e && (e as Error).message) || "Something went wrong. Try again.") });
  }
});
