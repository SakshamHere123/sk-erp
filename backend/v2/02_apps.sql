-- =====================================================================================
--  SK ERP v2 — 02 APPS: Loom, Warehouse, Cutting + shared (Part B)
--  Same function names the apps already call, but:
--    * no username/password is sent any more — the person comes from the Supabase session
--    * every row belongs to a company (company_id) and nobody can see another company's rows
--    * permissions are checked here on the server (view / edit / delete per module)
--  Needs 01_core_auth.sql first. Safe to run again.
--
--  Known limit until Part C: Loom keeps its plan as one big saved block, so the server can tell
--  "may edit" apart, but "may delete one entry" is still enforced only on screen for Loom.
-- =====================================================================================

-- ---------------------------------------------------------------- shared tables
create table if not exists public.fin_years (
  company_id uuid not null references public.companies(id) on delete cascade,
  s date not null, e date not null check (e > s),
  primary key (company_id, s)
);

create table if not exists public.devices (                   -- phones / PCs that signed in
  company_id uuid not null references public.companies(id) on delete cascade,
  dev        text not null,
  module     text,
  user_id    uuid references public.profiles(id) on delete set null,
  kind       text, ua text,
  blocked    boolean not null default false,
  proxy      boolean not null default false, isp text,
  loc text, lat double precision, lng double precision, gps boolean not null default false,
  first_seen timestamptz not null default now(),
  last_seen  timestamptz not null default now(),
  primary key (company_id, dev)
);

create table if not exists public.location_log (               -- only written when the person agreed (B11)
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid, dev text, lat double precision, lng double precision, loc text,
  ts timestamptz not null default now()
);
create index if not exists location_log_cd on public.location_log(company_id, dev, ts);

create table if not exists public.login_history (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid, module text, dev text, ua text,
  ts timestamptz not null default now()
);
create index if not exists login_history_c on public.login_history(company_id, ts desc);

create table if not exists public.app_errors (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  module text, user_id uuid, user_name text,
  msg text, src text, stack text, page text, dev text, ua text,
  at timestamptz not null default now()
);
create index if not exists app_errors_c on public.app_errors(company_id, module, at desc);

create table if not exists public.app_settings (
  company_id uuid not null references public.companies(id) on delete cascade,
  module text not null, k text not null, v jsonb,
  primary key (company_id, module, k)
);

-- ---------------------------------------------------------------- Loom
create table if not exists public.loom_state (
  company_id uuid not null references public.companies(id) on delete cascade,
  k text not null, v jsonb, ver bigint not null default 0,
  updated_at timestamptz not null default now(), updated_by uuid,
  primary key (company_id, k)
);
create table if not exists public.loom_conn (                  -- live machine data pushed by the SK Connect agent
  company_id uuid not null references public.companies(id) on delete cascade,
  k text not null, payload jsonb, token_hash text,
  updated_at timestamptz not null default now(),
  primary key (company_id, k)
);

-- ---------------------------------------------------------------- Warehouse
create sequence if not exists public.wh_kv_seq;
create table if not exists public.wh_kv (
  company_id uuid not null references public.companies(id) on delete cascade,
  k text not null, v text, ver bigint not null, deleted boolean not null default false,
  updated_at timestamptz not null default now(), updated_by uuid,
  primary key (company_id, k)
);
create index if not exists wh_kv_ver on public.wh_kv(company_id, ver);

