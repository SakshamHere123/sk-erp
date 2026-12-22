-- =====================================================================================
--  SK ERP v2 — 01 CORE: companies, users, permissions (Part B)
--  One shared database for every client company. Every row carries company_id and is
--  locked by Row Level Security. People sign in with Supabase Auth (Company code + User ID
--  + password); nothing secret is stored on devices.
--
--  Run in: Supabase → SQL Editor (or via the Supabase connector). Safe to run again.
--  Needs:  Authentication → Providers → Email: ON, "Confirm email": OFF,
--          minimum password length 8 (Authentication → Policies / Passwords).
-- =====================================================================================

create extension if not exists pgcrypto;

-- internal helpers live here: usable by the database rules, NOT callable through the web API
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated, service_role;

-- ---------------------------------------------------------------- companies (tenants)
create table if not exists public.companies (
  id           uuid primary key default gen_random_uuid(),
  code         text not null unique check (code ~ '^[a-z0-9][a-z0-9-]{1,30}$'),   -- typed at login, e.g. "skent"
  name         text not null,
  modules      text[] not null default '{loom,warehouse,cutting}',
  users_limit  int  not null default 10 check (users_limit > 0),
  valid_till   date,                                    -- null = no end date
  status       text not null default 'active' check (status in ('active','stopped')),
  kind         text not null default 'client' check (kind in ('owner','client','demo')),
  settings     jsonb not null default '{}'::jsonb,      -- branding: display name, unit, logo (Part F)
  created_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------- people
create table if not exists public.profiles (
  id                uuid primary key references auth.users(id) on delete cascade,
  company_id        uuid not null references public.companies(id) on delete cascade,
  login_id          text not null check (login_id ~ '^[a-z0-9][a-z0-9._-]{1,31}$'),
  name              text not null check (length(btrim(name)) between 1 and 80),
  role              text not null default 'user' check (role in ('owner','admin','user')),
  blocked           boolean not null default false,
  location_consent  boolean not null default false,     -- B11: no tracking unless the person agreed
  created_at        timestamptz not null default now(),
  created_by        uuid,
  last_seen         timestamptz,
  last_module       text,
  unique (company_id, login_id)
);
create index if not exists profiles_company on public.profiles(company_id);

-- ---------------------------------------------------------------- what each person may do
--  B4: a new user has NO rows here = no access. Owners and admins do not need rows.
create table if not exists public.user_rights (
  user_id     uuid not null references public.profiles(id) on delete cascade,
  module      text not null check (module in ('loom','warehouse','cutting')),
  tabs        text[] not null default '{}',             -- empty = every tab of the module
  can_edit    boolean not null default false,
  can_delete  boolean not null default false,
  primary key (user_id, module)
);

alter table public.companies   enable row level security;
alter table public.profiles    enable row level security;
alter table public.user_rights enable row level security;
revoke all on public.companies, public.profiles, public.user_rights from anon;

-- =====================================================================================
--  Helpers. All server-side checks go through these — never trust the browser.
-- =====================================================================================

-- the signed-in person (null when signed out, blocked, or the company is stopped/expired)
create or replace function private.sk_me()
returns public.profiles language sql stable security definer set search_path = public as $$
  select p.* from public.profiles p
  join public.companies c on c.id = p.company_id
  where p.id = auth.uid()
    and not p.blocked
    and c.status = 'active'
    and (c.valid_till is null or c.valid_till >= current_date)
$$;

create or replace function private.sk_company_id()
returns uuid language sql stable security definer set search_path = public as $$
  select (private.sk_me()).company_id
$$;

create or replace function private.sk_is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((private.sk_me()).role in ('owner','admin'), false)
$$;

-- B3: may the signed-in person do this?  action: 'view' | 'edit' | 'delete'
create or replace function private.sk_can(p_module text, p_action text default 'view')
returns boolean language plpgsql stable security definer set search_path = public as $$
declare me public.profiles; r public.user_rights; mods text[];
begin
  me := private.sk_me();
  if me.id is null then return false; end if;
  select modules into mods from public.companies where id = me.company_id;
  if not (p_module = any(mods)) then return false; end if;          -- module not in the company's plan
  if me.role in ('owner','admin') then return true; end if;
  select * into r from public.user_rights where user_id = me.id and module = p_module;
  if r.user_id is null then return false; end if;
  return case p_action
           when 'view'   then true
           when 'edit'   then r.can_edit
           when 'delete' then r.can_delete
           else false end;
end $$;

-- raise a clear error instead of returning false (used at the top of write functions)
create or replace function private.sk_need(p_module text, p_action text default 'view')
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare me public.profiles;
begin
  me := private.sk_me();
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  if not private.sk_can(p_module, p_action) then
    raise exception 'NO_PERMISSION: % %', p_module, p_action using errcode = '42501';
  end if;
  return me;
end $$;

revoke all on function private.sk_me(), private.sk_company_id(), private.sk_is_admin(),
  private.sk_can(text,text), private.sk_need(text,text) from public, anon;
grant execute on function private.sk_me(), private.sk_company_id(), private.sk_is_admin(),
  private.sk_can(text,text), private.sk_need(text,text) to authenticated;

-- =====================================================================================
--  Row Level Security: people only ever see their own company
-- =====================================================================================
drop policy if exists companies_own on public.companies;
create policy companies_own on public.companies for select to authenticated
  using (id = private.sk_company_id());

drop policy if exists profiles_same_company on public.profiles;
create policy profiles_same_company on public.profiles for select to authenticated
  using (company_id = private.sk_company_id());

drop policy if exists rights_self_or_admin on public.user_rights;
create policy rights_self_or_admin on public.user_rights for select to authenticated
  using (user_id = auth.uid()
         or (private.sk_is_admin() and exists (select 1 from public.profiles p
                                              where p.id = user_rights.user_id and p.company_id = private.sk_company_id())));
-- no insert/update/delete policies: all changes go through the functions below or the admin Edge Function
grant select on public.companies, public.profiles, public.user_rights to authenticated;

-- =====================================================================================
--  Login helper: turns "company code + user id" into the hidden sign-in email.
--  Callable before sign-in, but reveals nothing except whether the format is valid.
-- =====================================================================================
create or replace function public.sk_login_email(p_company text, p_login text)
returns text language sql immutable set search_path = '' as $$
  select lower(btrim(p_login)) || '.' || lower(btrim(p_company)) || '@users.skerp.app'
$$;
grant execute on function public.sk_login_email(text,text) to anon, authenticated;

-- =====================================================================================
--  Session: everything the portal needs right after sign-in
-- =====================================================================================
create or replace function public.sk_session(p_module text default null)
returns json language plpgsql security definer set search_path = public as $$
declare me public.profiles; c public.companies; raw public.profiles;
begin
  select * into raw from public.profiles where id = auth.uid();
  if raw.id is null then raise exception 'NO_PROFILE' using errcode = '28000'; end if;
  if raw.blocked then raise exception 'BLOCKED' using errcode = '28000'; end if;
  select * into c from public.companies where id = raw.company_id;
  if c.status <> 'active' then raise exception 'COMPANY_STOPPED' using errcode = '28000'; end if;
  if c.valid_till is not null and c.valid_till < current_date then raise exception 'LICENCE_EXPIRED' using errcode = '28000'; end if;
  me := raw;
  update public.profiles set last_seen = now(), last_module = coalesce(p_module, last_module) where id = me.id;
  return json_build_object(
    'user', json_build_object('id', me.id, 'login', me.login_id, 'name', me.name, 'role', me.role,
                              'location_consent', me.location_consent),
    'company', json_build_object('id', c.id, 'code', c.code, 'name', c.name, 'modules', c.modules,
                                 'kind', c.kind, 'valid_till', c.valid_till,
                                 'days_left', case when c.valid_till is null then null else c.valid_till - current_date end,
                                 'settings', c.settings),
    'rights', coalesce((select json_object_agg(r.module, json_build_object('tabs', r.tabs, 'edit', r.can_edit, 'delete', r.can_delete))
                        from public.user_rights r where r.user_id = me.id), '{}'::json));
end $$;
revoke all on function public.sk_session(text) from public, anon;
grant execute on function public.sk_session(text) to authenticated;

-- =====================================================================================
--  User management (admins). Creating users, resetting passwords and deleting users need
--  the Auth admin API, so those run in the Edge Function "admin-users". Everything else is here.
-- =====================================================================================

-- may "me" manage "target"?  Owners manage everyone; admins manage only plain users (B5).
create or replace function private._sk_can_manage(me public.profiles, t public.profiles)
returns boolean language sql immutable set search_path = public as $$
  select me.id is not null and t.id is not null
     and me.company_id = t.company_id
     and me.id <> t.id
     and t.role <> 'owner'
     and (me.role = 'owner' or (me.role = 'admin' and t.role = 'user'))
$$;
revoke all on function private._sk_can_manage(public.profiles, public.profiles) from public, anon, authenticated;
grant execute on function private._sk_can_manage(public.profiles, public.profiles) to service_role;

create or replace function public.sk_users_list()
returns json language plpgsql security definer set search_path = public as $$
declare me public.profiles;
begin
  me := private.sk_me();
  if me.id is null or me.role not in ('owner','admin') then raise exception 'NOT_ADMIN' using errcode = '42501'; end if;
  return coalesce((
    select json_agg(json_build_object(
      'id', p.id, 'login', p.login_id, 'name', p.name, 'role', p.role, 'blocked', p.blocked,
      'last_seen', p.last_seen, 'last_module', p.last_module, 'created_at', p.created_at,
      'can_manage', private._sk_can_manage(me, p),
      'rights', coalesce((select json_object_agg(r.module, json_build_object('tabs', r.tabs, 'edit', r.can_edit, 'delete', r.can_delete))
                          from public.user_rights r where r.user_id = p.id), '{}'::json))
      order by (p.role = 'owner') desc, (p.role = 'admin') desc, p.name)
    from public.profiles p where p.company_id = me.company_id), '[]'::json);
end $$;

-- change name / role / rights of a person.  p_rights = {"loom":{"tabs":[],"edit":true,"delete":false}, ...}
create or replace function public.sk_user_update(p_id uuid, p_name text default null, p_role text default null, p_rights jsonb default null)
returns json language plpgsql security definer set search_path = public as $$
declare me public.profiles; t public.profiles; m text; v jsonb; mods text[];
begin
  me := private.sk_me();
  select * into t from public.profiles where id = p_id;
  if not private._sk_can_manage(me, t) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if p_role is not null then
    if p_role not in ('admin','user') then raise exception 'BAD_ROLE'; end if;
    if p_role = 'admin' and me.role <> 'owner' then raise exception 'ONLY_OWNER_MAKES_ADMINS' using errcode = '42501'; end if;
  end if;
  update public.profiles set
    name = coalesce(nullif(btrim(p_name), ''), name),
    role = coalesce(p_role, role)
  where id = p_id;
  if p_rights is not null then
    select modules into mods from public.companies where id = me.company_id;
    delete from public.user_rights where user_id = p_id;
    for m, v in select * from jsonb_each(p_rights) loop
      if m = any(mods) and jsonb_typeof(v) = 'object' then
        insert into public.user_rights(user_id, module, tabs, can_edit, can_delete)
        values (p_id, m,
                coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(v->'tabs','[]'::jsonb)) x), '{}'),
                coalesce((v->>'edit')::boolean, false),
                coalesce((v->>'delete')::boolean, false));
      end if;
    end loop;
  end if;
  return public.sk_users_list();
