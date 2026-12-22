-- =====================================================================================
--  SK ENTERPRISES ERP — v2 part 5: audit log and Loom version history (Part D)
--  Run after 01–04. Safe to run again.
--
--  audit_log      one row per change: who, when, module, which record, add / edit / delete / restore,
--                 and what changed (old → new). Written ONLY by database triggers, so no app can skip it,
--                 and nobody — not even an admin — can change or delete a row (D1).
--  loom_versions  a copy of the whole Loom Planning data at most every 10 minutes while people work,
--                 kept 7 days in full, then one per day for 90 days; an admin can restore one (D4).
--  Read through sk_audit_list / sk_loom_versions (owner and admins of the company only).
-- =====================================================================================

create table if not exists public.audit_log (
  id bigserial primary key,
  company_id uuid not null,                 -- no foreign key on purpose: the log outlives what it describes
  at timestamptz not null default now(),
  user_id uuid, user_name text,
  module text not null,                     -- loom / warehouse / cutting / users / settings
  tbl text not null, record text, label text,
  action text not null check (action in ('add','edit','delete','restore','password','purge')),
  changes jsonb
);
create index if not exists audit_co_at on public.audit_log(company_id, at desc, id desc);
create index if not exists audit_co_user on public.audit_log(company_id, user_id, at desc);
create index if not exists audit_co_mod on public.audit_log(company_id, module, at desc);
alter table public.audit_log enable row level security;
revoke all on public.audit_log from public, anon, authenticated;

-- the log cannot be changed or emptied (only sk_audit_purge, for rows over a year old, by the owner)
create or replace function private.tg_audit_lock() returns trigger
language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('sk.audit_purge', true), '') = 'on' and tg_op = 'DELETE' then return old; end if;
  raise exception 'AUDIT_LOG_IS_READ_ONLY' using errcode = '42501';
end $$;
drop trigger if exists tg_audit_lock on public.audit_log;
create trigger tg_audit_lock before update or delete on public.audit_log for each row execute function private.tg_audit_lock();
drop trigger if exists tg_audit_lock_t on public.audit_log;
create trigger tg_audit_lock_t before truncate on public.audit_log for each statement execute function private.tg_audit_lock();

-- ---------- writer ----------
create or replace function private.sk_actor() returns uuid
language sql stable set search_path = public as $$
  select coalesce(auth.uid(), nullif(current_setting('sk.actor', true), '')::uuid);
$$;

