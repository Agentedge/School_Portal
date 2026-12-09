// Question generator. Called by the database (ae_curriculum.qgen_dispatch), never by the apps.
//
//   POST /functions/v1/qgen   { "run": "<row id>", "token": "<row token>", "step": "write" | "solve" }
//
//   write : the model writes 12 questions for one topic from its brief; the rules are checked here;
//           a set that breaks a rule is thrown away and the reasons go into the next try (3 tries).
//   solve : the model gets the questions WITHOUT the answer key and solves them; any disagreement
//           with the key marks the topic "disputed" for a person to look at.
//
// There is no sign-in on this function. The row id plus its random token is the key, and the
// database only hands a job over when the row is waiting for exactly that step.
// Secrets: GEMINI_API_KEY. One model call per request (a call can take close to two minutes).
import { createClient } from "npm:@supabase/supabase-js@2";
import { buildSolvePrompt, buildWritePrompt, checkQuestions, compareSolve, parseJson } from "./logic.ts";

function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

async function askModel(apiKey: string, model: string, prompt: string, temperature: number) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 138000);
  try {
    const res = await fetch(
      "https://generativelanguage.googleapis.com/v1beta/models/" + encodeURIComponent(model) + ":generateContent",
      {
        method: "POST", signal: ctrl.signal,
        headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: prompt }] }],
          generationConfig: { temperature, responseMimeType: "application/json", maxOutputTokens: 40000 },
        }),
      },
    );
    if (!res.ok) return { error: "model refused (" + res.status + "): " + (await res.text()).slice(0, 200), usage: null, data: null };
    const out = await res.json();
    const cand = out && out.candidates && out.candidates[0];
    const text = cand && cand.content && Array.isArray(cand.content.parts)
      ? cand.content.parts.filter((p: any) => typeof p.text === "string" && !p.thought).map((p: any) => p.text).join("")
      : "";
    const u = out.usageMetadata || {};
    const usage = { model, in: u.promptTokenCount || 0, out: u.candidatesTokenCount || 0, think: u.thoughtsTokenCount || 0 };
    if (!text) return { error: "model returned an empty answer (" + String(cand && cand.finishReason) + ")", usage, data: null };
    const data = parseJson(text);
    if (!data) return { error: "model answer was not valid JSON", usage, data: null };
    return { error: null, usage, data };
  } catch (e) {
    return { error: "model did not answer in time", usage: null, data: null };
  } finally {
    clearTimeout(timer);
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(405, { error: "Use POST." });
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!url || !serviceKey || !apiKey) return reply(500, { error: "Server is not configured." });

  let body: any = null;
  try { body = await req.json(); } catch (e) { body = null; }
  const isId = (x: unknown) => typeof x === "string" && /^[0-9a-f-]{36}$/i.test(x);
  if (!body || !isId(body.run) || !isId(body.token) || (body.step !== "write" && body.step !== "solve")) {
    return reply(400, { error: "Bad request." });
  }
  const step: "write" | "solve" = body.step;
  const admin = createClient(url, serviceKey, { db: { schema: "biz_001" }, auth: { persistSession: false } });
  const taken = await admin.rpc("qgen_take", { p_run: body.run, p_token: body.token, p_step: step });
  if (taken.error) return reply(403, { error: "Not accepted." });
  const job = taken.data;

  const store = async (ok: boolean, payload: Record<string, unknown>) => {
    const s = await admin.rpc("qgen_store", { p_run: body.run, p_token: body.token, p_step: step, p_ok: ok, p_payload: payload });
    if (s.error) console.error("[qgen] store failed", s.error.message);
    return s.error ? "store failed" : s.data;
  };

  if (step === "write") {
    const got = await askModel(apiKey, job.model, buildWritePrompt(job), 0.5);
    if (got.error) return reply(200, { status: await store(false, { error: got.error, usage: got.usage, problems: job.problems || null }) });
    const res = checkQuestions(job, got.data);
    const payload: Record<string, unknown> = { usage: got.usage, questions: res.questions };
    if (!res.ok) payload.problems = res.problems;
    return reply(200, { status: await store(res.ok, payload), problems: res.problems.length });
  }

  const got = await askModel(apiKey, job.model, buildSolvePrompt(job), 0);
  if (got.error) return reply(200, { status: await store(false, { error: got.error, usage: got.usage }) });
  const res = compareSolve(job, got.data);
  return reply(200, { status: await store(res.ok, { usage: got.usage, solve: res.solve }), disputes: res.solve.disputes.length });
});