create table if not exists public.roll_print_jobs (            -- Print Bridge: phone → PC printer
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null default private.sk_company_id() references public.companies(id) on delete cascade,
  roll text, tspl text, status text not null default 'pending' check (status in ('pending','printing','done','error')),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists roll_print_jobs_c on public.roll_print_jobs(company_id, status, created_at);

-- ---------------------------------------------------------------- Cutting
create table if not exists public.comsyn_state (
  company_id uuid not null references public.companies(id) on delete cascade,
  k text not null, v text,
  updated_at timestamptz not null default now(), updated_by uuid,
  primary key (company_id, k)
);
create table if not exists public.comsyn_records (
  company_id uuid not null references public.companies(id) on delete cascade,
  id text not null, data jsonb, deleted boolean not null default false,
  updated_at timestamptz not null default now(), updated_by uuid,
  primary key (company_id, id)
);
create index if not exists comsyn_records_u on public.comsyn_records(company_id, updated_at);
create table if not exists public.comsyn_audit (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  at timestamptz not null default now(), user_id uuid, username text,
  action text, panel text, ref text, detail text
);
create index if not exists comsyn_audit_c on public.comsyn_audit(company_id, at desc);
create table if not exists public.comsyn_sessions (
  company_id uuid not null references public.companies(id) on delete cascade,
  sid text not null, user_id uuid, username text, device text, agent text, location text,
  first_seen timestamptz not null default now(), last_seen timestamptz not null default now(),
  blocked boolean not null default false,
  primary key (company_id, sid)
);

-- every table: RLS on, no direct access from browsers (all access through the functions below),
-- except Print Bridge jobs which the Warehouse reads/writes directly under RLS.
do $$ declare t text; begin
  foreach t in array array['fin_years','devices','location_log','login_history','app_errors','app_settings',
                           'loom_state','loom_conn','wh_kv','roll_print_jobs','comsyn_state','comsyn_records',
                           'comsyn_audit','comsyn_sessions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

grant select, insert, update on public.roll_print_jobs to authenticated;
drop policy if exists print_jobs_own on public.roll_print_jobs;
create policy print_jobs_own on public.roll_print_jobs for all to authenticated
  using (company_id = private.sk_company_id() and private.sk_can('warehouse','view'))
  with check (company_id = private.sk_company_id() and private.sk_can('warehouse','view'));

-- =====================================================================================
--  small helpers
-- =====================================================================================
create or replace function private.sk_ts(t timestamptz) returns text
language sql immutable set search_path = '' as $$
  select to_char(t at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
$$;

create or replace function private.sk_admin_or_fail() returns public.profiles
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles;
begin
  me := private.sk_me();
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  if me.role not in ('owner','admin') then raise exception 'NOT_ADMIN' using errcode = '42501'; end if;
  return me;
end $$;

-- the rights in the shape each app already understands
create or replace function private.sk_app_rights(p_module text) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles; r public.user_rights;
begin
  me := private.sk_me();
  if me.role in ('owner','admin') then return json_build_object('_edit', true, '_del', true, '_tabs', '[]'::json); end if;
  select * into r from public.user_rights where user_id = me.id and module = p_module;
  return json_build_object('_edit', coalesce(r.can_edit, false), '_del', coalesce(r.can_delete, false),
                           '_tabs', to_json(coalesce(r.tabs, '{}')));
end $$;

revoke all on function private.sk_ts(timestamptz), private.sk_admin_or_fail(), private.sk_app_rights(text) from public, anon;
grant execute on function private.sk_ts(timestamptz), private.sk_admin_or_fail(), private.sk_app_rights(text) to authenticated;

-- =====================================================================================
--  SHARED: financial years, presence, errors, database size
-- =====================================================================================
create or replace function public.sk_fy_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare cid uuid := private.sk_company_id();
begin
  if cid is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  return coalesce((select json_agg(json_build_object('s', s, 'e', e) order by s) from public.fin_years where company_id = cid), '[]'::json);
end $$;

create or replace function public.sk_fy_save(p_s date, p_e date) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  if p_e <= p_s then raise exception 'BAD_DATES'; end if;
  if exists (select 1 from public.fin_years where company_id = me.company_id and s <> p_s and daterange(s, e, '[]') && daterange(p_s, p_e, '[]'))
    then raise exception 'FY_OVERLAP'; end if;
  insert into public.fin_years(company_id, s, e) values (me.company_id, p_s, p_e)
  on conflict (company_id, s) do update set e = excluded.e;
  return public.sk_fy_list();
end $$;

-- C9: the current financial year (the one that contains today) can never be deleted
create or replace function public.sk_fy_delete(p_s date) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail(); f public.fin_years;
begin
  select * into f from public.fin_years where company_id = me.company_id and s = p_s;
  if f.s is null then return public.sk_fy_list(); end if;
  if current_date between f.s and f.e then raise exception 'CURRENT_FY'; end if;
  if (select count(*) from public.fin_years where company_id = me.company_id) <= 1 then raise exception 'LAST_FY'; end if;
  delete from public.fin_years where company_id = me.company_id and s = p_s;
  return public.sk_fy_list();
end $$;

create or replace function public.sk_presence_ping(p_mod text default null, p_tab text default null, p_dev text default null) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); b boolean;
begin
  if me.id is null then return json_build_object('error', 'signed_out'); end if;
  update public.profiles set last_seen = now(), last_module = coalesce(left(p_mod, 20), last_module) where id = me.id;
  if coalesce(p_dev, '') <> '' then
    insert into public.devices(company_id, dev, module, user_id) values (me.company_id, left(p_dev, 80), left(p_mod, 20), me.id)
    on conflict (company_id, dev) do update set last_seen = now(), user_id = me.id, module = coalesce(excluded.module, devices.module)
    returning blocked into b;
    if b and me.role not in ('owner','admin') then return json_build_object('error', 'device_blocked'); end if;
  end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.sk_presence_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('id', id, 'login', login_id, 'name', name, 'last_seen', last_seen,
            'module', last_module, 'online', last_seen > now() - interval '70 seconds') order by last_seen desc nulls last)
          from public.profiles where company_id = me.company_id), '[]'::json);