create or replace function private.sk_audit(p_company uuid, p_module text, p_tbl text, p_record text, p_label text,
                                            p_action text, p_changes jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := private.sk_actor(); nm text;
begin
  if p_company is null then return; end if;
  if uid is not null then select coalesce(name, login_id) into nm from public.profiles where id = uid; end if;
  insert into public.audit_log(company_id, user_id, user_name, module, tbl, record, label, action, changes)
  values (p_company, uid, coalesce(nm, case when uid is null then 'system' else '?' end), coalesce(p_module, 'other'),
          p_tbl, p_record, left(p_label, 300), p_action, p_changes);
end $$;

-- {field: [old, new]} for the fields that changed (skip = fields that do not matter)
create or replace function private.sk_diff(o jsonb, n jsonb, skip text[]) returns jsonb
language sql immutable set search_path = pg_catalog as $$
  select coalesce(jsonb_object_agg(k, jsonb_build_array(o->k, n->k)), '{}'::jsonb)
    from (select distinct k from (select jsonb_object_keys(coalesce(o, '{}')) k union all select jsonb_object_keys(coalesce(n, '{}'))) a) b
   where not (k = any(skip)) and (o->k) is distinct from (n->k);
$$;
create or replace function private.sk_strip(j jsonb, skip text[]) returns jsonb
language sql immutable set search_path = pg_catalog as $$
  select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(coalesce(j, '{}')) e(k, v)
   where not (k = any(skip)) and v is not null and v <> 'null'::jsonb;
$$;

-- ---------- one trigger for the record tables ----------
create or replace function private.tg_audit_row() returns trigger
language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
        n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
        r jsonb := coalesce(n, o); skip text[] := array['id','company_id','updated_at','created_at'];
        mo text := nullif(current_setting('sk.module', true), ''); cid uuid; rec text; lab text; d jsonb; act text;
begin
  case tg_table_name
    when 'orders' then
      skip := skip || array['data','src_ref','source']; mo := coalesce(r->>'source', mo); rec := r->>'source' || ':' || (r->>'src_ref');
      lab := 'Order ' || coalesce(r->>'file_no', r->>'order_no', '?') || coalesce(' (' || (r->>'sf_no') || ')', '') || coalesce(' ' || (r->>'party'), '');
    when 'rolls' then
      skip := skip || array['loom_ref','wh_ref']; rec := (r->>'kind') || ':' || (r->>'series') || ':' || (r->>'roll_no');
      lab := case when r->>'kind' = 'lam' then 'Lamination roll ' || (r->>'series') || ' ' else 'Roll ' end || (r->>'roll_no');
    when 'cutting_entries' then
      mo := 'cutting'; rec := r->>'id';
      lab := 'Cutting entry ' || coalesce(r->>'entry_date', '') || coalesce(' · roll ' || (r->>'roll_no'), '') || coalesce(' · ' || (r->>'machine'), '');
    when 'loom_production' then
      skip := skip || array['at']; mo := 'loom'; rec := (r->>'loom') || ':' || (r->>'at_ms');
      lab := 'Production on loom ' || (r->>'loom') || coalesce(': ' || (r->>'mtr') || ' m', '') || coalesce(' · ' || (r->>'order_name'), '');
    when 'profiles' then
      skip := skip || array['last_seen','last_module','created_by']; mo := 'users'; rec := r->>'id';
      lab := 'User ' || (r->>'login_id') || coalesce(' (' || (r->>'name') || ')', '');
      if tg_op = 'DELETE' and private.sk_actor() is null then return null; end if;   -- logged by sk_admin_log with the admin's name
      if tg_op = 'INSERT' and private.sk_actor() is null then perform set_config('sk.actor', coalesce(r->>'created_by', ''), true); end if;
    when 'user_rights' then
      mo := 'users'; rec := (r->>'user_id') || ':' || (r->>'module');
      select 'Rights of ' || login_id || ' for ' || (r->>'module') into lab from public.profiles where id = (r->>'user_id')::uuid;
      if lab is null then return null; end if;                                 -- user is being deleted
      select company_id into cid from public.profiles where id = (r->>'user_id')::uuid;
    when 'fin_years' then
      mo := 'settings'; rec := r->>'s'; lab := 'Financial year ' || (r->>'s') || ' to ' || (r->>'e');
    else rec := null; lab := tg_table_name;
  end case;
  cid := coalesce(cid, (r->>'company_id')::uuid);
  if tg_op = 'UPDATE' then
    d := private.sk_diff(o, n, skip);
    if d = '{}'::jsonb then return null; end if;                              -- nothing that matters changed
    act := 'edit';
  elsif tg_op = 'INSERT' then d := private.sk_strip(n, skip); act := 'add';
  else d := private.sk_strip(o, skip); act := 'delete'; end if;
  if tg_table_name = 'rolls' and mo is null then
    mo := case when tg_op = 'UPDATE' and (o->>'cut_entry') is distinct from (n->>'cut_entry') then 'cutting'
               when (r->>'wh_ref') is not null then 'warehouse' else 'loom' end;
  end if;
  perform private.sk_audit(cid, coalesce(mo, 'other'), tg_table_name, rec, lab, act, d);
  return null;
exception when others then
  begin insert into public.app_errors(company_id, module, user_id, msg, src) values (cid, 'audit', auth.uid(), sqlerrm, 'audit'); exception when others then null; end;
  return null;
end $$;

do $$ declare t text; begin
  foreach t in array array['orders','rolls','cutting_entries','loom_production','profiles','user_rights','fin_years'] loop
    execute format('drop trigger if exists tg_audit on public.%I', t);
    execute format('create trigger tg_audit after insert or update or delete on public.%I for each row execute function private.tg_audit_row()', t);
  end loop;
end $$;

-- ---------- settings changes in the apps' working stores ----------
create or replace function private.sk_audit_settings(p_company uuid, p_module text, p_area text, o jsonb, n jsonb, p_keys text[]) returns void
language plpgsql security definer set search_path = public as $$
declare k text; ov jsonb; nv jsonb; d jsonb;
begin
  foreach k in array p_keys loop
    ov := o->k; nv := n->k;
    continue when ov is not distinct from nv;
    if jsonb_typeof(ov) = 'object' and jsonb_typeof(nv) = 'object' then d := private.sk_diff(ov, nv, '{}');
    else d := jsonb_build_object(k, jsonb_build_array(ov, nv)); end if;
    if length(d::text) > 20000 then d := jsonb_build_object('note', 'large change — values not stored'); end if;
    perform private.sk_audit(p_company, p_module, 'settings', p_area || ':' || k, p_area || ' setting: ' || k, 'edit', d);
  end loop;
end $$;

-- ---------- Loom version history ----------
create table if not exists public.loom_versions (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  k text not null, at timestamptz not null default now(), by_user uuid, by_name text, ver bigint,
  reason text not null default 'auto', entries int, rolls int, size_kb int, v jsonb not null
);
create index if not exists loom_versions_co on public.loom_versions(company_id, k, at desc);
alter table public.loom_versions enable row level security;
revoke all on public.loom_versions from public, anon, authenticated;

create or replace function private.sk_loom_snapshot(p_company uuid, p_k text, p_v jsonb, p_ver bigint, p_by uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare nm text;
begin
  if p_v is null then return; end if;
  select coalesce(name, login_id) into nm from public.profiles where id = p_by;
  insert into public.loom_versions(company_id, k, by_user, by_name, ver, reason, entries, rolls, size_kb, v)
  values (p_company, p_k, p_by, nm, p_ver, p_reason,
          case when jsonb_typeof(p_v->'ENTRIES') = 'array' then jsonb_array_length(p_v->'ENTRIES') end,
          case when jsonb_typeof(p_v->'ROLLS') = 'array' then jsonb_array_length(p_v->'ROLLS') end,
          (octet_length(p_v::text) / 1024)::int, p_v);
  -- keep: everything from the last 7 days; then the last copy of each day up to 90 days
  delete from public.loom_versions x where x.company_id = p_company and x.k = p_k and x.reason = 'auto'
     and (x.at < now() - interval '90 days'
          or (x.at < now() - interval '7 days'
              and exists (select 1 from public.loom_versions y where y.company_id = x.company_id and y.k = x.k
                            and y.at::date = x.at::date and y.at > x.at)));
end $$;

-- ---------- the app-store triggers again, now also setting the module, logging settings, and keeping versions ----------
create or replace function private.tg_loom_state() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.k <> 'app' then return new; end if;
  if tg_op = 'UPDATE' and new.v is not distinct from old.v then return new; end if;
  perform set_config('sk.module', 'loom', true);
  if tg_op = 'UPDATE' and not exists (select 1 from public.loom_versions where company_id = new.company_id and k = new.k
                                        and at > now() - interval '10 minutes') then
    perform private.sk_loom_snapshot(new.company_id, new.k, old.v, old.ver, old.updated_by, 'auto');
  end if;
  begin perform private.sk_sync_loom(new.company_id, new.v);
  exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'loom', auth.uid(), sqlerrm, 'table sync'); end;
  if tg_op = 'UPDATE' then
    begin perform private.sk_audit_settings(new.company_id, 'loom', 'Loom Planning', old.v, new.v,
            array['LOOMS','MODELS','FTYPES','ECFG','GSMM','LEAD','RLCFG','CFG','AUTO']);
    exception when others then null; end;
  end if;
  perform set_config('sk.module', '', true);
  perform private.sk_feed(new.company_id, 'loom');
  return new;
end $$;

create or replace function private.tg_wh_kv() returns trigger
language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb;
begin
  if tg_op = 'UPDATE' and new.v is not distinct from old.v and new.deleted = old.deleted then return new; end if;
  perform set_config('sk.module', 'warehouse', true);
  begin perform private.sk_sync_wh(new.company_id, new.k, new.v, new.deleted);
  exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'warehouse', auth.uid(), sqlerrm, 'table sync'); end;
  if new.k not in ('rolls_v1', 'orders_v1', 'trash_v1') and new.k not like 'rimg:%' then
    begin
      o := case when tg_op = 'UPDATE' and old.v is not null then old.v::jsonb end;
      n := case when new.v is not null then new.v::jsonb end;
      if jsonb_typeof(o) = 'object' and jsonb_typeof(n) = 'object' then
        perform private.sk_audit_settings(new.company_id, 'warehouse', 'Warehouse', jsonb_build_object(new.k, o), jsonb_build_object(new.k, n), array[new.k]);
      else
        perform private.sk_audit(new.company_id, 'warehouse', 'settings', 'Warehouse:' || new.k, 'Warehouse setting: ' || new.k,
                                 case when new.deleted then 'delete' when tg_op = 'INSERT' then 'add' else 'edit' end, null);
      end if;
    exception when others then null; end;
  end if;
  perform set_config('sk.module', '', true);
  if new.k not like 'rimg:%' then perform private.sk_feed(new.company_id, 'warehouse'); end if;
  return new;
