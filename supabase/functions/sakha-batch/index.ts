// Sakha after-school batch: sends a class's recordings of one day to Gemini as one batch job
// (half the standard price) and stores the answers when Google has finished them.
//
//   POST /functions/v1/sakha-batch   { "action": "tick" }
// Who may call it: a signed-in teacher or principal (the app does, after an upload and while
// something is waiting), or the scheduled job in the database, which shows its token in the
// header x-sakha-tick. Deploy with JWT checking OFF: the function checks the caller itself.
// It answers straight away and does the work in the background (engine.ts, runTick).
//
// It only does anything when school_settings 'sakha_mode' is "batch" or a batch is still open.
// Secrets: GEMINI_API_KEY (required). SAKHA_GEMINI_MODEL (optional, same as sakha-process).
import { createClient } from "npm:@supabase/supabase-js@2";
import { runTick } from "./engine.ts";

const DEFAULT_MODEL = "gemini-2.5-flash";       // kept the same as sakha-process on purpose
const BUCKET = "sakha-audio";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-sakha-tick",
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
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  const model = Deno.env.get("SAKHA_GEMINI_MODEL") || DEFAULT_MODEL;
  if (!url || !serviceKey) return reply(500, { error: "Server is not configured." });
  const admin = createClient(url, serviceKey, { db: { schema: "biz_001" }, auth: { persistSession: false } });

  // Who is calling?
  const tickToken = req.headers.get("x-sakha-tick") || "";
  let allowed = false;
  if (tickToken) {
    const ok = await admin.rpc("sakha_batch_token_ok", { p_token: tickToken });
    allowed = !ok.error && ok.data === true;
  } else {
    const auth = req.headers.get("Authorization") || "";
    const publicKey = req.headers.get("apikey") || Deno.env.get("SUPABASE_ANON_KEY") || "";
    if (/^Bearer\s+\S+/i.test(auth) && publicKey) {
      const asUser = createClient(url, publicKey, {
        db: { schema: "biz_001" }, auth: { persistSession: false }, global: { headers: { Authorization: auth } },
      });
      const may = await asUser.rpc("sakha_batch_may_nudge");
      allowed = !may.error && may.data === true;
    }
  }
  if (!allowed) return reply(401, { error: "Sign in as a teacher or the principal first." });
  if (!apiKey) return reply(503, { error: "Sakha processing is not switched on yet (GEMINI_API_KEY is not set)." });

  const rpc = async (name: string, args: Record<string, unknown>) => {
    const res = await admin.rpc(name, args);
    if (res.error) throw new Error(name + ": " + res.error.message);
    return res.data;
  };
  const work = runTick({
    rpc,
    listAudio: async (folder) => {
      const listed = await admin.storage.from(BUCKET).list(folder, { limit: 1000 });
      if (listed.error) throw new Error("Could not list the audio: " + listed.error.message);
      return (listed.data || []).map((o: any) => o.name);
    },
    downloadAudio: async (path) => {
      const dl = await admin.storage.from(BUCKET).download(path);
      if (dl.error) throw new Error("Could not read " + path + ": " + dl.error.message);
      return new Uint8Array(await dl.data.arrayBuffer());
    },
    fetch: (u, init) => fetch(u, init),
    apiKey, model, budgetMs: 100000,
    log: (...a) => console.log(...a),
  }).then((out) => { console.log("[sakha-batch] tick", JSON.stringify(out)); return out; })
    .catch((e) => { console.error("[sakha-batch] tick failed", e instanceof Error ? e.message : String(e)); });

  // @ts-ignore EdgeRuntime exists on Supabase Edge Functions
  if (typeof EdgeRuntime !== "undefined" && EdgeRuntime.waitUntil) { EdgeRuntime.waitUntil(work); return reply(202, { status: "working" }); }
  return reply(200, { status: "done", result: await work });
});