end $$;

create or replace function public.sk_err_add(p_module text, p_msg text default null, p_stack text default null,
  p_src text default null, p_page text default null, p_dev text default null, p_ua text default null) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_me();
begin
  if me.id is null then return json_build_object('ok', false); end if;
  if (select count(*) from public.app_errors where company_id = me.company_id and at > now() - interval '1 minute') > 60 then
    return json_build_object('ok', false, 'reason', 'rate_limited');
  end if;
  insert into public.app_errors(company_id, module, user_id, user_name, msg, src, stack, page, dev, ua)
  values (me.company_id, left(p_module, 20), me.id, me.name, left(p_msg, 500), left(p_src, 260), left(p_stack, 2000),
          left(p_page, 120), left(p_dev, 80), left(p_ua, 200));
  delete from public.app_errors where company_id = me.company_id and at < now() - interval '60 days';
  return json_build_object('ok', true);
end $$;

create or replace function public.sk_err_list(p_module text default null, p_lim int default 200) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('at', at, 'ts', at, 'module', module, 'username', user_name, 'msg', msg,
            'page', page, 'src', src, 'dev', dev) order by at desc)
          from (select * from public.app_errors where company_id = me.company_id and (p_module is null or module = p_module)
                order by at desc limit least(coalesce(p_lim, 200), 1000)) x), '[]'::json);
end $$;

create or replace function public.sk_err_clear(p_module text default null) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  delete from public.app_errors where company_id = me.company_id and (p_module is null or module = p_module);
  return json_build_object('ok', true);
end $$;

-- storage used by THIS company (not the whole database)
create or replace function public.sk_db_size() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); b bigint;
begin
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  select coalesce((select sum(pg_column_size(t.*)) from public.loom_state t where company_id = me.company_id), 0)
       + coalesce((select sum(pg_column_size(t.*)) from public.wh_kv t where company_id = me.company_id), 0)
       + coalesce((select sum(pg_column_size(t.*)) from public.comsyn_state t where company_id = me.company_id), 0)
       + coalesce((select sum(pg_column_size(t.*)) from public.comsyn_records t where company_id = me.company_id), 0)
    into b;
  return json_build_object('bytes', b, 'mb', round(b / 1048576.0, 2), 'limit_mb', 500);
end $$;

-- =====================================================================================
--  LOOM
-- =====================================================================================
-- sign-in to the Loom app: returns the same shape the app used before, built from the session
create or replace function public.loom_login(dev text default null, ua text default null, code text default null, kind text default null) returns json
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'view'); dblk boolean;
begin
  if coalesce(loom_login.dev, '') <> '' then
    insert into public.devices as d (company_id, dev, module, user_id, kind, ua)
    values (me.company_id, left(loom_login.dev, 80), 'loom', me.id, loom_login.kind, left(loom_login.ua, 180))
    on conflict (company_id, dev) do update set user_id = me.id, kind = excluded.kind, ua = excluded.ua, last_seen = now()
    returning d.blocked into dblk;
    if dblk and me.role not in ('owner','admin') then raise exception 'DEVICE_BLOCKED'; end if;
  end if;
  insert into public.login_history(company_id, user_id, module, dev, ua)
  values (me.company_id, me.id, 'loom', left(loom_login.dev, 80), left(loom_login.ua, 200));
  delete from public.login_history where company_id = me.company_id and ts < now() - interval '120 days';
  return json_build_object('username', me.login_id, 'name', me.name,
                           'role', case when me.role in ('owner','admin') then 'admin' else 'user' end,
                           'rights', private.sk_app_rights('loom'),
                           'sid', md5(random()::text || clock_timestamp()::text), 'rights_until', null);
end $$;

create or replace function public.loom_get_state(k text) returns json
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'view'); r public.loom_state;
begin
  select * into r from public.loom_state s where s.company_id = me.company_id and s.k = loom_get_state.k;
  return json_build_object('v', r.v, 'ver', coalesce(r.ver, 0));
