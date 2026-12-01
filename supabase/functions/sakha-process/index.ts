// Sakha processing step: one recorded period in, proposed syllabus topics out.
//
// Called by the Pathshala app right after a teacher's recording is uploaded:
//   POST /functions/v1/sakha-process   { "session_id": "<uuid>" }   (teacher's sign-in token)
// It answers straight away and does the work in the background. The app then watches the
// recording's status: processing -> needs_review (or failed, with a reason).
//
// Secrets: GEMINI_API_KEY (required). SAKHA_GEMINI_MODEL (optional, default below).
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  buildPrompt, concatBytes, extractGeminiText, MAX_AUDIO_BYTES, parseModelJson, pickMime,
  RESPONSE_SCHEMA, sortChunkNames, toBase64, transcriptText,
} from "./logic.ts";

const DEFAULT_MODEL = "gemini-2.5-flash";
const BUCKET = "sakha-audio";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
}

async function run(admin: any, claim: any, apiKey: string, model: string) {
  const sessionId: string = claim.session_id;
  try {
    const listed = await admin.storage.from(BUCKET).list(sessionId, { limit: 1000 });
    if (listed.error) throw new Error("Could not list the audio: " + listed.error.message);
    const names = sortChunkNames((listed.data || []).map((o: any) => o.name).filter((n: string) => n && !n.startsWith(".")));
    const picked = pickMime(names);
    if ("error" in picked) throw new Error(picked.error);

    const parts: Uint8Array[] = [];
    let total = 0;
    for (const name of names) {
      const dl = await admin.storage.from(BUCKET).download(sessionId + "/" + name);
      if (dl.error) throw new Error("Could not read " + name + ": " + dl.error.message);
      const bytes = new Uint8Array(await dl.data.arrayBuffer());
      total += bytes.length;
      if (total > MAX_AUDIO_BYTES) {
        throw new Error("This recording is too large to process in one pass (" + Math.round(total / 1048576) + " MB so far).");
      }
      parts.push(bytes);
    }
    if (total === 0) throw new Error("The uploaded audio is empty.");

    const { prompt, keyToId } = buildPrompt({
      class: claim.class, section: claim.section, subject: claim.subject, topics: claim.topics || [],
    });
    const generationConfig: Record<string, unknown> = {
      temperature: 0.1, responseMimeType: "application/json", responseSchema: RESPONSE_SCHEMA, maxOutputTokens: 60000,
    };
    if (model.startsWith("gemini-2.5-flash")) generationConfig.thinkingConfig = { thinkingBudget: 0 };

    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 330000);
    let res: Response;
    try {
      res = await fetch(
        "https://generativelanguage.googleapis.com/v1beta/models/" + encodeURIComponent(model) + ":generateContent",
        {
          method: "POST",
          signal: ctrl.signal,
          headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
          body: JSON.stringify({
            contents: [{ role: "user", parts: [{ inlineData: { mimeType: picked.mime, data: toBase64(concatBytes(parts)) } }, { text: prompt }] }],
            generationConfig,
          }),
        },
      );
    } catch (e) {
      throw new Error("The model did not answer in time. Try again.");
    } finally {
      clearTimeout(timer);
    }
    if (!res.ok) {
      const detail = (await res.text()).slice(0, 300);
      throw new Error("The model refused the request (" + res.status + "): " + detail);
    }
    const result = parseModelJson(extractGeminiText(await res.json()), keyToId);

    const stored = await admin.rpc("sakha_store_result", {
      p_session_id: sessionId,
      p_provider: model,
      p_language: result.language,
      p_transcript: transcriptText(result.segments),
      p_segments: result.segments,
      p_covered: result.covered,
    });
    if (stored.error) throw new Error("Could not save the result: " + stored.error.message);
    console.log("[sakha-process] done", sessionId, JSON.stringify(stored.data));
  } catch (e) {
    const reason = e instanceof Error ? e.message : String(e);
    console.error("[sakha-process] failed", sessionId, reason);
    const failed = await admin.rpc("sakha_fail_processing", { p_session_id: sessionId, p_reason: reason });
    if (failed.error) console.error("[sakha-process] could not record the failure", failed.error.message);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return reply(405, { error: "Use POST." });

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  const model = Deno.env.get("SAKHA_GEMINI_MODEL") || DEFAULT_MODEL;
  if (!url || !serviceKey) return reply(500, { error: "Server is not configured." });

  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  if (!token) return reply(401, { error: "Sign in first." });

  let body: any = null;
  try { body = await req.json(); } catch (e) { body = null; }
  const sessionId = body && typeof body.session_id === "string" ? body.session_id : "";
  if (!/^[0-9a-f-]{36}$/i.test(sessionId)) return reply(400, { error: "session_id is required." });

  const admin = createClient(url, serviceKey, { db: { schema: "biz_001" }, auth: { persistSession: false } });
  const who = await admin.auth.getUser(token);
  if (who.error || !who.data || !who.data.user) return reply(401, { error: "Your sign-in has expired. Sign in again." });

  // Checked before the recording is claimed, so a missing key never leaves it stuck.
  if (!apiKey) return reply(503, { error: "Sakha processing is not switched on yet (GEMINI_API_KEY is not set)." });

  const claim = await admin.rpc("sakha_begin_processing", { p_session_id: sessionId, p_caller: who.data.user.id });
  if (claim.error) return reply(409, { error: claim.error.message });

  const work = run(admin, claim.data, apiKey, model);
  // @ts-ignore EdgeRuntime exists on Supabase Edge Functions
  if (typeof EdgeRuntime !== "undefined" && EdgeRuntime.waitUntil) EdgeRuntime.waitUntil(work);
  else await work;
  return reply(202, { status: "processing", session_id: sessionId });
});
