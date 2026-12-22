-- SK ENTERPRISES — CLIENT SETUP  ·  PART 1 of 2  (pehle ye Run karo, phir Part 2)
-- ============================================================
-- SK ENTERPRISES — CLIENT SETUP (naye client ke apne Supabase project me chalana hai)
-- Isme: Users + Loom Planning + Warehouse + Cutting + Live status + Roll lookup
-- Supabase (CLIENT ka project) → SQL Editor → paste → Run. Dobara chalana safe hai.
-- Pehla login: admin / admin123  (login karke turant password badal dena)
-- License table yahan NAHI hai — license hamesha aapke (SK ENTERPRISES) Supabase me rehta hai.
-- ============================================================

-- =====================================================================
--  SK ENTERPRISES — POORA BACKEND (ek hi file)
--  Portal (login, users, FY) + Loom Planning + Warehouse + Cutting + Print Bridge
--  Designed & Developed by: Sharad Kumar
--
--  Kaise chalaye: Supabase → SQL Editor → New query → poori file paste → Run
--  Ye file dobara chalana bhi safe hai (data nahi mitata).
--  Naya Supabase project banana ho to bhi bas yahi ek file chalani hai.
--
--  Bhaag:
--    PART 1 — Portal: sk_users, sk_fy, login, users, financial year
--    PART 2 — Portal update: user Edit + Block/Unblock
--    PART 3 — Apps: Cutting (comsyn_*), Loom (loom_*), Warehouse (wh_kv), Print Bridge
-- =====================================================================

-- ######################## PART 1 — PORTAL ########################
-- =====================================================================
--  SK ENTERPRISES — Portal (Users + Financial Year) — Supabase setup
--  Supabase > SQL Editor > New query > ye poora paste karo > RUN
--  (Dobara chalana safe hai — kuch delete nahi hota)
-- =====================================================================

-- ---------- TABLES ----------
create table if not exists public.sk_users (
  id         text primary key,            -- login User ID (lowercase)
  name       text not null,
  role       text not null default 'user', -- superadmin / admin / user
  pw         text not null,               -- password ka hash (app banata hai)
  mods       text[] not null default '{}',-- loom / warehouse / cutting
  created_at timestamptz not null default now()
);
create table if not exists public.sk_fy (
  s date primary key,                     -- start date
  e date not null                         -- end date
);

-- Tables ko seedha koi nahi padh sakta — sirf neeche wale functions se kaam hoga
alter table public.sk_users enable row level security;
alter table public.sk_fy    enable row level security;
revoke all on public.sk_users from anon, authenticated;
revoke all on public.sk_fy    from anon, authenticated;

-- ---------- PEHLA ADMIN (sirf jab table khali ho) ----------
-- User: admin   Password: admin123   (login ke baad turant badal dena)
insert into public.sk_users(id,name,role,pw,mods)
select 'admin','SHARAD KUMAR','superadmin','a55fe9b95cc3607c094d9175fe4b4f2bb8f050281ecf2c627e3a2c5e3e0e53b4','{loom,warehouse,cutting}'
where not exists (select 1 from public.sk_users);

-- Pehla Financial Year (sirf jab khali ho)
insert into public.sk_fy(s,e)
select make_date(y,4,1), make_date(y+1,3,31)
from (select case when extract(month from now())>=4 then extract(year from now())::int
                  else extract(year from now())::int-1 end as y) t
where not exists (select 1 from public.sk_fy);

-- ---------- HELPER: login check (bahar se call nahi hota) ----------
create or replace function public._sk_auth(p_u text, p_p text)
returns public.sk_users language sql stable security definer set search_path=public as $$
  select * from public.sk_users where id=lower(trim(p_u)) and pw=p_p limit 1;
$$;
revoke all on function public._sk_auth(text,text) from public, anon, authenticated;

create or replace function public._sk_admin(p_u text, p_p text)
returns public.sk_users language plpgsql stable security definer set search_path=public as $$
declare r public.sk_users;
begin
  r := public._sk_auth(p_u,p_p);
  if r.id is null then raise exception 'BAD_LOGIN'; end if;
  if r.role not in ('superadmin','admin') then raise exception 'NOT_ADMIN'; end if;
  return r;
