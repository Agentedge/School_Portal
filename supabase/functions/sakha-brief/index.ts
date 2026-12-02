// Sakha talking points: short teaching notes for a topic, written once and then reused.
//
//   POST /functions/v1/sakha-brief   { "sub_concept_ids": ["<uuid>", ...] }   (teacher or principal token)
// Returns { briefs: [{sub_concept_id, brief, verification_status}], unavailable: [ids], note? }.
// Briefs already stored are returned as they are. Missing ones are written by Gemini,
// stored in the shared library as "unverified", and returned.
//
// Secrets: GEMINI_API_KEY (required to write new ones). SAKHA_GEMINI_MODEL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";
import { BRIEF_SCHEMA, buildBriefPrompt, parseBriefs } from "./logic.ts";

const DEFAULT_MODEL = "gemini-2.5-flash";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return reply(405, { error: "Use POST." });

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const publicKey = req.headers.get("apikey") || Deno.env.get("SUPABASE_ANON_KEY") || "";
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  const model = Deno.env.get("SAKHA_GEMINI_MODEL") || DEFAULT_MODEL;
  if (!url || !serviceKey || !publicKey) return reply(500, { error: "Server is not configured." });

  const auth = req.headers.get("Authorization") || "";
  if (!/^Bearer\s+\S+/i.test(auth)) return reply(401, { error: "Sign in first." });

  let body: any = null;
  try { body = await req.json(); } catch (e) { body = null; }
  const ids: string[] = body && Array.isArray(body.sub_concept_ids)
    ? body.sub_concept_ids.filter((x: unknown) => typeof x === "string" && /^[0-9a-f-]{36}$/i.test(x as string))
    : [];
  if (ids.length < 1 || ids.length > 6) return reply(400, { error: "Send between 1 and 6 topic ids." });

  // Runs as the signed-in user, so the database decides whether this person may read talking points.
  const asUser = createClient(url, publicKey, {
    db: { schema: "biz_001" }, auth: { persistSession: false },
    global: { headers: { Authorization: auth } },
  });
  const have = await asUser.rpc("sakha_briefs_get", { p_ids: ids });
  if (have.error) return reply(403, { error: have.error.message });

  const briefs: any[] = (have.data && have.data.briefs) || [];
  const unavailable: string[] = (have.data && have.data.unavailable) || [];
  const missing: string[] = (have.data && have.data.missing) || [];
  if (!missing.length) return reply(200, { briefs, unavailable });
  if (!apiKey) return reply(200, { briefs, unavailable, note: "Talking points are not switched on yet (GEMINI_API_KEY is not set)." });

  try {
    const admin = createClient(url, serviceKey, { db: { schema: "biz_001" }, auth: { persistSession: false } });
    const ctx = await admin.rpc("sakha_brief_context", { p_ids: missing });
    if (ctx.error) throw new Error("Could not read the topics: " + ctx.error.message);
    const topics = ctx.data || [];
    if (!topics.length) return reply(200, { briefs, unavailable });

    const { prompt, keyToId } = buildBriefPrompt(topics);
    const generationConfig: Record<string, unknown> = {
      temperature: 0.3, responseMimeType: "application/json", responseSchema: BRIEF_SCHEMA, maxOutputTokens: 6000,
    };
    if (model.startsWith("gemini-2.5-flash")) generationConfig.thinkingConfig = { thinkingBudget: 0 };

    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 60000);
    let res: Response;
    try {
      res = await fetch(
        "https://generativelanguage.googleapis.com/v1beta/models/" + encodeURIComponent(model) + ":generateContent",
        {
          method: "POST", signal: ctrl.signal,
          headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
          body: JSON.stringify({ contents: [{ role: "user", parts: [{ text: prompt }] }], generationConfig }),
        },
      );
    } catch (e) {
      throw new Error("The model did not answer in time. Try again.");
    } finally {
      clearTimeout(timer);
    }
    if (!res.ok) throw new Error("The model refused the request (" + res.status + "): " + (await res.text()).slice(0, 200));
    const out = await res.json();
    const cand = out && out.candidates && out.candidates[0];
    const text = cand && cand.content && Array.isArray(cand.content.parts)
      ? cand.content.parts.filter((p: any) => typeof p.text === "string" && !p.thought).map((p: any) => p.text).join("")
      : "";
    if (!text) throw new Error("The model returned an empty answer.");
    const made = parseBriefs(text, keyToId);

    for (const id of Object.keys(made)) {
      const stored = await admin.rpc("sakha_brief_store", { p_sub_concept_id: id, p_brief: made[id], p_model: model });
      if (stored.error) { console.error("[sakha-brief] store failed", id, stored.error.message); continue; }
      briefs.push({ sub_concept_id: id, brief: made[id], verification_status: "unverified" });
    }
    return reply(200, { briefs, unavailable });
  } catch (e) {
    const reason = e instanceof Error ? e.message : String(e);
    console.error("[sakha-brief] failed", reason);
    return reply(200, { briefs, unavailable, note: reason });
  }
});
