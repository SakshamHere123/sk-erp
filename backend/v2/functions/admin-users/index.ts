// SK ERP v2 — Edge Function "admin-users" (Part B; Part D: actions written to the Activity Log)
// Create users, reset passwords and delete users. These need Supabase's Auth admin API, which needs
// the service role key — so they run here, on Supabase's servers, never in the browser.
// The service role key is provided to Edge Functions automatically by Supabase (SUPABASE_SERVICE_ROLE_KEY);
// it is never typed anywhere.
//
// Deploy: Supabase dashboard → Edge Functions → Deploy a new function → name "admin-users" → paste this file.
// Call from the portal:  POST /functions/v1/admin-users  with the signed-in user's access token, body:
//   { "action": "create", "login": "ramesh", "name": "Ramesh Kumar", "role": "user", "password": "........", "rights": {...} }
//   { "action": "reset_password", "id": "<user uuid>", "password": "........" }
//   { "action": "delete", "id": "<user uuid>" }
//   { "action": "create_owner", "company_id": "<uuid>", "login": "...", "name": "...", "password": "..." }   (platform owner only, Part F)

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

// plain-language messages for the portal
const MSG: Record<string, string> = {
  NOT_ADMIN: "Only an admin can do this.",
  ONLY_OWNER_MAKES_ADMINS: "Only the owner can create or change admins.",
  BAD_ROLE: "Role must be admin or user.",
  BAD_LOGIN_ID: "User ID: 2–32 characters, small letters, numbers, dot, dash or underscore, starting with a letter or number.",
  NAME_REQUIRED: "Please enter the person's name.",
  USER_LIMIT_REACHED: "Your plan's user limit is reached. Remove a user or ask to raise the limit.",
  LOGIN_ID_TAKEN: "This User ID is already used in your company.",
  NOT_ALLOWED: "You cannot change this person.",
  NOT_PLATFORM_ADMIN: "Only the owner of the main company can do this.",
  NO_SUCH_COMPANY: "That company was not found.",
  WEAK_PASSWORD: "Password: at least 8 characters, with letters and numbers.",
};
const fail = (code: string, status = 400) => reply(status, { ok: false, code, message: MSG[code] ?? code });

function strongEnough(p: unknown): p is string {
  return typeof p === "string" && p.length >= 8 && p.length <= 72 && /[A-Za-z]/.test(p) && /[0-9]/.test(p);
}
function dbCode(e: unknown): string {
  const m = String((e as { message?: string })?.message ?? e ?? "");
  return Object.keys(MSG).find((k) => m.includes(k)) ?? m;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("METHOD_NOT_ALLOWED", 405);

  // who is calling? (verified by Supabase Auth, not trusted from the body)
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const admin = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: who, error: whoErr } = await admin.auth.getUser(token);
  if (whoErr || !who?.user) return fail("NOT_SIGNED_IN", 401);
  const caller = who.user.id;

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return fail("BAD_REQUEST"); }
  const action = String(body.action ?? "");

  try {
    if (action === "create") {
      if (!strongEnough(body.password)) return fail("WEAK_PASSWORD");
      const role = body.role === "admin" ? "admin" : "user";
      const prep = await admin.rpc("sk_admin_prepare_user", {
        p_caller: caller, p_login: String(body.login ?? ""), p_name: String(body.name ?? ""), p_role: role,
      });
      if (prep.error) return fail(dbCode(prep.error));
      const { company_id, email, login } = prep.data as { company_id: string; email: string; login: string };

      const made = await admin.auth.admin.createUser({ email, password: body.password as string, email_confirm: true });
      if (made.error || !made.data.user) return fail(made.error?.message ?? "CREATE_FAILED");
      const uid = made.data.user.id;

      const fin = await admin.rpc("sk_admin_finish_user", {
        p_caller: caller, p_user: uid, p_company: company_id, p_login: login, p_name: String(body.name), p_role: role,
      });
      if (fin.error) { await admin.auth.admin.deleteUser(uid); return fail(dbCode(fin.error)); }

      // rights (B4: none unless the admin ticked them) — applied with the caller's own permissions
      if (body.rights && typeof body.rights === "object") {
        const asCaller = createClient(URL, Deno.env.get("SUPABASE_ANON_KEY")!, {
          global: { headers: { Authorization: `Bearer ${token}` } },
          auth: { persistSession: false, autoRefreshToken: false },
        });
        const r = await asCaller.rpc("sk_user_update", { p_id: uid, p_rights: body.rights });
        if (r.error) return reply(200, { ok: true, id: uid, warning: "User created, but rights were not saved: " + r.error.message });
      }
      return reply(200, { ok: true, id: uid });
    }

    if (action === "create_owner") {                      // first owner of a client company (Part F)
      if (!strongEnough(body.password)) return fail("WEAK_PASSWORD");
      const prep = await admin.rpc("sk_platform_prepare_owner", {
        p_caller: caller, p_company: String(body.company_id ?? ""), p_login: String(body.login ?? ""), p_name: String(body.name ?? ""),
      });
      if (prep.error) return fail(dbCode(prep.error));
      const { company_id, email, login } = prep.data as { company_id: string; email: string; login: string };
      const made = await admin.auth.admin.createUser({ email, password: body.password as string, email_confirm: true });
      if (made.error || !made.data.user) return fail(made.error?.message ?? "CREATE_FAILED");
      const uid = made.data.user.id;
      const fin = await admin.rpc("sk_admin_finish_user", {
        p_caller: caller, p_user: uid, p_company: company_id, p_login: login, p_name: String(body.name), p_role: "owner",
      });
      if (fin.error) { await admin.auth.admin.deleteUser(uid); return fail(dbCode(fin.error)); }
      return reply(200, { ok: true, id: uid, login });
    }

    if (action === "reset_password" || action === "delete") {
      const target = String(body.id ?? "");
      const chk = await admin.rpc("sk_admin_check_target", { p_caller: caller, p_target: target });
      if (chk.error) return fail(dbCode(chk.error));
      if (chk.data !== true) return fail("NOT_ALLOWED", 403);

      if (action === "reset_password") {
        if (!strongEnough(body.password)) return fail("WEAK_PASSWORD");
        const r = await admin.auth.admin.updateUserById(target, { password: body.password as string });
        if (r.error) return fail(r.error.message);
        await admin.rpc("sk_admin_log", { p_caller: caller, p_target: target, p_action: "reset_password" }); // Activity Log (D1)
        return reply(200, { ok: true });
      }
      const lg = await admin.rpc("sk_admin_log", { p_caller: caller, p_target: target, p_action: "delete" }); // logged before the profile goes
      if (lg.error) return fail(dbCode(lg.error));
      const r = await admin.auth.admin.deleteUser(target); // profile + rights go with it (on delete cascade)
      if (r.error) return fail(r.error.message);
      return reply(200, { ok: true });
    }

    return fail("UNKNOWN_ACTION");
  } catch (e) {
    return fail(dbCode(e), 500);
  }
});