end $$;
revoke all on function public._sk_admin(text,text) from public, anon, authenticated;

-- ---------- LOGIN ----------
create or replace function public.sk_login(p_u text, p_p text)
returns json language plpgsql security definer set search_path=public as $$
declare r public.sk_users;
begin
  r := public._sk_auth(p_u,p_p);
  if r.id is null then raise exception 'BAD_LOGIN'; end if;
  return json_build_object('id',r.id,'name',r.name,'role',r.role,'mods',r.mods);
end $$;

-- ---------- FINANCIAL YEAR ----------
create or replace function public.sk_fy_list()
returns json language sql stable security definer set search_path=public as $$
  select coalesce(json_agg(json_build_object('s',s,'e',e) order by s),'[]'::json) from public.sk_fy;
$$;

create or replace function public.sk_fy_save(p_u text, p_p text, p_s date, p_e date)
returns json language plpgsql security definer set search_path=public as $$
begin
  perform public._sk_admin(p_u,p_p);
  if p_e <= p_s then raise exception 'BAD_DATES'; end if;
  insert into public.sk_fy(s,e) values(p_s,p_e) on conflict (s) do update set e=excluded.e;
  return public.sk_fy_list();
end $$;

create or replace function public.sk_fy_delete(p_u text, p_p text, p_s date)
returns json language plpgsql security definer set search_path=public as $$
begin
  perform public._sk_admin(p_u,p_p);
  if (select count(*) from public.sk_fy) <= 1 then raise exception 'LAST_FY'; end if;
  delete from public.sk_fy where s=p_s;
  return public.sk_fy_list();
end $$;

-- ---------- USERS (sirf admin) ----------
create or replace function public.sk_users_list(p_u text, p_p text)
returns json language plpgsql security definer set search_path=public as $$
begin
  perform public._sk_admin(p_u,p_p);
  return (select coalesce(json_agg(json_build_object('id',id,'name',name,'role',role,'mods',mods) order by created_at),'[]'::json)
          from public.sk_users);
end $$;

-- naya user / user update  (p_pw khali = password wahi rahe)
create or replace function public.sk_user_save(p_u text, p_p text, p_id text, p_name text, p_role text, p_pw text, p_mods text[])
returns json language plpgsql security definer set search_path=public as $$
declare me public.sk_users; tid text := lower(trim(p_id)); old public.sk_users;
begin
  me := public._sk_admin(p_u,p_p);
  if tid='' or tid ~ '\s' then raise exception 'BAD_ID'; end if;
  if p_role not in ('admin','user') then raise exception 'BAD_ROLE'; end if;
  select * into old from public.sk_users where id=tid;
  if old.id is not null and old.role='superadmin' then raise exception 'SUPERADMIN_LOCKED'; end if;
  if old.id is null and coalesce(p_pw,'')='' then raise exception 'NEED_PW'; end if;
  insert into public.sk_users(id,name,role,pw,mods)
    values(tid, upper(trim(p_name)), p_role, p_pw, coalesce(p_mods,'{}'))
  on conflict (id) do update set name=excluded.name, role=excluded.role, mods=excluded.mods,
    pw=case when coalesce(p_pw,'')='' then public.sk_users.pw else excluded.pw end;
  return public.sk_users_list(p_u,p_p);
end $$;

create or replace function public.sk_user_delete(p_u text, p_p text, p_id text)
returns json language plpgsql security definer set search_path=public as $$
declare me public.sk_users;
begin
  me := public._sk_admin(p_u,p_p);
  if lower(p_id)=me.id then raise exception 'SELF_DELETE'; end if;
  delete from public.sk_users where id=lower(p_id) and role<>'superadmin';
  return public.sk_users_list(p_u,p_p);
end $$;

-- apna password badlo (koi bhi user)
create or replace function public.sk_change_pw(p_u text, p_p text, p_new text)
returns json language plpgsql security definer set search_path=public as $$
declare r public.sk_users;
begin
  r := public._sk_auth(p_u,p_p);
  if r.id is null then raise exception 'BAD_LOGIN'; end if;
  if coalesce(p_new,'')='' then raise exception 'NEED_PW'; end if;
  update public.sk_users set pw=p_new where id=r.id;
  return json_build_object('ok',true);