end $$;

-- C6 (early): pass base_ver to refuse saving over someone else's newer save
create or replace function public.loom_set_state(k text, v jsonb, base_ver bigint default null) returns bigint
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'edit'); nv bigint; cv bigint;
begin
  perform pg_advisory_xact_lock(hashtext('loom:' || me.company_id::text || ':' || loom_set_state.k));
  if base_ver is not null then
    select ver into cv from public.loom_state s where s.company_id = me.company_id and s.k = loom_set_state.k;
    if coalesce(cv, 0) <> base_ver then raise exception 'CONFLICT'; end if;
  end if;
  insert into public.loom_state as s (company_id, k, v, ver, updated_at, updated_by)
  values (me.company_id, loom_set_state.k, loom_set_state.v, 1, now(), me.id)
  on conflict (company_id, k) do update set v = excluded.v, ver = s.ver + 1, updated_at = now(), updated_by = me.id
  returning s.ver into nv;
  return nv;
end $$;

create or replace function public.loom_state_ver(k text) returns bigint
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'view');
begin
  return coalesce((select ver from public.loom_state s where s.company_id = me.company_id and s.k = loom_state_ver.k), 0);
end $$;

create or replace function public.loom_heartbeat(sid text default null, dev text default null) returns json
language plpgsql security definer set search_path = public as $$
begin
  perform private.sk_need('loom', 'view');
  return public.sk_presence_ping('loom', null, dev);
end $$;

create or replace function public.loom_fy_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare cid uuid := private.sk_company_id();
begin
  if cid is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  return coalesce((select json_agg(json_build_object('start', to_char(s, 'YYYY-MM-DD'), 'end', to_char(e, 'YYYY-MM-DD')) order by s)
                   from public.fin_years where company_id = cid), '[]'::json);
end $$;
create or replace function public.loom_fy_save(s date, e date) returns json
language plpgsql security definer set search_path = public as $$
begin perform public.sk_fy_save(s, e); return public.loom_fy_list(); end $$;
create or replace function public.loom_fy_del(s date, e date default null) returns json
language plpgsql security definer set search_path = public as $$
begin perform public.sk_fy_delete(s); return public.loom_fy_list(); end $$;

-- location: only stored when the person has agreed (B11)
create or replace function public.loom_dev_loc(dev text, loc text default null, lat double precision default null,
  lng double precision default null, gps boolean default false) returns json
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'view');
begin
  if not me.location_consent then return json_build_object('ok', false, 'reason', 'no_consent'); end if;
  insert into public.devices(company_id, dev, module, user_id, loc, lat, lng, gps)
  values (me.company_id, left(loom_dev_loc.dev, 80), 'loom', me.id, left(loom_dev_loc.loc, 200), loom_dev_loc.lat, loom_dev_loc.lng, coalesce(loom_dev_loc.gps, false))
  on conflict (company_id, dev) do update set user_id = me.id, loc = excluded.loc, lat = excluded.lat, lng = excluded.lng,
    gps = excluded.gps, last_seen = now();
  return json_build_object('ok', true);
end $$;

create or replace function public.loom_loc_log(dev text, lat double precision default null, lng double precision default null,
  loc text default null) returns json
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'view');
begin
  if not me.location_consent then return json_build_object('ok', false, 'reason', 'no_consent'); end if;
  insert into public.location_log(company_id, user_id, dev, lat, lng, loc)
  values (me.company_id, me.id, left(loom_loc_log.dev, 80), loom_loc_log.lat, loom_loc_log.lng, left(loom_loc_log.loc, 200));
  delete from public.location_log where company_id = me.company_id and ts < now() - interval '30 days';
  return json_build_object('ok', true);
end $$;

create or replace function public.loom_loc_trail(t_dev text, hrs int default 72) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('lat', lat, 'lng', lng, 'loc', loc, 'ts', ts) order by ts)
          from public.location_log where company_id = me.company_id and dev = t_dev
           and ts > now() - make_interval(hours => least(coalesce(hrs, 72), 720))), '[]'::json);
end $$;

create or replace function public.loom_dev_flag(dev text, proxy boolean default false, isp text default null) returns json
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'view');
begin
  update public.devices d set proxy = coalesce(loom_dev_flag.proxy, false), isp = left(loom_dev_flag.isp, 80)
   where d.company_id = me.company_id and d.dev = loom_dev_flag.dev;
  return json_build_object('ok', true);
