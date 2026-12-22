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