end $$;

grant execute on function public.sk_login(text,text)                                   to anon, authenticated;
grant execute on function public.sk_fy_list()                                           to anon, authenticated;
grant execute on function public.sk_fy_save(text,text,date,date)                        to anon, authenticated;
grant execute on function public.sk_fy_delete(text,text,date)                           to anon, authenticated;
grant execute on function public.sk_users_list(text,text)                               to anon, authenticated;
grant execute on function public.sk_user_save(text,text,text,text,text,text,text[])     to anon, authenticated;
grant execute on function public.sk_user_delete(text,text,text)                         to anon, authenticated;
grant execute on function public.sk_change_pw(text,text,text)                           to anon, authenticated;

notify pgrst, 'reload schema';
-- ✅ Ho gaya. Ab "Success. No rows returned" aana chahiye.


-- ######################## PART 2 — PORTAL UPDATE (Edit + Block) ########################
-- =====================================================================
--  SK ENTERPRISES — Update 2: User EDIT + BLOCK / UNBLOCK
--  Supabase > SQL Editor > New query > paste > RUN   (dobara chalana safe)
-- =====================================================================
alter table public.sk_users add column if not exists blocked boolean not null default false;

-- admin check: blocked admin bhi kuch nahi kar sakta
create or replace function public._sk_admin(p_u text, p_p text)
returns public.sk_users language plpgsql stable security definer set search_path=public as $$
declare r public.sk_users;
begin
  r := public._sk_auth(p_u,p_p);
  if r.id is null then raise exception 'BAD_LOGIN'; end if;
  if r.blocked then raise exception 'BLOCKED'; end if;
  if r.role not in ('superadmin','admin') then raise exception 'NOT_ADMIN'; end if;
  return r;
end $$;
revoke all on function public._sk_admin(text,text) from public, anon, authenticated;

-- login: blocked user ko mana
create or replace function public.sk_login(p_u text, p_p text)
returns json language plpgsql security definer set search_path=public as $$
declare r public.sk_users;
begin
  r := public._sk_auth(p_u,p_p);
  if r.id is null then raise exception 'BAD_LOGIN'; end if;
  if r.blocked then raise exception 'BLOCKED'; end if;
  return json_build_object('id',r.id,'name',r.name,'role',r.role,'mods',r.mods);
end $$;

-- list me blocked bhi
create or replace function public.sk_users_list(p_u text, p_p text)
returns json language plpgsql security definer set search_path=public as $$
begin
  perform public._sk_admin(p_u,p_p);
  return (select coalesce(json_agg(json_build_object('id',id,'name',name,'role',role,'mods',mods,'blocked',blocked) order by created_at),'[]'::json)
          from public.sk_users);
end $$;

-- EDIT: naam / User ID / password (khali = wahi) / role / access
create or replace function public.sk_user_update(p_u text, p_p text, p_old text, p_id text, p_name text, p_role text, p_pw text, p_mods text[])
returns json language plpgsql security definer set search_path=public as $$
declare me public.sk_users; old public.sk_users; tid text := lower(trim(p_id));
begin
  me := public._sk_admin(p_u,p_p);
  select * into old from public.sk_users where id=lower(trim(p_old));
  if old.id is null then raise exception 'NO_USER'; end if;
  if old.role='superadmin' and me.role<>'superadmin' then raise exception 'SUPERADMIN_LOCKED'; end if;
  if tid='' or tid ~ '\s' then raise exception 'BAD_ID'; end if;
  if tid<>old.id and exists(select 1 from public.sk_users where id=tid) then raise exception 'ID_TAKEN'; end if;
  if old.role<>'superadmin' and p_role not in ('admin','user') then raise exception 'BAD_ROLE'; end if;
  update public.sk_users set
    id   = tid,
    name = upper(trim(coalesce(nullif(p_name,''),old.name))),
    role = case when old.role='superadmin' then 'superadmin' else p_role end,
    mods = case when old.role='superadmin' then old.mods else coalesce(p_mods,'{}') end,
    pw   = case when coalesce(p_pw,'')='' then old.pw else p_pw end
  where id=old.id;
  return public.sk_users_list(case when lower(p_u)=old.id then tid else p_u end,
                              case when lower(p_u)=old.id and coalesce(p_pw,'')<>'' then p_pw else p_p end);
