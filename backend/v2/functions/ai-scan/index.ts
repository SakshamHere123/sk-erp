// SK ERP v2 — Edge Function "ai-scan" (Part B, B7)
// Reads a roll / order slip photo with AI for the Warehouse. The AI key lives ONLY here, as a Supabase secret
// (ANTHROPIC_API_KEY), never in the browser. Only signed-in people with Warehouse access can use it.
// Body: the same shape the Warehouse sends to the Anthropic Messages API (image + text prompt).
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const MODEL = "claude-sonnet-4-6";          // fixed here: the browser cannot pick a more expensive model
const MAX_BYTES = 6_000_000;                 // ~4.5 MB image after base64

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply(405, { error: { message: "POST only" } });

  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key) return reply(503, { error: { message: "AI scan is not set up yet. Ask your software provider to add the AI key." } });

  // who is calling, and may they use the Warehouse?
  const auth = req.headers.get("Authorization") ?? "";
  const asUser = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const s = await asUser.rpc("sk_session", { p_module: "warehouse" });
  if (s.error) return reply(401, { error: { message: "Please sign in again." } });
  const sess = s.data as { user: { role: string }; rights: Record<string, unknown>; company: { modules: string[] } };
  const allowed = sess.company.modules.includes("warehouse") && (sess.user.role !== "user" || !!sess.rights["warehouse"]);
  if (!allowed) return reply(403, { error: { message: "You do not have Warehouse access." } });

  const raw = await req.text();
  if (raw.length > MAX_BYTES) return reply(413, { error: { message: "Photo is too large. Please take it again a little further away." } });
  let body: { messages?: unknown };
  try { body = JSON.parse(raw); } catch { return reply(400, { error: { message: "Bad request" } }); }
  if (!Array.isArray(body.messages)) return reply(400, { error: { message: "Bad request" } });

  const r = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({ model: MODEL, max_tokens: 1000, messages: body.messages }),
  });
  const out = await r.text();
  return new Response(out, { status: r.status, headers: { ...cors, "Content-Type": "application/json" } });
});
