// Staff admin: the parts of the principal's Staff screen that need to touch sign-ins.
//
//   POST /functions/v1/staff-admin   (principal's token)
//     { action: "add", first_name, last_name?, honorific?, phone? }  -> new teacher + login
//     { action: "login", teacher_id }                                -> login for a teacher who has none
//     { action: "password", teacher_id }                             -> new password for a teacher's own login
//     { action: "remove", teacher_id }                               -> switch the teacher off (records are kept)
//     { action: "restore", teacher_id }                              -> switch the teacher back on
//     { action: "student_slips", class, section }                    -> a new password for every student of one class
//     { action: "student_password", student_id }                     -> a new password for one student
//     { action: "parent_slips", class, section }                     -> a new password for every parent with a child in one class
//   A new password is returned once, to be handed over on paper. It is not stored anywhere readable.
//
// Refusals come back as { error } with status 200, so the screen can show the reason.
// Only a signed-in principal is served. A login that is not a teacher's own (the shared test logins)
// is never blocked and never has its password changed here.
import { createClient } from "npm:@supabase/supabase-js@2";

const LOGIN_DOMAIN = "stephens.agentedge.in";   // same as the sign-in screen in index.html
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
}
function studentPassword(): string {
  const up = "ABCDEFGHJKLMNPQRSTUVWXYZ", low = "abcdefghijkmnpqrstuvwxyz", dig = "23456789";
  const b = new Uint32Array(8); crypto.getRandomValues(b);
  return up[b[0] % up.length] + low[b[1] % low.length] + low[b[2] % low.length] + low[b[3] % low.length] + "-" + dig[b[4] % 8] + dig[b[5] % 8] + dig[b[6] % 8] + dig[b[7] % 8];
}
function newPassword(): string {
  const up = "ABCDEFGHJKLMNPQRSTUVWXYZ", low = "abcdefghijkmnpqrstuvwxyz", dig = "23456789";
  const buf = new Uint32Array(12); crypto.getRandomValues(buf);
  const part = (o: number) => up[buf[o] % up.length] + low[buf[o + 1] % low.length] + low[buf[o + 2] % low.length] + dig[buf[o + 3] % dig.length];
  return part(0) + "-" + part(4) + "-" + part(8);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return reply(405, { error: "Use POST." });
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const publicKey = req.headers.get("apikey") || Deno.env.get("SUPABASE_ANON_KEY") || "";
  if (!url || !serviceKey || !publicKey) return reply(500, { error: "Server is not configured." });
  const auth = req.headers.get("Authorization") || "";
  if (!/^Bearer\s+\S+/i.test(auth)) return reply(401, { error: "Sign in first." });

  const asUser = createClient(url, publicKey, { db: { schema: "biz_001" }, auth: { persistSession: false }, global: { headers: { Authorization: auth } } });
  const who = await asUser.auth.getUser();
  if (who.error || !who.data || !who.data.user) return reply(401, { error: "Sign in again." });
  const actor = who.data.user.id;
  const role = await asUser.rpc("get_user_role");
  if (role.error || role.data !== "Principal") return reply(200, { error: "Only the principal can change staff." });

  let body: any = null;
  try { body = await req.json(); } catch (e) { body = null; }
  const action = body && body.action;
  const isId = (x: unknown) => typeof x === "string" && /^[0-9a-f-]{36}$/i.test(x);
  const admin = createClient(url, serviceKey, { db: { schema: "biz_001" }, auth: { persistSession: false } });
  const text = (x: unknown, max: number) => (typeof x === "string" ? x.trim().slice(0, max) : "");

  // makes a sign-in and returns its id; the caller must undo it if the next step fails
  const makeLogin = async (first: string, last: string) => {
    const sug = await admin.rpc("staff_login_id_suggest", { p_first: first, p_last: last || null });
    if (sug.error) return { error: sug.error.message };
    const password = newPassword();
    const made = await admin.auth.admin.createUser({ email: sug.data + "@" + LOGIN_DOMAIN, password, email_confirm: true });
    if (made.error || !made.data || !made.data.user) return { error: "The login could not be made: " + (made.error ? made.error.message : "no answer") };
    return { error: null, login_id: sug.data as string, password, auth_id: made.data.user.id };
  };

  try {
    if (action === "add") {
      const first = text(body.first_name, 60), last = text(body.last_name, 60);
      if (!first) return reply(200, { error: "Give the teacher a name." });
      const lg = await makeLogin(first, last);
      if (lg.error) return reply(200, { error: lg.error });
      const saved = await admin.rpc("staff_teacher_save", { p_teacher: null, p_first: first, p_last: last || null,
        p_honorific: text(body.honorific, 10) || null, p_phone: text(body.phone, 20) || null, p_login_id: lg.login_id, p_auth_user_id: lg.auth_id, p_actor: actor });
      if (saved.error) { await admin.auth.admin.deleteUser(lg.auth_id as string); return reply(200, { error: saved.error.message }); }
      return reply(200, { teacher_id: saved.data, login_id: lg.login_id, password: lg.password });
    }

    if (action === "student_slips" || action === "student_password") {
      const one = action === "student_password";
      if (one && !isId(body.student_id)) return reply(200, { error: "Pick a student." });
      const cls = text(body["class"], 12), sec = text(body.section, 4);
      if (!one && (!cls || !sec)) return reply(200, { error: "Pick a class." });
      const list = await admin.rpc("staff_class_logins", { p_class: one ? null : cls, p_section: one ? null : sec, p_student: one ? body.student_id : null });
      if (list.error) return reply(200, { error: list.error.message });
      const rows: any[] = list.data || [];
      if (!rows.length) return reply(200, { error: one ? "This student has no login." : "No student in this class has a login." });
      const slips: any[] = []; let failed = 0;
      for (const r of rows) {
        const password = studentPassword();
        const up = await admin.auth.admin.updateUserById(r.auth_user_id, { password });
        if (up.error) { failed++; continue; }
        slips.push({ student_id: r.student_id, name: r.name, roll_number: r.roll_number, class: r["class"], section: r.section, login_id: r.login_id, password });
      }
      return reply(200, { slips, failed });
    }

    if (action === "parent_slips") {
      const cls = text(body["class"], 12), sec = text(body.section, 4);
      if (!cls || !sec) return reply(200, { error: "Pick a class." });
      const list = await admin.rpc("staff_class_parent_logins", { p_class: cls, p_section: sec });
      if (list.error) return reply(200, { error: list.error.message });
      const slips: any[] = []; let failed = 0;
      for (const r of (list.data || []) as any[]) {
        const password = studentPassword();
        const up = await admin.auth.admin.updateUserById(r.auth_user_id, { password });
        if (up.error) { failed++; continue; }
        slips.push({ parent_id: r.parent_id, name: r.name, children: r.children, login_id: r.login_id, password });
      }
      return reply(200, { slips, failed });
    }

    if (!isId(body && body.teacher_id)) return reply(200, { error: "Pick a teacher." });
    const info = await admin.rpc("staff_teacher_auth", { p_teacher: body.teacher_id });
    if (info.error || !info.data) return reply(200, { error: "That teacher is not on the list." });
    const t = info.data;

    if (action === "login") {
      if (t.auth_user_id) return reply(200, { error: "This teacher already has a login." });
      const lg = await makeLogin(t.first_name, t.last_name || "");
      if (lg.error) return reply(200, { error: lg.error });
      const saved = await admin.rpc("staff_teacher_save", { p_teacher: body.teacher_id, p_first: null, p_last: null, p_honorific: null, p_phone: null,
        p_login_id: lg.login_id, p_auth_user_id: lg.auth_id, p_actor: actor });
      if (saved.error) { await admin.auth.admin.deleteUser(lg.auth_id as string); return reply(200, { error: saved.error.message }); }
      return reply(200, { teacher_id: body.teacher_id, login_id: lg.login_id, password: lg.password });
    }

    if (action === "password") {
      if (!t.auth_user_id) return reply(200, { error: "This teacher has no login yet." });
      if (!t.own_login) return reply(200, { error: "This record uses a shared test login. Its password is not changed from here." });
      const password = newPassword();
      const up = await admin.auth.admin.updateUserById(t.auth_user_id, { password });
      if (up.error) return reply(200, { error: "The password could not be changed: " + up.error.message });
      return reply(200, { teacher_id: body.teacher_id, login_id: t.login_id, password });
    }

    if (action === "remove" || action === "restore") {
      const on = action === "restore";
      const res = await admin.rpc("staff_teacher_set_active", { p_teacher: body.teacher_id, p_active: on, p_actor: actor });
      if (res.error) return reply(200, { error: res.error.message });
      let login = "none";
      if (res.data) {
        const up = await admin.auth.admin.updateUserById(res.data, { ban_duration: on ? "none" : "876000h" });
        login = up.error ? "not changed (" + up.error.message + ")" : (on ? "open" : "blocked");
      } else if (t.auth_user_id) login = "shared test login, left as it is";
      return reply(200, { teacher_id: body.teacher_id, active: on, login });
    }
    return reply(200, { error: "Unknown action." });
  } catch (e) {
    console.error("[staff-admin]", e);
    return reply(500, { error: "Something went wrong. Nothing more was changed." });
  }
});
