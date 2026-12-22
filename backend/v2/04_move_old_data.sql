-- =====================================================================================
--  SK ENTERPRISES ERP — v2 part 4: move the data of the OLD system (v1) into this NEW project
--  Run in the NEW project after 01, 02, 03. See docs/MOVE_LIVE_DATA.md for the full steps.
--
--  1. This file creates schema "legacy" (old table shapes) and the function private.sk_move_old_data.
--  2. tools/move_old_data.sh copies the old project's tables into legacy.* (read-only on the old project).
--  3. In the NEW project's SQL editor:   select private.sk_move_old_data('skent');
--     It puts everything under that company, removes secrets that the old system kept in shared data,
--     and the triggers of part 3 fill the orders / rolls / production / cutting tables.
--  Passwords are NOT moved (the old ones were app-made hashes): people get new sign-ins from the owner.
-- =====================================================================================
create schema if not exists legacy;
revoke all on schema legacy from public, anon, authenticated;

create table if not exists legacy.loom_state     (k text primary key, v jsonb, ver bigint, updated_at timestamptz);
create table if not exists legacy.wh_kv          (k text primary key, v text, ver bigint, deleted boolean, updated_at timestamptz);
create table if not exists legacy.comsyn_state   (k text primary key, v text, updated_at timestamptz);
create table if not exists legacy.comsyn_records (id text primary key, data jsonb, deleted boolean, updated_at timestamptz);
create table if not exists legacy.comsyn_audit   (id bigint primary key, at timestamptz, username text, action text, panel text, ref text, detail text);
create table if not exists legacy.sk_fy          (s date primary key, e date);
create table if not exists legacy.sk_users       (id text primary key, name text, role text, mods text[], blocked boolean, created_at timestamptz);
create table if not exists legacy.loom_conn      (k text primary key, payload jsonb, updated_at timestamptz);
do $$ declare t text; begin
  foreach t in array array['loom_state','wh_kv','comsyn_state','comsyn_records','comsyn_audit','sk_fy','sk_users','loom_conn'] loop
    execute format('alter table legacy.%I enable row level security', t);
    execute format('revoke all on legacy.%I from public, anon, authenticated', t);
  end loop; end $$;

create or replace function private.sk_move_old_data(p_company_code text, p_replace boolean default false) returns json
language plpgsql security definer set search_path = public as $$
declare cid uuid; n_loom int; n_wh int; n_cs int; n_cr int; n_au int; n_fy int; lv jsonb; lk text;
begin
  select id into cid from public.companies where code = lower(btrim(p_company_code));
  if cid is null then raise exception 'NO_SUCH_COMPANY: %', p_company_code; end if;
  if not p_replace and (exists (select 1 from public.loom_state where company_id = cid)
                        or exists (select 1 from public.wh_kv where company_id = cid)
                        or exists (select 1 from public.comsyn_records where company_id = cid)) then
    raise exception 'TARGET_HAS_DATA: company % already has data. Run with p_replace => true to replace it.', p_company_code;
  end if;
  if p_replace then
    delete from public.loom_state where company_id = cid;  delete from public.wh_kv where company_id = cid;
    delete from public.comsyn_state where company_id = cid; delete from public.comsyn_records where company_id = cid;
    delete from public.orders where company_id = cid; delete from public.rolls where company_id = cid;
    delete from public.loom_production where company_id = cid; delete from public.cutting_entries where company_id = cid;
  end if;

  -- Loom: one block per key; secrets of the Connect screen are removed (B8)
  for lk, lv in select l.k, l.v from legacy.loom_state l loop
    if jsonb_typeof(lv->'CONN') = 'object' then
      lv := jsonb_set(lv, '{CONN,token}', '""');
      if jsonb_typeof(lv->'CONN'->'db') = 'object' then lv := jsonb_set(lv, '{CONN,db,pass}', '""'); end if;
      if jsonb_typeof(lv->'CONN'->'api') = 'object' then lv := jsonb_set(lv, '{CONN,api,key}', '""'); end if;
    end if;
    insert into public.loom_state(company_id, k, v, ver) values (cid, lk, lv, 1);
  end loop;
  select count(*) into n_loom from public.loom_state where company_id = cid;

  -- Warehouse: same keys, new version numbers in the old order; AI keys and old connection settings removed
  insert into public.wh_kv(company_id, k, v, ver, deleted, updated_at)
  select cid, w.k,
         case when w.k = 'meta_v1' and w.v is not null and btrim(w.v) <> '' then
              (select (x - 'key' - 'gkey' - 'sbUrl' - 'sbKey' - 'prn')::text from (select w.v::jsonb as x) z)
              else w.v end,
         nextval('public.wh_kv_seq'), coalesce(w.deleted, false), coalesce(w.updated_at, now())
    from legacy.wh_kv w order by w.ver nulls first, w.k;
  get diagnostics n_wh = row_count;

  -- Cutting
  insert into public.comsyn_state(company_id, k, v, updated_at)
  select cid, k, v, coalesce(updated_at, now()) from legacy.comsyn_state;
  get diagnostics n_cs = row_count;
  insert into public.comsyn_records(company_id, id, data, deleted, updated_at)
  select cid, id, data, coalesce(deleted, false), coalesce(updated_at, now()) from legacy.comsyn_records order by updated_at nulls first;
  get diagnostics n_cr = row_count;
  insert into public.comsyn_audit(company_id, at, username, action, panel, ref, detail)
  select cid, coalesce(at, now()), username, action, panel, ref, detail from legacy.comsyn_audit order by id;
  get diagnostics n_au = row_count;

  -- financial years and the last live machine data (the agent gets a new secret token later)
  insert into public.fin_years(company_id, s, e) select cid, s, e from legacy.sk_fy where e > s on conflict do nothing;
  get diagnostics n_fy = row_count;
  insert into public.loom_conn(company_id, k, payload, updated_at)
  select cid, k, payload, coalesce(updated_at, now()) from legacy.loom_conn
  on conflict (company_id, k) do update set payload = excluded.payload;

  return json_build_object(
    'company', p_company_code,
    'moved', json_build_object('loom_blocks', n_loom, 'warehouse_keys', n_wh, 'cutting_settings', n_cs,
                               'cutting_entries', n_cr, 'cutting_audit', n_au, 'financial_years', n_fy),
    'tables_now', json_build_object(
       'orders', (select count(*) from public.orders where company_id = cid),
       'rolls', (select count(*) from public.rolls where company_id = cid),
       'rolls_in_stock', (select count(*) from public.rolls where company_id = cid and status = 'in_stock'),
       'loom_production', (select count(*) from public.loom_production where company_id = cid),
       'cutting_entries', (select count(*) from public.cutting_entries where company_id = cid),
       'next_roll_no', private.sk_roll_start(cid)::text),
    'sync_problems', (select count(*) from public.app_errors where company_id = cid and src = 'table sync'),
    'people_to_create', coalesce((select json_agg(json_build_object('user_id', u.id, 'name', u.name, 'role', u.role,
                                                                    'modules', u.mods, 'blocked', coalesce(u.blocked, false)) order by u.id)
                                    from legacy.sk_users u where lower(u.id) <> 'admin'), '[]'::json));
end $$;
revoke all on function private.sk_move_old_data(text, boolean) from public, anon, authenticated;

-- after a successful move and a check of the app, the copied old tables can be removed:
--   drop schema legacy cascade;
