-- SK ENTERPRISES — CLIENT SETUP  ·  PART 2 of 2  (Part 1 ke baad Run karo)
-- Aakhri line: grant execute on function public.wh_roll_find(text, text, text) to anon, authenticated;


create or replace function public.comsyn_err_list(u text, p text, lim int default 60)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  return (select coalesce(json_agg(json_build_object('at', at, 'username', username, 'msg', msg, 'page', page,
            'src', src, 'dev', dev) order by at desc), '[]'::json)
          from (select * from public.comsyn_errors order by at desc limit least(coalesce(lim, 60), 500)) x);
end $$;

-- ---- misc ----
create or replace function public.comsyn_db_size(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return public._sk_db_size();
end $$;

create or replace function public.comsyn_fy_list()
returns json language sql stable security definer set search_path to 'public' as $$
  select coalesce(json_agg(json_build_object('start_date', to_char(s, 'DD/MM/YYYY'), 'end_date', to_char(e, 'DD/MM/YYYY')) order by s), '[]'::json)
  from public.sk_fy;
$$;

create or replace function public.comsyn_locreq_get()
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (v)::text::boolean from public.comsyn_settings where k = 'locreq'), false);
$$;

create or replace function public.comsyn_locreq_set(u text, p text, v boolean)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  insert into public.comsyn_settings(k, v) values ('locreq', to_jsonb(coalesce(v, false)))
  on conflict (k) do update set v = excluded.v;
  return json_build_object('ok', true);
end $$;