end $$;

create or replace function public.loom_dev_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('dev', d.dev, 'username', p.login_id, 'name', p.name, 'kind', d.kind,
            'last_seen', d.last_seen, 'blocked', d.blocked, 'loc', d.loc, 'lat', d.lat, 'lng', d.lng, 'gps', d.gps,
            'proxy', d.proxy, 'isp', d.isp) order by d.last_seen desc)
          from public.devices d left join public.profiles p on p.id = d.user_id where d.company_id = me.company_id), '[]'::json);
end $$;

create or replace function public.loom_dev_block(dev text, val boolean) returns json
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_admin_or_fail();
begin
  update public.devices d set blocked = coalesce(val, false) where d.company_id = me.company_id and d.dev = loom_dev_block.dev;
  return json_build_object('ok', true);
end $$;

create or replace function public.loom_hist_list(n int default 200) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('username', p.login_id, 'name', p.name, 'ts', h.ts, 'dev', h.dev, 'module', h.module) order by h.ts desc)
          from (select * from public.login_history where company_id = me.company_id order by ts desc limit least(coalesce(n, 200), 1000)) h
          left join public.profiles p on p.id = h.user_id), '[]'::json);
end $$;

create or replace function public.loom_err_add(msg text default null, stack text default null, ua text default null) returns json
language plpgsql security definer set search_path = public as $$
begin return public.sk_err_add('loom', msg, stack, null, null, null, ua); end $$;
create or replace function public.loom_err_list(n int default 200) returns json
language plpgsql stable security definer set search_path = public as $$
begin return public.sk_err_list('loom', n); end $$;
create or replace function public.loom_err_clear() returns json
language plpgsql security definer set search_path = public as $$
begin return public.sk_err_clear('loom'); end $$;
create or replace function public.loom_db_size() returns json
language plpgsql stable security definer set search_path = public as $$
begin return public.sk_db_size(); end $$;

-- people are managed only in the portal now; the Loom screen shows the list read-only
create or replace function public.loom_user_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('username', p.login_id, 'name', p.name,
            'role', case when p.role in ('owner','admin') then 'admin' else 'user' end, 'blocked', p.blocked,
            'rights', json_build_object('_edit', coalesce(r.can_edit, p.role <> 'user'), '_del', coalesce(r.can_delete, p.role <> 'user'),
                                        '_tabs', to_json(coalesce(r.tabs, '{}'))), 'rights_until', null) order by p.created_at)
          from public.profiles p left join public.user_rights r on r.user_id = p.id and r.module = 'loom'
          where p.company_id = me.company_id and (p.role <> 'user' or r.user_id is not null)), '[]'::json);
end $$;

-- one roll's details (QR scan in other apps)
create or replace function public.loom_roll(k text, rno text) returns json
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare cid uuid := private.sk_company_id(); r json;
begin
  if cid is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  select x into r from public.loom_state s, jsonb_array_elements(coalesce(s.v->'ROLLS', '[]'::jsonb)) x
   where s.company_id = cid and s.k = loom_roll.k and (x->>'no' = rno or x->>'roll' = rno) limit 1;
  return r;
end $$;

-- live machine data: read by signed-in Loom users; written by the SK Connect agent with its secret token
create or replace function public.loom_conn_get(p_key text) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_need('loom', 'view'); c public.loom_conn;
begin
  select * into c from public.loom_conn where company_id = me.company_id and k = p_key;
  return case when c.k is null then null else json_build_object('payload', c.payload, 'updated_at', c.updated_at) end;
end $$;