end $$;

-- BLOCK / UNBLOCK
create or replace function public.sk_user_block(p_u text, p_p text, p_id text, p_block boolean)
returns json language plpgsql security definer set search_path=public as $$
declare me public.sk_users;
begin
  me := public._sk_admin(p_u,p_p);
  if lower(p_id)=me.id then raise exception 'SELF_BLOCK'; end if;
  if exists(select 1 from public.sk_users where id=lower(p_id) and role='superadmin') then raise exception 'SUPERADMIN_LOCKED'; end if;
  update public.sk_users set blocked=coalesce(p_block,false) where id=lower(p_id);
  return public.sk_users_list(p_u,p_p);
end $$;

grant execute on function public.sk_login(text,text)                                         to anon, authenticated;
grant execute on function public.sk_users_list(text,text)                                     to anon, authenticated;
grant execute on function public.sk_user_update(text,text,text,text,text,text,text,text[])    to anon, authenticated;
grant execute on function public.sk_user_block(text,text,text,boolean)                        to anon, authenticated;

notify pgrst, 'reload schema';


-- ######################## PART 3 — APPS (Cutting + Loom + Warehouse + Print) ########################
-- =====================================================================
-- SK ENTERPRISES — Cutting + Loom + Warehouse backend (naya project)
-- Project: (client ka apna Supabase project)
-- Designed & Developed by: Sharad Kumar
--
-- Kaise chalana hai: Supabase → SQL Editor → ye poori file paste → Run.
-- Dobara chalane par bhi kuch nahi tootta (sab "if not exists" / "or replace").
--
-- LOGIN: teeno apps ab SK Portal ke users (sk_users) se hi chalti hain.
-- Portal me user banao/block karo — wahi Cutting, Loom, Warehouse me lagu hota hai.
-- Apps portal ka password-hash bhejti hain (p), user ID ya naam (u).
-- =====================================================================

-- ---------------- COMMON LOGIN CHECK ----------------
create or replace function public._sk_app_auth(p_u text, p_p text)
returns public.sk_users language plpgsql stable security definer set search_path to 'public' as $$
#variable_conflict use_column
declare r public.sk_users;
begin
  select * into r from public.sk_users
   where pw = p_p and (id = lower(trim(p_u)) or upper(name) = upper(trim(p_u)))
   order by (id = lower(trim(p_u))) desc limit 1;
  if r.id is null then raise exception 'unauthorized'; end if;
  if r.blocked then raise exception 'blocked'; end if;
  return r;
end $$;

create or replace function public._sk_app_admin(p_u text, p_p text)
returns public.sk_users language plpgsql stable security definer set search_path to 'public' as $$
#variable_conflict use_column
declare r public.sk_users;
begin
  r := public._sk_app_auth(p_u, p_p);
  if r.role not in ('superadmin','admin') then raise exception 'NOT_ADMIN'; end if;
  return r;
end $$;