end $$;

create or replace function public.sk_user_block(p_id uuid, p_block boolean)
returns json language plpgsql security definer set search_path = public as $$
declare me public.profiles; t public.profiles;
begin
  me := private.sk_me();
  select * into t from public.profiles where id = p_id;
  if not private._sk_can_manage(me, t) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  update public.profiles set blocked = coalesce(p_block, false) where id = p_id;
  return public.sk_users_list();
end $$;

-- the person agrees (or stops agreeing) to location tracking (B11)
create or replace function public.sk_set_location_consent(p_ok boolean)
returns json language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  update public.profiles set location_consent = coalesce(p_ok, false) where id = auth.uid();
  return json_build_object('ok', true, 'location_consent', coalesce(p_ok, false));
end $$;

revoke all on function public.sk_users_list(), public.sk_user_update(uuid,text,text,jsonb),
  public.sk_user_block(uuid,boolean), public.sk_set_location_consent(boolean) from public, anon;
grant execute on function public.sk_users_list(), public.sk_user_update(uuid,text,text,jsonb),
  public.sk_user_block(uuid,boolean), public.sk_set_location_consent(boolean) to authenticated;

-- =====================================================================================
--  Used ONLY by the admin-users Edge Function (service role). Not callable from browsers.
-- =====================================================================================
create or replace function public.sk_admin_prepare_user(p_caller uuid, p_login text, p_name text, p_role text)
returns json language plpgsql security definer set search_path = public as $$
declare me public.profiles; c public.companies; n int; lid text := lower(btrim(p_login));
begin
  select * into me from public.profiles where id = p_caller and not blocked;
  if me.id is null or me.role not in ('owner','admin') then raise exception 'NOT_ADMIN'; end if;
  if coalesce(p_role,'user') not in ('admin','user') then raise exception 'BAD_ROLE'; end if;
  if p_role = 'admin' and me.role <> 'owner' then raise exception 'ONLY_OWNER_MAKES_ADMINS'; end if;
  if lid !~ '^[a-z0-9][a-z0-9._-]{1,31}$' then raise exception 'BAD_LOGIN_ID'; end if;
  if length(btrim(coalesce(p_name,''))) = 0 then raise exception 'NAME_REQUIRED'; end if;
  select * into c from public.companies where id = me.company_id;
  select count(*) into n from public.profiles where company_id = c.id;
  if n >= c.users_limit then raise exception 'USER_LIMIT_REACHED'; end if;
  if exists (select 1 from public.profiles where company_id = c.id and login_id = lid) then raise exception 'LOGIN_ID_TAKEN'; end if;
  return json_build_object('company_id', c.id, 'email', public.sk_login_email(c.code, lid), 'login', lid);