create or replace function public.loom_conn_set_token(p_key text, p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  if length(coalesce(p_token, '')) < 24 then raise exception 'TOKEN_TOO_SHORT'; end if;
  insert into public.loom_conn(company_id, k, token_hash) values (me.company_id, p_key, crypt(p_token, gen_salt('bf')))
  on conflict (company_id, k) do update set token_hash = excluded.token_hash;
  return json_build_object('ok', true);
end $$;

-- called by the agent without a person signed in: needs the company code and the secret token set by an admin
create or replace function public.loom_conn_push(p_company text, p_key text, p_payload jsonb, p_token text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare c public.loom_conn;
begin
  select lc.* into c from public.loom_conn lc join public.companies co on co.id = lc.company_id
   where co.code = lower(btrim(p_company)) and co.status = 'active' and lc.k = p_key;
  if c.k is null or c.token_hash is null or crypt(coalesce(p_token, ''), c.token_hash) <> c.token_hash then
    raise exception 'BAD_TOKEN' using errcode = '28000';
  end if;
  if pg_column_size(p_payload) > 2000000 then raise exception 'PAYLOAD_TOO_LARGE'; end if;
  update public.loom_conn set payload = p_payload, updated_at = now() where company_id = c.company_id and k = p_key;
  return json_build_object('ok', true);
end $$;

-- =====================================================================================
--  WAREHOUSE
-- =====================================================================================
create or replace function public.wh_kv_ver() returns bigint
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_need('warehouse', 'view');
begin
  return coalesce((select max(ver) from public.wh_kv where company_id = me.company_id), 0);
end $$;

create or replace function public.wh_kv_since(since bigint default 0, lim int default 100) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_need('warehouse', 'view');
begin
  return coalesce((select json_agg(json_build_object('k', k, 'v', v, 'ver', ver, 'deleted', deleted) order by ver)
          from (select * from public.wh_kv where company_id = me.company_id and ver > coalesce(since, 0) order by ver
                limit greatest(1, least(coalesce(lim, 100), 500))) x), '[]'::json);
end $$;

create or replace function public.wh_kv_put(k text, v text, base_ver bigint default null) returns bigint
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('warehouse', 'edit'); nv bigint; cv bigint;
begin
  perform pg_advisory_xact_lock(hashtext('wh_kv:' || me.company_id::text || ':' || wh_kv_put.k));
  if base_ver is not null then
    select ver into cv from public.wh_kv w where w.company_id = me.company_id and w.k = wh_kv_put.k and not w.deleted;
    if coalesce(cv, 0) <> base_ver then raise exception 'CONFLICT'; end if;
  end if;
  nv := nextval('public.wh_kv_seq');
  insert into public.wh_kv as w (company_id, k, v, ver, deleted, updated_at, updated_by)
  values (me.company_id, wh_kv_put.k, wh_kv_put.v, nv, false, now(), me.id)
  on conflict (company_id, k) do update set v = excluded.v, ver = nv, deleted = false, updated_at = now(), updated_by = me.id;
  return nv;
end $$;

create or replace function public.wh_kv_del(k text) returns bigint
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('warehouse', 'delete'); nv bigint := nextval('public.wh_kv_seq');
begin
  update public.wh_kv w set v = null, deleted = true, ver = nv, updated_at = now(), updated_by = me.id
   where w.company_id = me.company_id and w.k = wh_kv_del.k;
  return nv;
end $$;

-- latest Warehouse details of one roll (Cutting QR scan) — for Warehouse or Cutting users
create or replace function public.wh_roll_find(rno text) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); js text; r json;
begin
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  if not (private.sk_can('warehouse', 'view') or private.sk_can('cutting', 'view')) then
    raise exception 'NO_PERMISSION: warehouse view' using errcode = '42501'; end if;
  select x.v into js from public.wh_kv x where x.company_id = me.company_id and x.k = 'rolls_v1' and not x.deleted;
  if js is null or btrim(js) = '' then return null; end if;
  select e into r from json_array_elements(js::json) e where btrim(coalesce(e->>'roll', '')) = btrim(coalesce(rno, '')) limit 1;
  return r;
end $$;

-- =====================================================================================
--  CUTTING
-- =====================================================================================
create or replace function public.comsyn_login(d text default null) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'view'); r public.user_rights;
begin
  select * into r from public.user_rights where user_id = me.id and module = 'cutting';
  insert into public.login_history(company_id, user_id, module, dev) values (me.company_id, me.id, 'cutting', left(d, 80));
  return json_build_object('username', upper(me.name),
    'role', case when me.role in ('owner','admin') then 'admin' else 'user' end,
    'can_edit', me.role in ('owner','admin') or coalesce(r.can_edit, false),
    'can_delete', me.role in ('owner','admin') or coalesce(r.can_delete, false),
    'tabs', case when me.role in ('owner','admin') or r.tabs is null or cardinality(r.tabs) = 0 then null else array_to_string(r.tabs, ',') end,
    'tab_rights', null, 'rights_until', '', 'expired', false);
end $$;

-- people are managed in the portal; Cutting shows them read-only
create or replace function public.comsyn_user_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('username', upper(p.name), 'login', p.login_id,
            'role', case when p.role in ('owner','admin') then 'admin' else 'user' end,
            'can_edit', p.role <> 'user' or coalesce(r.can_edit, false),
            'can_delete', p.role <> 'user' or coalesce(r.can_delete, false),
            'blocked', p.blocked) order by p.created_at)
          from public.profiles p left join public.user_rights r on r.user_id = p.id and r.module = 'cutting'
          where p.company_id = me.company_id and (p.role <> 'user' or r.user_id is not null)), '[]'::json);