end $$;

create or replace function private.tg_comsyn_rec() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.data is not distinct from old.data and new.deleted = old.deleted then return new; end if;
  perform set_config('sk.module', 'cutting', true);
  begin perform private.sk_sync_cut_rec(new.company_id, new.id, new.data, new.deleted);
  exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'cutting', auth.uid(), sqlerrm, 'table sync'); end;
  perform set_config('sk.module', '', true);
  perform private.sk_feed(new.company_id, 'cutting');
  return new;
end $$;

create or replace function private.tg_comsyn_state() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.v is not distinct from old.v then return new; end if;
  perform set_config('sk.module', 'cutting', true);
  if new.k = 'comsyn_ord_v1' then
    begin perform private.sk_sync_cut_orders(new.company_id, new.v);
    exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'cutting', auth.uid(), sqlerrm, 'table sync'); end;
  elsif new.k not like '%pool%' then
    begin perform private.sk_audit(new.company_id, 'cutting', 'settings', 'Cutting:' || new.k, 'Cutting setting: ' || new.k,
                                   case when tg_op = 'INSERT' then 'add' else 'edit' end, null);
    exception when others then null; end;
  end if;
  perform set_config('sk.module', '', true);
  perform private.sk_feed(new.company_id, 'cutting');
  return new;
