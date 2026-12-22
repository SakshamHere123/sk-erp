-- SK ENTERPRISES — Cutting me Loom QR scan par Warehouse se Net Wt / Meter laana
-- Supabase → SQL Editor → paste → Run. Dobara chalana safe hai.
create or replace function public.wh_roll_find(u text, p text, rno text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
#variable_conflict use_column
declare js text; r json;
begin
  perform public._sk_app_auth(u, p);
  select x.v into js from public.wh_kv x where x.k = 'rolls_v1' and not x.deleted;
  if js is null or btrim(js) = '' then return null; end if;
  select e into r from json_array_elements(js::json) e
   where btrim(coalesce(e->>'roll','')) = btrim(coalesce(rno,'')) limit 1;
  return r;
end $$;

grant execute on function public.wh_roll_find(text, text, text) to anon, authenticated;
