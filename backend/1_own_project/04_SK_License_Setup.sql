-- SK ENTERPRISES — License Control (central license server)
-- Supabase (sk_enterprises) → SQL Editor → paste → Run. Dobara chalana safe hai.
-- License web address (domain) se pehchana jaata hai: jis address par system khula, wahi license.

create table if not exists public.sk_license (
  id          bigserial primary key,
  company     text not null,
  domain      text not null unique,                 -- jaise: abc-erp.vercel.app (chhote akshar)
  modules     text[] not null default '{loom,warehouse,cutting}',
  users_limit int  not null default 10,
  valid_till  date,                                 -- null = kabhi khatam nahi (sirf Owner)
  status      text not null default 'active',       -- active / stopped
  kind        text not null default 'client',       -- owner / client / demo
  lic_key     text not null unique default ('SK-'||upper(substr(md5(random()::text||clock_timestamp()::text),1,4))||'-'||upper(substr(md5(clock_timestamp()::text||random()::text),1,4))),
  contact     text,
  demo_user   text,
  demo_pass   text,
  note        text,
  last_seen   timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
-- Client ka apna database (Supabase URL + anon/public key)
alter table public.sk_license add column if not exists data_url text;
alter table public.sk_license add column if not exists data_key text;
alter table public.sk_license enable row level security;
revoke all on public.sk_license from anon, authenticated;

-- Aapka apna system: Owner license (kabhi lock nahi hota)
insert into public.sk_license(company, domain, modules, users_limit, valid_till, status, kind, contact)
values ('SK ENTERPRISES', 'sk-enterprises-gold.vercel.app', '{loom,warehouse,cutting}', 1000, null, 'active', 'owner', 'Sharad Kumar')
on conflict (domain) do nothing;

-- ---------- helper: sirf Superadmin ----------
create or replace function public._sk_lic_admin(p_u text, p_p text)
returns public.sk_users language plpgsql stable security definer set search_path to 'public' as $$
declare r public.sk_users;
begin
  r := public._sk_admin(p_u, p_p);
  if r.role <> 'superadmin' then raise exception 'NOT_SUPERADMIN'; end if;
  return r;
end $$;
revoke all on function public._sk_lic_admin(text, text) from public, anon, authenticated;

create or replace function public._sk_lic_json(r public.sk_license)
returns json language sql stable set search_path to 'public' as $$
  select json_build_object(
    'id', r.id, 'company', r.company, 'domain', r.domain, 'modules', r.modules, 'users_limit', r.users_limit,
    'valid_till', r.valid_till, 'status', r.status, 'kind', r.kind, 'lic_key', r.lic_key, 'contact', r.contact,
    'demo_user', r.demo_user, 'demo_pass', r.demo_pass, 'note', r.note, 'last_seen', r.last_seen,
    'data_url', r.data_url, 'data_key', r.data_key,
    'days_left', case when r.valid_till is null then null else (r.valid_till - current_date) end,
    'state', case when r.kind = 'owner' then 'owner'
                  when r.status = 'stopped' then 'stopped'
                  when r.valid_till is not null and r.valid_till < current_date then 'expired'
                  when r.kind = 'demo' then 'demo'
                  when r.valid_till is not null and r.valid_till - current_date <= 7 then 'expiring'
                  else 'active' end);
$$;
revoke all on function public._sk_lic_json(public.sk_license) from public, anon, authenticated;

-- ---------- CHECK: har client ka system yahi poochta hai (login se pehle bhi) ----------
create or replace function public.sk_license_check(p_domain text)
returns json language plpgsql security definer set search_path to 'public' as $$
declare r public.sk_license; d text := lower(btrim(coalesce(p_domain, '')));
begin
  select * into r from public.sk_license where domain = d;
  if r.id is null then return json_build_object('state', 'unknown', 'domain', d); end if;
  update public.sk_license set last_seen = now() where id = r.id;
  return json_build_object(
    'state',  (public._sk_lic_json(r)->>'state'),
    'kind', r.kind, 'company', r.company, 'modules', r.modules, 'users_limit', r.users_limit,
    'valid_till', r.valid_till, 'days_left', case when r.valid_till is null then null else (r.valid_till - current_date) end,
    'contact', coalesce(r.contact, 'Sharad Kumar'),
    'data_url', case when r.kind = 'owner' then null else r.data_url end,
    'data_key', case when r.kind = 'owner' then null else r.data_key end);
end $$;

-- ---------- ADMIN: list / save / status / extend / delete ----------
create or replace function public.sk_license_list(p_u text, p_p text)
returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public._sk_lic_admin(p_u, p_p);
  return (select coalesce(json_agg(public._sk_lic_json(x) order by (x.kind = 'owner') desc, x.kind = 'demo', x.company), '[]'::json) from public.sk_license x);
end $$;

create or replace function public.sk_license_save(p_u text, p_p text, p jsonb)
returns json language plpgsql security definer set search_path to 'public' as $$
declare rid bigint := nullif(p->>'id', '')::bigint; old public.sk_license; d text := lower(btrim(coalesce(p->>'domain', '')));
        k text := coalesce(nullif(p->>'kind', ''), 'client'); m text[];
        du text := nullif(regexp_replace(lower(btrim(coalesce(p->>'data_url', ''))), '/+$', ''), ''); dk text := nullif(btrim(coalesce(p->>'data_key', '')), '');
begin
  perform public._sk_lic_admin(p_u, p_p);
  d := regexp_replace(regexp_replace(d, '^https?://', ''), '/.*$', '');
  if btrim(coalesce(p->>'company', '')) = '' then raise exception 'COMPANY_REQUIRED'; end if;
  if d = '' then raise exception 'DOMAIN_REQUIRED'; end if;
  if k not in ('client', 'demo') then k := 'client'; end if;
  select coalesce(array_agg(x), '{}') into m from jsonb_array_elements_text(coalesce(p->'modules', '[]'::jsonb)) x where x in ('loom', 'warehouse', 'cutting');
  if array_length(m, 1) is null then raise exception 'MODULE_REQUIRED'; end if;
  if exists (select 1 from public.sk_license where domain = d and (rid is null or id <> rid)) then raise exception 'DOMAIN_IN_USE'; end if;
  if du is not null and du !~ '^https://[a-z0-9-]+\.supabase\.co$' then raise exception 'BAD_DATA_URL'; end if;
  if (du is null) <> (dk is null) then raise exception 'DATA_BOTH'; end if;
  if rid is null then
    insert into public.sk_license(company, domain, modules, users_limit, valid_till, status, kind, contact, demo_user, demo_pass, note, data_url, data_key)
    values (btrim(p->>'company'), d, m, greatest(1, coalesce((p->>'users_limit')::int, 10)), nullif(p->>'valid_till', '')::date,
            'active', k, nullif(p->>'contact', ''), nullif(p->>'demo_user', ''), nullif(p->>'demo_pass', ''), nullif(p->>'note', ''), du, dk);
  else
    select * into old from public.sk_license where id = rid;
    if old.id is null then raise exception 'NOT_FOUND'; end if;
    if old.kind = 'owner' then
      update public.sk_license set company = btrim(p->>'company'), domain = d, contact = nullif(p->>'contact', ''), note = nullif(p->>'note', ''), updated_at = now() where id = rid;
    else
      update public.sk_license set company = btrim(p->>'company'), domain = d, modules = m,
        users_limit = greatest(1, coalesce((p->>'users_limit')::int, old.users_limit)),
        valid_till = nullif(p->>'valid_till', '')::date, kind = k, contact = nullif(p->>'contact', ''),
        demo_user = nullif(p->>'demo_user', ''), demo_pass = nullif(p->>'demo_pass', ''), note = nullif(p->>'note', ''),
        data_url = du, data_key = dk, updated_at = now()
      where id = rid;
    end if;
  end if;
  return public.sk_license_list(p_u, p_p);
end $$;

create or replace function public.sk_license_status(p_u text, p_p text, p_id bigint, p_status text)
returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public._sk_lic_admin(p_u, p_p);
  if p_status not in ('active', 'stopped') then raise exception 'BAD_STATUS'; end if;
  update public.sk_license set status = p_status, updated_at = now() where id = p_id and kind <> 'owner';
  return public.sk_license_list(p_u, p_p);
end $$;

create or replace function public.sk_license_extend(p_u text, p_p text, p_id bigint, p_days int)
returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public._sk_lic_admin(p_u, p_p);
  update public.sk_license
     set valid_till = greatest(coalesce(valid_till, current_date), current_date - 1) + greatest(1, p_days),
         status = 'active', updated_at = now()
   where id = p_id and kind <> 'owner';
  return public.sk_license_list(p_u, p_p);
end $$;

create or replace function public.sk_license_delete(p_u text, p_p text, p_id bigint)
returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public._sk_lic_admin(p_u, p_p);
  delete from public.sk_license where id = p_id and kind <> 'owner';
  return public.sk_license_list(p_u, p_p);
end $$;

grant execute on function public.sk_license_check(text)                            to anon, authenticated;
grant execute on function public.sk_license_list(text, text)                       to anon, authenticated;
grant execute on function public.sk_license_save(text, text, jsonb)                to anon, authenticated;
grant execute on function public.sk_license_status(text, text, bigint, text)       to anon, authenticated;
grant execute on function public.sk_license_extend(text, text, bigint, int)        to anon, authenticated;
grant execute on function public.sk_license_delete(text, text, bigint)             to anon, authenticated;