-- ---- users: ab SK Portal se banate hain. Yahan sirf list dikhti hai ----
create or replace function public.comsyn_user_list(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  return (select coalesce(json_agg(json_build_object('username', name, 'role',
            case when role in ('superadmin','admin') then 'admin' else 'user' end,
            'can_edit', true, 'can_delete', true, 'blocked', blocked) order by created_at), '[]'::json)
          from public.sk_users where role = 'superadmin' or 'cutting' = any(mods));
end $$;

create or replace function public.comsyn_user_save(u text, p text, t_user text default null, t_pass text default null,
  t_role text default null, t_edit boolean default null, t_delete boolean default null, t_tabs text default null,
  t_blocked boolean default null, t_tab_rights jsonb default null, t_days int default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  return json_build_object('error', 'Users ab SK Portal ke "Users" button se banao / badlo');
end $$;

create or replace function public.comsyn_user_delete(u text, p text, t_user text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  return json_build_object('error', 'Users ab SK Portal ke "Users" button se hatao');
end $$;

-- device approval ab nahi chahiye (portal login hi kaafi hai)
create or replace function public.comsyn_device_list(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin perform public._sk_app_admin(u, p); return '[]'::json; end $$;
create or replace function public.comsyn_device_remove(u text, p text, t_id text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin perform public._sk_app_admin(u, p); return json_build_object('ok', true); end $$;
create or replace function public.comsyn_device_code(u text, p text, d text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin perform public._sk_app_auth(u, p); return json_build_object('error', 'not_needed'); end $$;
create or replace function public.comsyn_device_claim(u text, p text, d text default null, c text default null, n text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin perform public._sk_app_auth(u, p); return json_build_object('ok', true); end $$;


-- =====================================================================
-- LOOM  (loom_*)  — portal ke sk_* functions se naam alag rakha hai
-- =====================================================================
create table if not exists public.loom_state (
  k text primary key, v jsonb, ver bigint not null default 0,
  updated_at timestamptz not null default now(), updated_by text
);
create table if not exists public.loom_rights (
  username text primary key, role text not null default 'user',
  rights jsonb not null default '{}'::jsonb, rights_until date, blocked boolean not null default false
);
create table if not exists public.loom_devices (
  dev text primary key, username text, kind text, ua text,
  last_seen timestamptz not null default now(), blocked boolean not null default false,
  loc text, lat double precision, lng double precision, gps boolean default false,
  proxy boolean default false, isp text
);
create table if not exists public.loom_loc_log (
  id bigserial primary key, ts timestamptz not null default now(),
  dev text, username text, lat double precision, lng double precision, loc text
);
create table if not exists public.loom_hist (
  id bigserial primary key, ts timestamptz not null default now(), username text, dev text
);
create table if not exists public.loom_errors (
  id bigserial primary key, ts timestamptz not null default now(), username text, msg text, stack text, ua text
);
create table if not exists public.loom_conn (
  k text primary key, payload jsonb, token text, updated_at timestamptz not null default now()
);
alter table public.loom_state   enable row level security;
alter table public.loom_rights  enable row level security;
alter table public.loom_devices enable row level security;
alter table public.loom_loc_log enable row level security;
alter table public.loom_hist    enable row level security;
alter table public.loom_errors  enable row level security;
alter table public.loom_conn    enable row level security;

create or replace function public._loom_role(me public.sk_users)
returns text language sql stable security definer set search_path to 'public' as $$
  select case when me.role in ('superadmin','admin') then 'admin'
              else coalesce((select role from public.loom_rights where username = me.id), 'user') end;
$$;

create or replace function public._loom_admin(u text, p text)
returns public.sk_users language plpgsql stable security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users;
begin
  me := public._sk_app_auth(u, p);
  if public._loom_role(me) <> 'admin' then raise exception 'NOT_ADMIN'; end if;
  return me;
end $$;

create or replace function public.loom_login(u text, p text, dev text default null, ua text default null,
                                             code text default null, kind text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; lr public.loom_rights; rl text; dblk boolean;
begin
  begin me := public._sk_app_auth(u, p);
  exception when others then
    if sqlerrm = 'blocked' then raise exception 'BLOCKED'; end if;
    raise exception 'BAD_PASS';
  end;
  select * into lr from public.loom_rights where username = me.id;
  rl := public._loom_role(me);
  if rl <> 'admin' then
    if coalesce(lr.blocked, false) then raise exception 'BLOCKED'; end if;
    if lr.rights_until is not null and lr.rights_until < current_date then raise exception 'RIGHTS_EXPIRED'; end if;
  end if;
  if coalesce(dev, '') <> '' then
    insert into public.loom_devices(dev, username, kind, ua) values (dev, me.id, kind, left(ua, 180))
    on conflict (dev) do update set username = excluded.username, kind = excluded.kind, ua = excluded.ua, last_seen = now()
    returning blocked into dblk;
    if dblk and rl <> 'admin' then raise exception 'DEVICE_BLOCKED'; end if;
  end if;
  insert into public.loom_hist(username, dev) values (me.id, dev);
  delete from public.loom_hist where ts < now() - interval '120 days';
  return json_build_object('username', me.id, 'role', rl, 'rights', coalesce(lr.rights, '{}'::jsonb),
                           'sid', md5(random()::text || clock_timestamp()::text), 'rights_until', lr.rights_until);
end $$;

create or replace function public.loom_get_state(u text, p text, k text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare r public.loom_state;
begin
  perform public._sk_app_auth(u, p);
  select * into r from public.loom_state s where s.k = loom_get_state.k;
  return json_build_object('v', r.v, 'ver', coalesce(r.ver, 0));
end $$;

create or replace function public.loom_set_state(u text, p text, k text, v jsonb)
returns bigint language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; nv bigint;
begin
  me := public._sk_app_auth(u, p);
  insert into public.loom_state as s (k, v, ver, updated_at, updated_by) values (loom_set_state.k, loom_set_state.v, 1, now(), me.id)
  on conflict (k) do update set v = excluded.v, ver = s.ver + 1, updated_at = now(), updated_by = me.id
  returning s.ver into nv;
  return nv;
end $$;

create or replace function public.loom_state_ver(u text, p text, k text)
returns bigint language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return coalesce((select ver from public.loom_state s where s.k = loom_state_ver.k), 0);
end $$;

create or replace function public.loom_heartbeat(u text, p text, sid text default null, dev text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; b boolean;
begin
  me := public._sk_app_auth(u, p);
  if coalesce(dev, '') <> '' then
    update public.loom_devices set last_seen = now(), username = me.id where loom_devices.dev = loom_heartbeat.dev returning blocked into b;
    if b and public._loom_role(me) <> 'admin' then raise exception 'DEVICE_BLOCKED'; end if;
  end if;
  return json_build_object('ok', true);
end $$;

-- Financial Year: Portal wali hi list (sk_fy)
create or replace function public.loom_fy_list()
returns json language sql stable security definer set search_path to 'public' as $$
  select coalesce(json_agg(json_build_object('start', to_char(s, 'YYYY-MM-DD'), 'end', to_char(e, 'YYYY-MM-DD')) order by s), '[]'::json)
  from public.sk_fy;
$$;
create or replace function public.loom_fy_save(u text, p text, s date, e date)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  if e <= s then raise exception 'BAD_DATES'; end if;
  insert into public.sk_fy(s, e) values (s, e) on conflict (s) do update set e = excluded.e;
  return public.loom_fy_list();
end $$;
create or replace function public.loom_fy_del(u text, p text, s date, e date default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  if (select count(*) from public.sk_fy) <= 1 then raise exception 'LAST_FY'; end if;
  delete from public.sk_fy where sk_fy.s = loom_fy_del.s;
  return public.loom_fy_list();
end $$;

-- devices / location
create or replace function public.loom_dev_loc(u text, p text, dev text, loc text default null,
                                               lat double precision default null, lng double precision default null, gps boolean default false)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users;
begin
  me := public._sk_app_auth(u, p);
  insert into public.loom_devices(dev, username, loc, lat, lng, gps) values (dev, me.id, loc, lat, lng, coalesce(gps, false))
  on conflict (dev) do update set username = me.id, loc = excluded.loc, lat = excluded.lat, lng = excluded.lng,
    gps = excluded.gps, last_seen = now();
  return json_build_object('ok', true);
end $$;
create or replace function public.loom_loc_log(u text, p text, dev text, lat double precision default null,
                                               lng double precision default null, loc text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users;
begin
  me := public._sk_app_auth(u, p);
  insert into public.loom_loc_log(dev, username, lat, lng, loc) values (dev, me.id, lat, lng, loc);
  delete from public.loom_loc_log where ts < now() - interval '30 days';
  return json_build_object('ok', true);
end $$;
create or replace function public.loom_loc_trail(u text, p text, t_dev text, hrs int default 72)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  return (select coalesce(json_agg(json_build_object('lat', lat, 'lng', lng, 'loc', loc, 'ts', ts) order by ts), '[]'::json)
          from public.loom_loc_log where dev = t_dev and ts > now() - make_interval(hours => coalesce(hrs, 72)));
end $$;
create or replace function public.loom_dev_flag(u text, p text, dev text, proxy boolean default false, isp text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  update public.loom_devices set proxy = coalesce(loom_dev_flag.proxy, false), isp = left(loom_dev_flag.isp, 80)
   where loom_devices.dev = loom_dev_flag.dev;
  return json_build_object('ok', true);
end $$;
create or replace function public.loom_dev_list(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  return (select coalesce(json_agg(json_build_object('dev', dev, 'username', username, 'kind', kind, 'last_seen', last_seen,
            'blocked', blocked, 'loc', loc, 'lat', lat, 'lng', lng, 'gps', gps, 'proxy', proxy, 'isp', isp) order by last_seen desc), '[]'::json)
          from public.loom_devices);
end $$;
create or replace function public.loom_dev_block(u text, p text, dev text, val boolean)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  update public.loom_devices set blocked = coalesce(val, false) where loom_devices.dev = loom_dev_block.dev;
  return json_build_object('ok', true);
end $$;

-- history / errors / size
create or replace function public.loom_hist_list(u text, p text, n int default 200)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  return (select coalesce(json_agg(json_build_object('username', username, 'ts', ts, 'dev', dev) order by ts desc), '[]'::json)
          from (select * from public.loom_hist order by ts desc limit least(coalesce(n, 200), 1000)) x);
end $$;
create or replace function public.loom_err_add(u text, p text, msg text default null, stack text default null, ua text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users;
begin
  me := public._sk_app_auth(u, p);
  insert into public.loom_errors(username, msg, stack, ua) values (me.id, left(msg, 500), left(stack, 2000), left(ua, 200));
  delete from public.loom_errors where ts < now() - interval '60 days';
  return json_build_object('ok', true);
end $$;
create or replace function public.loom_err_list(u text, p text, n int default 200)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  return (select coalesce(json_agg(json_build_object('ts', ts, 'username', username, 'msg', msg) order by ts desc), '[]'::json)
          from (select * from public.loom_errors order by ts desc limit least(coalesce(n, 200), 1000)) x);
end $$;
create or replace function public.loom_err_clear(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  delete from public.loom_errors;
  return json_build_object('ok', true);
end $$;
create or replace function public.loom_db_size(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return public._sk_db_size();
end $$;

-- users: Portal ke users hi dikhte hain; Loom me sirf unke Loom-rights set hote hain
create or replace function public.loom_user_list(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  return (select coalesce(json_agg(json_build_object('username', s.id, 'name', s.name,
            'role', public._loom_role(s), 'blocked', (s.blocked or coalesce(r.blocked, false)),
            'rights', coalesce(r.rights, '{}'::jsonb), 'rights_until', r.rights_until) order by s.created_at), '[]'::json)
          from public.sk_users s left join public.loom_rights r on r.username = s.id
          where s.role = 'superadmin' or 'loom' = any(s.mods));
end $$;
create or replace function public.loom_user_save(u text, p text, uname text, pass text default null, role text default 'user',
                                                 blocked boolean default false, rights jsonb default '{}'::jsonb,
                                                 rights_until date default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare t public.sk_users;
begin
  perform public._loom_admin(u, p);
  select * into t from public.sk_users where id = lower(trim(uname));
  if t.id is null then raise exception 'NO_USER — naya user pehle SK Portal ke "Users" me banao'; end if;
  insert into public.loom_rights(username, role, rights, rights_until, blocked)
  values (t.id, case when loom_user_save.role = 'admin' then 'admin' else 'user' end,
          coalesce(loom_user_save.rights, '{}'::jsonb), loom_user_save.rights_until, coalesce(loom_user_save.blocked, false))
  on conflict (username) do update set role = excluded.role, rights = excluded.rights,
    rights_until = excluded.rights_until, blocked = excluded.blocked;
  return json_build_object('ok', true);
end $$;
create or replace function public.loom_user_delete(u text, p text, uname text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._loom_admin(u, p);
  delete from public.loom_rights where username = lower(trim(uname));   -- sirf Loom ke rights hatte hain
  return json_build_object('ok', true);
end $$;

-- QR scan wala public roll page (bina login)
create or replace function public.loom_roll(k text, rno text)
returns json language sql stable security definer set search_path to 'public' as $$
  select x from public.loom_state s, jsonb_array_elements(coalesce(s.v->'ROLLS', '[]'::jsonb)) x
  where s.k = loom_roll.k and (x->>'no' = rno or x->>'roll' = rno)
  limit 1;
$$;

-- PC agent ka live data
create or replace function public.loom_conn_push(p_key text, p_payload jsonb, p_token text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare t text;
begin
  select token into t from public.loom_conn where k = p_key;
  if t is not null and t <> coalesce(p_token, '') then raise exception 'BAD_TOKEN'; end if;
  insert into public.loom_conn(k, payload, token, updated_at) values (p_key, p_payload, nullif(p_token, ''), now())
  on conflict (k) do update set payload = excluded.payload, updated_at = now();
  return json_build_object('ok', true);
end $$;
create or replace function public.loom_conn_get(p_key text)
returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object('payload', payload, 'updated_at', updated_at) from public.loom_conn where k = p_key;
$$;


-- =====================================================================
-- WAREHOUSE  (wh_*) — har device ka data cloud me (key-value)
-- =====================================================================
create sequence if not exists public.wh_kv_seq;
create table if not exists public.wh_kv (
  k text primary key, v text, ver bigint not null, deleted boolean not null default false,
  updated_at timestamptz not null default now(), updated_by text
);
create index if not exists wh_kv_ver on public.wh_kv(ver);
alter table public.wh_kv enable row level security;

create or replace function public.wh_kv_ver(u text, p text)
returns bigint language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return coalesce((select max(ver) from public.wh_kv), 0);
end $$;

create or replace function public.wh_kv_since(u text, p text, since bigint default 0, lim int default 100)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return (select coalesce(json_agg(json_build_object('k', k, 'v', v, 'ver', ver, 'deleted', deleted) order by ver), '[]'::json)
          from (select * from public.wh_kv where ver > coalesce(since, 0) order by ver
                limit greatest(1, least(coalesce(lim, 100), 500))) x);
end $$;

-- base_ver: device ne aakhri baar is key ka kaunsa version dekha tha. Beech me kisi aur ne
-- badla ho to CONFLICT — device pehle naya data jodta hai, phir dobara bhejta hai (koi entry nahi udti)
drop function if exists public.wh_kv_put(text, text, text, text);
create or replace function public.wh_kv_put(u text, p text, k text, v text, base_ver bigint default null)
returns bigint language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; nv bigint; cv bigint;
begin
  me := public._sk_app_auth(u, p);
  perform pg_advisory_xact_lock(hashtext('wh_kv:' || wh_kv_put.k));
  if base_ver is not null then
    select ver into cv from public.wh_kv where wh_kv.k = wh_kv_put.k and not deleted;
    if coalesce(cv, 0) <> base_ver then raise exception 'CONFLICT'; end if;
  end if;
  nv := nextval('public.wh_kv_seq');
  insert into public.wh_kv as w (k, v, ver, deleted, updated_at, updated_by) values (wh_kv_put.k, wh_kv_put.v, nv, false, now(), me.id)
  on conflict (k) do update set v = excluded.v, ver = nv, deleted = false, updated_at = now(), updated_by = me.id;
  return nv;
end $$;

create or replace function public.wh_kv_del(u text, p text, k text)
returns bigint language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; nv bigint := nextval('public.wh_kv_seq');
begin
  me := public._sk_app_auth(u, p);
  update public.wh_kv set v = null, deleted = true, ver = nv, updated_at = now(), updated_by = me.id where wh_kv.k = wh_kv_del.k;
  return nv;
end $$;

-- Print bridge (phone se QR print → PC ka printer)
create table if not exists public.roll_print_jobs (
  id uuid primary key default gen_random_uuid(),
  roll text, tspl text,
  status text default 'pending',
  created_at timestamptz default now()
);
alter table public.roll_print_jobs enable row level security;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'roll_print_jobs' and policyname = 'p_all') then
    create policy p_all on public.roll_print_jobs for all using (true) with check (true);
  end if;
end $$;
delete from public.roll_print_jobs where created_at < now() - interval '7 days';

-- anon (website) ko sirf functions chalane do
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.roll_print_jobs to anon, authenticated;


-- SK ENTERPRISES — Live user status (Online / Offline + kaunsa module use ho raha hai)
-- Supabase → SQL Editor → paste → Run. Dobara chalana safe hai.
create table if not exists public.sk_presence (
  id   text primary key,
  mod  text,
  tab  text,
  dev  text,
  off  boolean not null default false,
  at   timestamptz not null default now()
);
alter table public.sk_presence enable row level security;
revoke all on public.sk_presence from anon, authenticated;

create or replace function public.sk_presence_ping(p_u text, p_p text, p_mod text default null, p_tab text default null, p_dev text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
declare me public.sk_users; o boolean := (coalesce(p_mod,'') = 'offline');
begin
  me := public._sk_app_auth(p_u, p_p);
  insert into public.sk_presence(id, mod, tab, dev, off, at)
  values (me.id, case when o then null else left(p_mod,20) end, case when o then null else left(p_tab,60) end, left(p_dev,40), o, now())
  on conflict (id) do update set
    mod = case when o then public.sk_presence.mod else excluded.mod end,
    tab = case when o then public.sk_presence.tab else excluded.tab end,
    dev = excluded.dev, off = o, at = now();
  return json_build_object('ok', true);
end $$;

create or replace function public.sk_presence_list(p_u text, p_p text)
returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public._sk_app_admin(p_u, p_p);
  return (select coalesce(json_agg(json_build_object('id', id, 'mod', mod, 'tab', tab, 'off', off,
            'age', greatest(0, extract(epoch from (now() - at)))::int)), '[]'::json) from public.sk_presence);
end $$;

grant execute on function public.sk_presence_ping(text, text, text, text, text) to anon, authenticated;
grant execute on function public.sk_presence_list(text, text) to anon, authenticated;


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