end $$;

-- ---------- for the admin-users server function (service key): log with the admin's name ----------
create or replace function public.sk_admin_log(p_caller uuid, p_target uuid, p_action text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.profiles;
begin
  select * into t from public.profiles where id = p_target;
  if t.id is null then return; end if;
  perform set_config('sk.actor', p_caller::text, true);
  perform private.sk_audit(t.company_id, 'users', 'profiles', t.id::text, 'User ' || t.login_id || ' (' || t.name || ')',
                           case when p_action = 'delete' then 'delete' else 'password' end,
                           case when p_action = 'delete' then jsonb_build_object('role', t.role, 'name', t.name)
                                else jsonb_build_object('note', 'password was reset by an admin') end);
end $$;
revoke all on function public.sk_admin_log(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.sk_admin_log(uuid, uuid, text) to service_role;

-- ---------- reading (D2) ----------
create or replace function public.sk_audit_list(p_from date default null, p_to date default null, p_user uuid default null,
                                                p_module text default null, p_q text default null, p_before bigint default null,
                                                p_lim int default 200) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail(); q text := nullif(lower(btrim(coalesce(p_q, ''))), '');
begin
  return coalesce((select json_agg(x order by x.id desc) from (
    select a.id, a.at, a.user_id, a.user_name, a.module, a.tbl, a.record, a.label, a.action, a.changes
      from public.audit_log a
     where a.company_id = me.company_id
       and (p_from is null or a.at >= p_from::timestamptz)
       and (p_to is null or a.at < (p_to + 1)::timestamptz)
       and (p_user is null or a.user_id = p_user)
       and (p_module is null or p_module = '' or a.module = p_module)
       and (p_before is null or a.id < p_before)
       and (q is null or lower(coalesce(a.label, '')) like '%' || q || '%' or lower(coalesce(a.user_name, '')) like '%' || q || '%'
            or lower(coalesce(a.changes::text, '')) like '%' || q || '%')
     order by a.id desc
     limit least(greatest(coalesce(p_lim, 200), 1), 2000)) x), '[]'::json);
end $$;

-- owner only: remove log rows older than a year (the removal itself is logged)
create or replace function public.sk_audit_purge(p_before date) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); n int;
begin
  if me.id is null or me.role <> 'owner' then raise exception 'NO_PERMISSION' using errcode = '42501'; end if;
  if p_before is null or p_before > current_date - 365 then raise exception 'KEEP_ONE_YEAR'; end if;
  perform set_config('sk.audit_purge', 'on', true);
  delete from public.audit_log where company_id = me.company_id and at < p_before::timestamptz;
  get diagnostics n = row_count;
  perform set_config('sk.audit_purge', '', true);
  perform private.sk_audit(me.company_id, 'settings', 'audit_log', null, 'Activity log entries before ' || p_before || ' removed', 'purge',
                           jsonb_build_object('rows', n));
  return json_build_object('removed', n);
end $$;

-- ---------- Loom versions (D4) ----------
create or replace function public.sk_loom_versions(p_lim int default 100) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(x order by x.at desc) from (
    select id, at, by_name, ver, reason, entries, rolls, size_kb from public.loom_versions
     where company_id = me.company_id and k = 'app' order by at desc limit least(greatest(coalesce(p_lim, 100), 1), 500)) x), '[]'::json);