end $$;

create or replace function public.comsyn_get_state() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'view');
begin
  return coalesce((select json_agg(json_build_object('k', k, 'v', v)) from public.comsyn_state where company_id = me.company_id), '[]'::json);
end $$;

create or replace function public.comsyn_set_state(kk text, vv text) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'edit');
begin
  insert into public.comsyn_state(company_id, k, v, updated_at, updated_by) values (me.company_id, kk, vv, clock_timestamp(), me.id)
  on conflict (company_id, k) do update set v = excluded.v, updated_at = excluded.updated_at, updated_by = excluded.updated_by;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_state_ver() returns text
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'view');
begin
  return (select md5(coalesce(max(updated_at)::text, '0') || ':' || count(*)) from public.comsyn_state where company_id = me.company_id);
end $$;

create or replace function public.comsyn_rec_ver() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'view');
begin
  return (select json_build_object('n', count(*), 'mx', private.sk_ts(max(updated_at))) from public.comsyn_records where company_id = me.company_id);
end $$;

create or replace function public.comsyn_rec_since(since text default null, lim int default 500) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'view');
begin
  return coalesce((select json_agg(json_build_object('id', id, 'data', data, 'deleted', deleted,
            'updated_at', private.sk_ts(updated_at)) order by updated_at)
          from (select * from public.comsyn_records
                where company_id = me.company_id and (since is null or since = '' or updated_at > since::timestamptz)
                order by updated_at limit greatest(1, least(coalesce(lim, 500), 2000))) x), '[]'::json);
end $$;

create or replace function public.comsyn_rec_upsert(recs jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'edit'); el jsonb; ts timestamptz; prev timestamptz; n int := 0;
begin
  perform pg_advisory_xact_lock(hashtext('comsyn_rec:' || me.company_id::text));
  select max(updated_at) into prev from public.comsyn_records where company_id = me.company_id;
  for el in select * from jsonb_array_elements(coalesce(recs, '[]'::jsonb)) loop
    if coalesce(el->>'id', '') = '' then continue; end if;
    ts := greatest(clock_timestamp(), coalesce(prev, '-infinity'::timestamptz) + interval '1 microsecond'); prev := ts;
    insert into public.comsyn_records(company_id, id, data, deleted, updated_at, updated_by)
    values (me.company_id, el->>'id', el, false, ts, me.id)
    on conflict (company_id, id) do update set data = excluded.data, deleted = false, updated_at = excluded.updated_at, updated_by = excluded.updated_by;
    n := n + 1;
  end loop;
  return json_build_object('ok', true, 'n', n);
end $$;

create or replace function public.comsyn_rec_delete(ids jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'delete'); i text; ts timestamptz; prev timestamptz; n int := 0;
begin
  perform pg_advisory_xact_lock(hashtext('comsyn_rec:' || me.company_id::text));
  select max(updated_at) into prev from public.comsyn_records where company_id = me.company_id;
  for i in select jsonb_array_elements_text(coalesce(ids, '[]'::jsonb)) loop
    ts := greatest(clock_timestamp(), coalesce(prev, '-infinity'::timestamptz) + interval '1 microsecond'); prev := ts;
    insert into public.comsyn_records(company_id, id, data, deleted, updated_at, updated_by)
    values (me.company_id, i, null, true, ts, me.id)
    on conflict (company_id, id) do update set data = null, deleted = true, updated_at = excluded.updated_at, updated_by = excluded.updated_by;
    n := n + 1;
  end loop;
  return json_build_object('ok', true, 'n', n);
end $$;