end $$;

create or replace function public.sk_admin_finish_user(p_caller uuid, p_user uuid, p_company uuid, p_login text, p_name text, p_role text)
returns json language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, company_id, login_id, name, role, created_by)
  values (p_user, p_company, lower(btrim(p_login)), btrim(p_name), coalesce(p_role,'user'), p_caller);
  return json_build_object('ok', true, 'id', p_user);
end $$;

-- may the caller reset the password of / delete this person?
create or replace function public.sk_admin_check_target(p_caller uuid, p_target uuid)
returns boolean language plpgsql security definer set search_path = public as $$
declare me public.profiles; t public.profiles;
begin
  select * into me from public.profiles where id = p_caller and not blocked;
  select * into t from public.profiles where id = p_target;
  return private._sk_can_manage(me, t);
end $$;

revoke all on function public.sk_admin_prepare_user(uuid,text,text,text), public.sk_admin_finish_user(uuid,uuid,uuid,text,text,text),
  public.sk_admin_check_target(uuid,uuid) from public, anon, authenticated;
grant execute on function public.sk_admin_prepare_user(uuid,text,text,text), public.sk_admin_finish_user(uuid,uuid,uuid,text,text,text),
  public.sk_admin_check_target(uuid,uuid) to service_role;

notify pgrst, 'reload schema';