create or replace function public._sk_ts(t timestamptz) returns text
language sql immutable set search_path to 'public' as $$
  select to_char(t at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"');
$$;

create or replace function public._sk_db_size()
returns json language sql stable security definer set search_path to 'public' as $$
  select json_build_object(
    'total', (select pg_database_size(current_database())),
    'pretty', pg_size_pretty(pg_database_size(current_database())),
    'tables', coalesce((select json_agg(json_build_object('name', c.relname, 'bytes', pg_total_relation_size(c.oid))
                          order by pg_total_relation_size(c.oid) desc)
                        from pg_class c join pg_namespace n on n.oid = c.relnamespace
                        where n.nspname = 'public' and c.relkind = 'r'), '[]'::json));
$$;


-- =====================================================================
-- CUTTING  (comsyn_*)
-- =====================================================================
create table if not exists public.comsyn_state (
  k text primary key,
  v text,
  updated_at timestamptz not null default now(),
  updated_by text
);
create table if not exists public.comsyn_records (
  id text primary key,
  data jsonb,
  deleted boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by text
);
create index if not exists comsyn_records_upd on public.comsyn_records(updated_at);
create table if not exists public.comsyn_audit (
  id bigserial primary key, at timestamptz not null default now(),
  username text, action text, panel text, ref text, detail text
);
create table if not exists public.comsyn_errors (
  id bigserial primary key, at timestamptz not null default now(),
  username text, msg text, src text, stack text, page text, dev text, ua text
);
create table if not exists public.comsyn_sessions (
  sid text primary key, username text, device text, agent text, location text,
  first_seen timestamptz not null default now(), last_seen timestamptz not null default now(),
  blocked boolean not null default false
);
create table if not exists public.comsyn_settings (k text primary key, v jsonb);
alter table public.comsyn_state    enable row level security;
alter table public.comsyn_records  enable row level security;
alter table public.comsyn_audit    enable row level security;
alter table public.comsyn_errors   enable row level security;
alter table public.comsyn_sessions enable row level security;
alter table public.comsyn_settings enable row level security;

-- ---- state (config, orders, batches ... ek-ek key) ----
create or replace function public.comsyn_get_state(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return (select coalesce(json_agg(json_build_object('k', k, 'v', v)), '[]'::json) from public.comsyn_state);
end $$;

create or replace function public.comsyn_set_state(u text, p text, kk text, vv text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users;
begin
  me := public._sk_app_auth(u, p);
  insert into public.comsyn_state(k, v, updated_at, updated_by) values (kk, vv, clock_timestamp(), me.id)
  on conflict (k) do update set v = excluded.v, updated_at = excluded.updated_at, updated_by = excluded.updated_by;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_state_ver(u text, p text)
returns text language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return (select md5(coalesce(max(updated_at)::text, '0') || ':' || count(*)) from public.comsyn_state);
end $$;

-- ---- records (production entries) — delta sync ----
create or replace function public.comsyn_rec_ver(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return (select json_build_object('n', count(*), 'mx', public._sk_ts(max(updated_at))) from public.comsyn_records);
end $$;

create or replace function public.comsyn_rec_since(u text, p text, since text default null, lim int default 500)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_auth(u, p);
  return (select coalesce(json_agg(json_build_object('id', id, 'data', data, 'deleted', deleted,
                                                     'updated_at', public._sk_ts(updated_at)) order by updated_at), '[]'::json)
          from (select * from public.comsyn_records
                where since is null or since = '' or updated_at > since::timestamptz
                order by updated_at limit greatest(1, least(coalesce(lim, 500), 2000))) x);
end $$;

create or replace function public.comsyn_rec_upsert(u text, p text, recs jsonb)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; el jsonb; ts timestamptz; prev timestamptz; n int := 0;
begin
  me := public._sk_app_auth(u, p);
  select max(updated_at) into prev from public.comsyn_records;
  for el in select * from jsonb_array_elements(coalesce(recs, '[]'::jsonb)) loop
    if coalesce(el->>'id', '') = '' then continue; end if;
    ts := greatest(clock_timestamp(), coalesce(prev, '-infinity'::timestamptz) + interval '1 microsecond');
    prev := ts;
    insert into public.comsyn_records(id, data, deleted, updated_at, updated_by)
    values (el->>'id', el, false, ts, me.id)
    on conflict (id) do update set data = excluded.data, deleted = false,
      updated_at = excluded.updated_at, updated_by = excluded.updated_by;
    n := n + 1;
  end loop;
  return json_build_object('ok', true, 'n', n);
end $$;

create or replace function public.comsyn_rec_delete(u text, p text, ids jsonb)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; i text; ts timestamptz; prev timestamptz; n int := 0;
begin
  me := public._sk_app_auth(u, p);
  select max(updated_at) into prev from public.comsyn_records;
  for i in select jsonb_array_elements_text(coalesce(ids, '[]'::jsonb)) loop
    ts := greatest(clock_timestamp(), coalesce(prev, '-infinity'::timestamptz) + interval '1 microsecond');
    prev := ts;
    insert into public.comsyn_records(id, data, deleted, updated_at, updated_by)
    values (i, null, true, ts, me.id)
    on conflict (id) do update set data = null, deleted = true,
      updated_at = excluded.updated_at, updated_by = excluded.updated_by;
    n := n + 1;
  end loop;
  return json_build_object('ok', true, 'n', n);
end $$;

-- ---- login / rights refresh / heartbeat ----
create or replace function public.comsyn_login(u text, p text, d text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users;
begin
  me := public._sk_app_auth(u, p);
  return json_build_object('username', me.name, 'role', case when me.role in ('superadmin','admin') then 'admin' else 'user' end,
    'can_edit', true, 'can_delete', true, 'tab_rights', null, 'rights_until', '', 'expired', false);
end $$;

create or replace function public.comsyn_heartbeat(u text, p text, s text default null, d text default null,
                                                   agent text default null, loc text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users; b boolean;
begin
  begin me := public._sk_app_auth(u, p);
  exception when others then
    if sqlerrm = 'blocked' then return json_build_object('error', 'blocked'); end if;
    return json_build_object('error', 'unauthorized');
  end;
  if coalesce(s, '') = '' then return json_build_object('ok', true); end if;
  insert into public.comsyn_sessions(sid, username, device, agent, location)
  values (s, me.name, case when agent ~* 'mobile|android|iphone' then 'MOBILE' else 'DESKTOP' end, agent, nullif(loc, ''))
  on conflict (sid) do update set last_seen = now(), username = excluded.username,
    location = coalesce(excluded.location, public.comsyn_sessions.location)
  returning blocked into b;
  if b then return json_build_object('error', 'blocked_session'); end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_sessions_list(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  return (select coalesce(json_agg(json_build_object('sid', sid, 'username', username, 'device', device, 'agent', agent,
            'location', location, 'first_seen', first_seen, 'last_seen', last_seen, 'blocked', blocked) order by last_seen desc), '[]'::json)
          from (select * from public.comsyn_sessions order by last_seen desc limit 300) x);
end $$;

create or replace function public.comsyn_session_block(u text, p text, s text, b boolean)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  update public.comsyn_sessions set blocked = coalesce(b, false) where sid = s;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_login_hist_list(u text, p text)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  return (select coalesce(json_agg(json_build_object('username', username, 'device', device, 'location', location,
            'first_seen', first_seen) order by first_seen desc), '[]'::json)
          from (select * from public.comsyn_sessions order by first_seen desc limit 300) x);
end $$;

-- ---- audit trail ----
create or replace function public.comsyn_audit_add(u text, p text, rows jsonb)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare me public.sk_users;
begin
  me := public._sk_app_auth(u, p);
  insert into public.comsyn_audit(username, action, panel, ref, detail)
  select me.name, left(x->>'a', 40), left(x->>'pn', 60), left(x->>'rf', 80), left(x->>'dt', 300)
  from jsonb_array_elements(coalesce(rows, '[]'::jsonb)) x;
  return json_build_object('ok', true);
end $$;

create or replace function public.comsyn_audit_list(u text, p text, lim int default 400)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  perform public._sk_app_admin(u, p);
  return (select coalesce(json_agg(json_build_object('at', at, 'username', username, 'action', action, 'panel', panel,
            'ref', ref, 'detail', detail) order by at desc), '[]'::json)
          from (select * from public.comsyn_audit order by at desc limit least(coalesce(lim, 400), 2000)) x);
end $$;

-- ---- error log ----
create or replace function public.comsyn_err_log(u text default null, msg text default null, src text default null,
                                                 stack text default null, page text default null,
                                                 dev text default null, ua text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
begin
  if (select count(*) from public.comsyn_errors where at > now() - interval '1 minute') > 60 then
    return json_build_object('ok', false);
  end if;
  insert into public.comsyn_errors(username, msg, src, stack, page, dev, ua)
  values (left(u, 80), left(msg, 400), left(src, 260), left(stack, 1500), left(page, 120), left(dev, 80), left(ua, 200));
  delete from public.comsyn_errors where at < now() - interval '60 days';
  return json_build_object('ok', true);
end $$;