create or replace function public.comsyn_heartbeat(s text default null, d text default null, agent text default null, loc text default null) returns json
language plpgsql security definer set search_path = public as $$
#variable_conflict use_variable
declare me public.profiles := private.sk_me(); b boolean;
begin
  if me.id is null then return json_build_object('error', 'unauthorized'); end if;
  if not private.sk_can('cutting', 'view') then return json_build_object('error', 'blocked'); end if;
  perform public.sk_presence_ping('cutting', null, d);
  if coalesce(s, '') = '' then return json_build_object('ok', true); end if;
  insert into public.comsyn_sessions(company_id, sid, user_id, username, device, agent, location)
  values (me.company_id, left(s, 80), me.id, me.name, case when agent ~* 'mobile|android|iphone' then 'MOBILE' else 'DESKTOP' end,
          left(agent, 300), case when me.location_consent then nullif(left(loc, 200), '') else null end)
  on conflict (company_id, sid) do update set last_seen = now(), username = excluded.username,
    location = coalesce(excluded.location, comsyn_sessions.location)
  returning blocked into b;
  if b then return json_build_object('error', 'blocked_session'); end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_sessions_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('sid', sid, 'username', username, 'device', device, 'agent', agent,
            'location', location, 'first_seen', first_seen, 'last_seen', last_seen, 'blocked', blocked) order by last_seen desc)
          from (select * from public.comsyn_sessions where company_id = me.company_id order by last_seen desc limit 300) x), '[]'::json);
end $$;

create or replace function public.comsyn_session_block(s text, b boolean) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  update public.comsyn_sessions set blocked = coalesce(b, false) where company_id = me.company_id and sid = s;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_login_hist_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('username', username, 'device', device, 'location', location,
            'first_seen', first_seen) order by first_seen desc)
          from (select * from public.comsyn_sessions where company_id = me.company_id order by first_seen desc limit 300) x), '[]'::json);
end $$;

create or replace function public.comsyn_audit_add(rows jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_need('cutting', 'view');
begin
  insert into public.comsyn_audit(company_id, user_id, username, action, panel, ref, detail)
  select me.company_id, me.id, me.name, left(x->>'a', 40), left(x->>'pn', 60), left(x->>'rf', 80), left(x->>'dt', 300)
  from jsonb_array_elements(coalesce(rows, '[]'::jsonb)) x limit 200;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_audit_list(lim int default 400) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return coalesce((select json_agg(json_build_object('at', at, 'username', username, 'action', action, 'panel', panel,
            'ref', ref, 'detail', detail) order by at desc)
          from (select * from public.comsyn_audit where company_id = me.company_id order by at desc limit least(coalesce(lim, 400), 2000)) x), '[]'::json);
end $$;

create or replace function public.comsyn_err_log(msg text default null, src text default null, stack text default null,
  page text default null, dev text default null, ua text default null) returns json
language plpgsql security definer set search_path = public as $$
begin return public.sk_err_add('cutting', msg, stack, src, page, dev, ua); end $$;

create or replace function public.comsyn_err_list(lim int default 60) returns json
language plpgsql stable security definer set search_path = public as $$
begin return public.sk_err_list('cutting', least(coalesce(lim, 60), 500)); end $$;

create or replace function public.comsyn_db_size() returns json
language plpgsql stable security definer set search_path = public as $$
begin return public.sk_db_size(); end $$;

create or replace function public.comsyn_fy_list() returns json
language plpgsql stable security definer set search_path = public as $$
declare cid uuid := private.sk_company_id();
begin
  if cid is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  return coalesce((select json_agg(json_build_object('start_date', to_char(s, 'DD/MM/YYYY'), 'end_date', to_char(e, 'DD/MM/YYYY')) order by s)
                   from public.fin_years where company_id = cid), '[]'::json);
end $$;

create or replace function public.comsyn_locreq_get() returns boolean
language plpgsql stable security definer set search_path = public as $$
declare cid uuid := private.sk_company_id();
begin
  return coalesce((select (v)::text::boolean from public.app_settings where company_id = cid and module = 'cutting' and k = 'locreq'), false);
end $$;

create or replace function public.comsyn_locreq_set(v boolean) returns json
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_admin_or_fail();
begin
  insert into public.app_settings(company_id, module, k, v) values (me.company_id, 'cutting', 'locreq', to_jsonb(coalesce(comsyn_locreq_set.v, false)))
  on conflict (company_id, module, k) do update set v = excluded.v;
  return json_build_object('ok', true);
end $$;

-- =====================================================================================
--  who may call what: everything above is for signed-in people only, except the agent push
-- =====================================================================================
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and (p.proname like 'loom\_%' or p.proname like 'wh\_%' or p.proname like 'comsyn\_%'
                  or p.proname in ('sk_fy_list','sk_fy_save','sk_fy_delete','sk_presence_ping','sk_presence_list',
                                   'sk_err_add','sk_err_list','sk_err_clear','sk_db_size')) loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
revoke all on function public.loom_conn_push(text,text,jsonb,text) from public, authenticated;
grant execute on function public.loom_conn_push(text,text,jsonb,text) to anon;

notify pgrst, 'reload schema';