end $$;

create or replace function public.sk_loom_version_restore(p_id bigint) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail(); s public.loom_versions; cur public.loom_state; nv bigint;
begin
  select * into s from public.loom_versions where id = p_id and company_id = me.company_id;
  if s.id is null then raise exception 'NO_SUCH_VERSION'; end if;
  perform pg_advisory_xact_lock(hashtext('loom:' || me.company_id::text || ':' || s.k));
  select * into cur from public.loom_state where company_id = me.company_id and k = s.k;
  if cur.v is not null then perform private.sk_loom_snapshot(me.company_id, s.k, cur.v, cur.ver, me.id, 'before restore'); end if;
  update public.loom_state set v = s.v, ver = ver + 1, updated_at = now(), updated_by = me.id
   where company_id = me.company_id and k = s.k returning ver into nv;
  perform private.sk_audit(me.company_id, 'loom', 'loom_state', s.k,
                           'Loom Planning restored to the copy of ' || to_char(s.at at time zone 'Asia/Kolkata', 'DD Mon YYYY HH24:MI'),
                           'restore', jsonb_build_object('version_id', s.id, 'entries', s.entries, 'rolls', s.rolls));
  return json_build_object('ver', nv);
end $$;

do $$ declare f text; begin
  foreach f in array array['sk_audit_list(date, date, uuid, text, text, bigint, integer)', 'sk_audit_purge(date)',
                           'sk_loom_versions(integer)', 'sk_loom_version_restore(bigint)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
revoke all on function private.sk_audit(uuid, text, text, text, text, text, jsonb), private.sk_actor(),
  private.sk_diff(jsonb, jsonb, text[]), private.sk_strip(jsonb, text[]), private.tg_audit_row(), private.tg_audit_lock(),
  private.sk_audit_settings(uuid, text, text, jsonb, jsonb, text[]), private.sk_loom_snapshot(uuid, text, jsonb, bigint, uuid, text),
  private.tg_loom_state(), private.tg_wh_kv(), private.tg_comsyn_rec(), private.tg_comsyn_state() from public, anon, authenticated;
