-- =====================================================================================
--  SK ENTERPRISES ERP — v2 part 3: proper tables (Part C)
--  Run after 01_core_auth.sql and 02_apps.sql. Safe to run again.
--
--  The three apps still save into their working stores (loom_state, wh_kv, comsyn_*).
--  Triggers here keep real tables in step on every save, so the data can be searched,
--  reported on, linked across departments and checked by the server:
--    orders           one shared Order Master (Loom planning entries, Warehouse orders, Cutting orders)
--    rolls            one row per roll number: made on a loom, received in Warehouse, cut in Cutting
--    loom_production  one row per production entry on a loom
--    cutting_entries  one row per Cutting entry
--  plus: one roll-number series per company (C5), roll and order lookups (C2/C3),
--  the Loom delete right checked by the server (B3 rest), and change_feed for live updates (C8).
-- =====================================================================================

-- ---------- small helpers ----------
create or replace function private.sk_num(t text) returns numeric
language plpgsql immutable set search_path = pg_catalog as $$
begin
  if t is null then return null; end if;
  t := regexp_replace(btrim(t), '[^0-9.\-]', '', 'g');
  if t !~ '^-?[0-9]+(\.[0-9]+)?$' and t !~ '^-?[0-9]*\.[0-9]+$' then return null; end if;
  return t::numeric;
exception when others then return null;
end $$;

create or replace function private.sk_day(t text) returns date
language plpgsql immutable set search_path = pg_catalog as $$
begin
  if t is null or btrim(t) = '' then return null; end if;
  if t ~ '^\d{4}-\d{2}-\d{2}' then return left(t, 10)::date; end if;
  if t ~ '^\d{1,2}[/-]\d{1,2}[/-]\d{4}$' then return to_date(replace(t, '-', '/'), 'DD/MM/YYYY'); end if;
  return null;
exception when others then return null;
end $$;

create or replace function private.sk_ms(t text) returns timestamptz
language plpgsql immutable set search_path = pg_catalog as $$
declare n numeric := private.sk_num(t);
begin
  if t is null or btrim(t) = '' then return null; end if;
  if t ~ '^\d{4}-\d{2}-\d{2}' then return t::timestamptz; end if;
  if n is not null and n > 1e11 then return to_timestamp(n / 1000.0); end if;
  return null;
exception when others then return null;
end $$;

revoke all on function private.sk_num(text), private.sk_day(text), private.sk_ms(text) from public, anon, authenticated;

-- ---------- tables ----------
create table if not exists public.orders (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  source text not null check (source in ('loom','warehouse','cutting')),
  src_ref text not null,
  order_no text, file_no text, sf_no text, party text,
  size_cm numeric, gsm numeric, colour text, fabric text, lam text, bag_size text,
  qty_mtr numeric, order_qty numeric, due date,
  status text not null default 'open',
  data jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, source, src_ref)
);
create index if not exists orders_file on public.orders(company_id, lower(file_no));
create index if not exists orders_no on public.orders(company_id, lower(order_no));

create table if not exists public.rolls (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null default 'woven' check (kind in ('woven','lam')),
  series text not null default '',             -- '' for woven rolls; the machine name for lamination rolls
  roll_no text not null,
  order_no text, file_no text, sf_no text,
  loom text, size_cm numeric, gsm numeric, colour text, fabric text, lam text, layers int,
  meter numeric, gross_kg numeric, core_kg numeric, net_kg numeric, actual_gsm numeric,
  made_at timestamptz, received_on date, issued boolean not null default false,
  cut_entry text, cut_at timestamptz,
  loom_ref text, wh_ref text,                  -- id of the roll inside Loom / Warehouse
  status text generated always as (case when cut_entry is not null then 'cut'
                                         when issued then 'issued'
                                         when wh_ref is not null then 'in_stock'
                                         else 'made' end) stored,
  updated_at timestamptz not null default now(),
  unique (company_id, kind, series, roll_no)
);

create table if not exists public.loom_production (
  company_id uuid not null references public.companies(id) on delete cascade,
  loom text not null, at_ms bigint not null,
  at timestamptz generated always as (to_timestamp(at_ms / 1000.0)) stored,
  order_name text, mtr numeric, qty numeric, layers int, by_user text, finished boolean not null default false,
  primary key (company_id, loom, at_ms)
);
create index if not exists loom_prod_at on public.loom_production(company_id, at_ms);

create table if not exists public.cutting_entries (
  company_id uuid not null references public.companies(id) on delete cascade,
  id text not null,
  entry_date date, status text,
  roll_no text, order_no text, file_no text, sf_no text, machine text, operator text, shift text,
  production_kg numeric, length_m numeric, wastage_kg numeric, wastage_pct numeric,
  started_at timestamptz, ended_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (company_id, id)
);
create index if not exists cut_roll on public.cutting_entries(company_id, roll_no);

create table if not exists public.roll_series (
  company_id uuid primary key references public.companies(id) on delete cascade,
  next_no bigint not null default 1000001
);
create table if not exists public.roll_reserved (
  company_id uuid not null references public.companies(id) on delete cascade,
  roll_no bigint not null, at timestamptz not null default now(), by_user uuid, module text,
  primary key (company_id, roll_no)
);

create table if not exists public.change_feed (                -- one row per company and area; live updates listen here
  company_id uuid not null references public.companies(id) on delete cascade,
  area text not null, ver bigint not null default 1, at timestamptz not null default now(), by_user uuid,
  primary key (company_id, area)
);

alter table public.orders enable row level security;
alter table public.rolls enable row level security;
alter table public.loom_production enable row level security;
alter table public.cutting_entries enable row level security;
alter table public.roll_series enable row level security;
alter table public.roll_reserved enable row level security;
alter table public.change_feed enable row level security;
revoke all on public.orders, public.rolls, public.loom_production, public.cutting_entries,
              public.roll_series, public.roll_reserved, public.change_feed from anon, authenticated;
-- read-only, own company only; writes go through triggers and functions
grant select on public.orders, public.rolls, public.loom_production, public.cutting_entries, public.change_feed to authenticated;
drop policy if exists orders_read on public.orders;
create policy orders_read on public.orders for select to authenticated
  using (company_id = private.sk_company_id()
         and (private.sk_can('loom','view') or private.sk_can('warehouse','view') or private.sk_can('cutting','view')));
drop policy if exists rolls_read on public.rolls;
create policy rolls_read on public.rolls for select to authenticated
  using (company_id = private.sk_company_id()
         and (private.sk_can('loom','view') or private.sk_can('warehouse','view') or private.sk_can('cutting','view')));
drop policy if exists loom_prod_read on public.loom_production;
create policy loom_prod_read on public.loom_production for select to authenticated
  using (company_id = private.sk_company_id() and private.sk_can('loom','view'));
drop policy if exists cut_read on public.cutting_entries;
create policy cut_read on public.cutting_entries for select to authenticated
  using (company_id = private.sk_company_id() and private.sk_can('cutting','view'));
drop policy if exists feed_read on public.change_feed;
create policy feed_read on public.change_feed for select to authenticated
  using (company_id = private.sk_company_id());

-- ---------- change feed ----------
create or replace function private.sk_feed(p_company uuid, p_area text) returns void
language sql security definer set search_path = public as $$
  insert into public.change_feed as f (company_id, area, ver, at, by_user) values (p_company, p_area, 1, now(), auth.uid())
  on conflict (company_id, area) do update set ver = f.ver + 1, at = now(), by_user = auth.uid();
$$;

-- ---------- roll series ----------
create or replace function private.sk_roll_bump(p_company uuid, p_no text) returns void
language plpgsql security definer set search_path = public as $$
declare n numeric := private.sk_num(p_no);
begin
  if n is null or n <> trunc(n) or n < 1 or n > 9e15 or p_no !~ '^\s*\d+\s*$' then return; end if;
  insert into public.roll_series as s (company_id, next_no) values (p_company, greatest(1000001, n::bigint + 1))
  on conflict (company_id) do update set next_no = greatest(s.next_no, n::bigint + 1);
end $$;

-- ---------- Loom → orders / rolls / loom_production ----------
create or replace function private.sk_sync_loom(p_company uuid, v jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare e jsonb; r jsonb; seen text[];
begin
  if v is null or jsonb_typeof(v) <> 'object' then return; end if;

  -- planning entries = customer orders
  seen := '{}';
  for e in select x from jsonb_array_elements(case when jsonb_typeof(v->'ENTRIES') = 'array' then v->'ENTRIES' else '[]' end) x loop
    continue when coalesce(e->>'id', '') = '';
    seen := seen || (e->>'id');
    insert into public.orders as o (company_id, source, src_ref, order_no, file_no, sf_no, party, size_cm, gsm, colour, fabric, lam,
                                    qty_mtr, due, status, data, updated_at)
    values (p_company, 'loom', e->>'id',
            nullif(btrim(concat_ws(' ', e->>'party', e->>'file')), ''),
            nullif(btrim(split_part(coalesce(e->>'file', ''), '(', 1)), ''),
            nullif(substring(coalesce(e->>'file', '') from '\(([^)]*)\)'), ''),
            nullif(btrim(e->>'party'), ''), private.sk_num(e->>'size'), private.sk_num(e->>'gsm'),
            nullif(e->>'colour', ''), nullif(e->>'ftype', ''), nullif(e->>'lam', ''),
            coalesce(private.sk_num(e->>'act'), private.sk_num(e->>'qty')), private.sk_day(e->>'due'),
            case when (e->>'planned') = 'true' then 'planned' else 'open' end, e, now())
    on conflict (company_id, source, src_ref) do update set
      order_no = excluded.order_no, file_no = excluded.file_no, sf_no = excluded.sf_no, party = excluded.party,
      size_cm = excluded.size_cm, gsm = excluded.gsm, colour = excluded.colour, fabric = excluded.fabric, lam = excluded.lam,
      qty_mtr = excluded.qty_mtr, due = excluded.due, status = excluded.status, data = excluded.data, updated_at = now()
    where o.data is distinct from excluded.data;
  end loop;
  delete from public.orders where company_id = p_company and source = 'loom' and not (src_ref = any(seen));

  -- rolls made on looms
  seen := '{}';
  for r in select x from jsonb_array_elements(case when jsonb_typeof(v->'ROLLS') = 'array' then v->'ROLLS' else '[]' end) x loop
    continue when coalesce(r->>'no', '') = '';
    seen := seen || btrim(r->>'no');
    insert into public.rolls as t (company_id, kind, series, roll_no, order_no, loom, size_cm, gsm, colour, fabric, layers,
                                   meter, gross_kg, core_kg, net_kg, actual_gsm, made_at, loom_ref, updated_at)
    values (p_company, 'woven', '', btrim(r->>'no'), nullif(r->>'order', ''), nullif(r->>'loom', ''),
            private.sk_num(r->>'size'), private.sk_num(r->>'gsm0'), nullif(r->>'colour', ''), nullif(r->>'ftype', ''),
            private.sk_num(r->>'parts')::int, nullif(private.sk_num(r->>'mtr'), 0), nullif(private.sk_num(r->>'grwt'), 0),
            nullif(private.sk_num(r->>'crwt'), 0),
            case when private.sk_num(r->>'grwt') > 0 then private.sk_num(r->>'grwt') - coalesce(private.sk_num(r->>'crwt'), 0) end,
            nullif(private.sk_num(r->>'actgsm'), 0), private.sk_ms(r->>'t'), coalesce(r->>'id', btrim(r->>'no')), now())
    on conflict (company_id, kind, series, roll_no) do update set
      loom_ref = excluded.loom_ref, made_at = excluded.made_at, loom = excluded.loom,
      -- Warehouse's weighed figures win once the roll is received there
      order_no = coalesce(t.order_no, excluded.order_no),
      size_cm = case when t.wh_ref is null then excluded.size_cm else t.size_cm end,
      gsm = case when t.wh_ref is null then excluded.gsm else t.gsm end,
      colour = case when t.wh_ref is null then excluded.colour else t.colour end,
      fabric = case when t.wh_ref is null then excluded.fabric else t.fabric end,
      layers = coalesce(excluded.layers, t.layers),
      meter = case when t.wh_ref is null then excluded.meter else t.meter end,
      gross_kg = case when t.wh_ref is null then excluded.gross_kg else t.gross_kg end,
      core_kg = case when t.wh_ref is null then excluded.core_kg else t.core_kg end,
      net_kg = case when t.wh_ref is null then excluded.net_kg else t.net_kg end,
      updated_at = now()
    where t.loom_ref is distinct from excluded.loom_ref or t.wh_ref is null;
    perform private.sk_roll_bump(p_company, r->>'no');
  end loop;
  update public.rolls set loom_ref = null where company_id = p_company and kind = 'woven' and loom_ref is not null and not (roll_no = any(seen));
  delete from public.rolls where company_id = p_company and loom_ref is null and wh_ref is null and cut_entry is null;

  -- production entries (running jobs and finished jobs)
  create temp table if not exists _sk_prod (loom text, at_ms bigint, order_name text, mtr numeric, qty numeric, layers int, by_user text, finished boolean) on commit drop;
  truncate _sk_prod;
  insert into _sk_prod
  select j.key, (l->>'t')::bigint, j.value->>'order', private.sk_num(l->>'m'), private.sk_num(l->>'q'), private.sk_num(l->>'l')::int, l->>'u', false
    from jsonb_each(case when jsonb_typeof(v->'JOBS') = 'object' then v->'JOBS' else '{}' end) j,
         jsonb_array_elements(case when jsonb_typeof(j.value->'log') = 'array' then j.value->'log' else '[]' end) l
   where (l->>'t') ~ '^\d+$';
  insert into _sk_prod
  select coalesce(d->>'loom', d->>'no', '?'), (l->>'t')::bigint, d->>'order', private.sk_num(l->>'m'), private.sk_num(l->>'q'), private.sk_num(l->>'l')::int, l->>'u', true
    from jsonb_array_elements(case when jsonb_typeof(v->'DONE') = 'array' then v->'DONE' else '[]' end) d,
         jsonb_array_elements(case when jsonb_typeof(d->'log') = 'array' then d->'log' else '[]' end) l
   where (l->>'t') ~ '^\d+$';
  delete from public.loom_production p where p.company_id = p_company
     and not exists (select 1 from _sk_prod s where s.loom = p.loom and s.at_ms = p.at_ms);
  insert into public.loom_production (company_id, loom, at_ms, order_name, mtr, qty, layers, by_user, finished)
  select distinct on (loom, at_ms) p_company, loom, at_ms, order_name, mtr, qty, layers, by_user, finished from _sk_prod
  on conflict (company_id, loom, at_ms) do update set order_name = excluded.order_name, mtr = excluded.mtr, qty = excluded.qty,
    layers = excluded.layers, by_user = excluded.by_user, finished = excluded.finished;
end $$;

-- ---------- Warehouse → rolls / orders ----------
create or replace function private.sk_sync_wh(p_company uuid, p_k text, p_v text, p_deleted boolean) returns void
language plpgsql security definer set search_path = public as $$
declare a jsonb; r jsonb; seen_w text[] := '{}'; seen_l text[] := '{}'; k text; s text; seen text[] := '{}';
begin
  if p_k not in ('rolls_v1', 'orders_v1') then return; end if;
  begin a := case when p_deleted or p_v is null or btrim(p_v) = '' then '[]'::jsonb else p_v::jsonb end;
  exception when others then return; end;
  if jsonb_typeof(a) <> 'array' then return; end if;

  if p_k = 'rolls_v1' then
    for r in select x from jsonb_array_elements(a) x loop
      continue when coalesce(btrim(r->>'roll'), '') = '';
      k := case when r->>'src' = 'lam' then 'lam' else 'woven' end;
      s := case when k = 'lam' then coalesce(r->>'machine', '') else '' end;
      if k = 'lam' then seen_l := seen_l || (s || '|' || btrim(r->>'roll')); else seen_w := seen_w || btrim(r->>'roll'); end if;
      insert into public.rolls as t (company_id, kind, series, roll_no, order_no, file_no, sf_no, loom, size_cm, gsm, colour, fabric, lam,
                                     layers, meter, gross_kg, core_kg, net_kg, actual_gsm, received_on, issued, wh_ref, updated_at)
      values (p_company, k, s, btrim(r->>'roll'), nullif(r->>'order', ''), nullif(r->>'file', ''), nullif(r->>'sf', ''),
              case when k = 'woven' then nullif(regexp_replace(coalesce(r->>'machine', ''), '^Loom-', '', 'i'), '') end,
              private.sk_num(r->>'size'), private.sk_num(r->>'gsm'), nullif(r->>'colour', ''), nullif(r->>'fab', ''), nullif(r->>'lam', ''),
              private.sk_num(r->>'layer')::int, private.sk_num(r->>'meter'), private.sk_num(r->>'gpw'), private.sk_num(r->>'core'),
              private.sk_num(r->>'phy'), private.sk_num(r->>'agsm'), private.sk_day(r->>'date'),
              coalesce((r->>'issued') not in ('', 'false', '0', 'null'), false), coalesce(r->>'id', btrim(r->>'roll')), now())
      on conflict (company_id, kind, series, roll_no) do update set
        order_no = coalesce(excluded.order_no, t.order_no), file_no = excluded.file_no, sf_no = excluded.sf_no,
        loom = coalesce(excluded.loom, t.loom), size_cm = coalesce(excluded.size_cm, t.size_cm), gsm = coalesce(excluded.gsm, t.gsm),
        colour = coalesce(excluded.colour, t.colour), fabric = coalesce(excluded.fabric, t.fabric), lam = excluded.lam,
        layers = coalesce(excluded.layers, t.layers), meter = coalesce(excluded.meter, t.meter),
        gross_kg = excluded.gross_kg, core_kg = excluded.core_kg, net_kg = excluded.net_kg, actual_gsm = excluded.actual_gsm,
        received_on = excluded.received_on, issued = excluded.issued, wh_ref = excluded.wh_ref, updated_at = now();
      if k = 'woven' then perform private.sk_roll_bump(p_company, r->>'roll'); end if;
    end loop;
    update public.rolls set wh_ref = null, issued = false
     where company_id = p_company and wh_ref is not null
       and ((kind = 'woven' and not (roll_no = any(seen_w))) or (kind = 'lam' and not ((series || '|' || roll_no) = any(seen_l))));
    delete from public.rolls where company_id = p_company and loom_ref is null and wh_ref is null and cut_entry is null;
  else
    for r in select x from jsonb_array_elements(a) x loop
      continue when coalesce(r->>'id', '') = '';
      seen := seen || (r->>'id');
      insert into public.orders as o (company_id, source, src_ref, order_no, file_no, sf_no, size_cm, gsm, colour, fabric, lam, data, updated_at)
      values (p_company, 'warehouse', r->>'id', nullif(r->>'orderNo', ''), nullif(r->>'fileNo', ''), nullif(r->>'sfNo', ''),
              private.sk_num(r->>'size'), private.sk_num(r->>'gsm'), nullif(r->>'colour', ''), nullif(r->>'fab', ''), nullif(r->>'lam', ''), r, now())
      on conflict (company_id, source, src_ref) do update set order_no = excluded.order_no, file_no = excluded.file_no,
        sf_no = excluded.sf_no, size_cm = excluded.size_cm, gsm = excluded.gsm, colour = excluded.colour,
        fabric = excluded.fabric, lam = excluded.lam, data = excluded.data, updated_at = now()
      where o.data is distinct from excluded.data;
    end loop;
    delete from public.orders where company_id = p_company and source = 'warehouse' and not (src_ref = any(seen));
  end if;
end $$;

-- ---------- Cutting → cutting_entries / rolls / orders ----------
create or replace function private.sk_sync_cut_rec(p_company uuid, p_id text, d jsonb, p_deleted boolean) returns void
language plpgsql security definer set search_path = public as $$
declare m jsonb := coalesce(d->'meta', '{}'::jsonb); s jsonb := coalesce(d->'summary', '{}'::jsonb); rn text; old_rn text;
begin
  select roll_no into old_rn from public.cutting_entries where company_id = p_company and id = p_id;
  if p_deleted or d is null then
    delete from public.cutting_entries where company_id = p_company and id = p_id;
  else
    rn := nullif(btrim(m->>'rollNo'), '');
    insert into public.cutting_entries as c (company_id, id, entry_date, status, roll_no, order_no, file_no, sf_no, machine, operator, shift,
                                             production_kg, length_m, wastage_kg, wastage_pct, started_at, ended_at, updated_at)
    values (p_company, p_id, private.sk_day(d->>'date'), d->>'status', rn, nullif(m->>'orderNo', ''), nullif(m->>'fileNo', ''),
            nullif(m->>'sfNo', ''), nullif(m->>'machine', ''), nullif(m->>'operator', ''), nullif(m->>'shift', ''),
            private.sk_num(s->>'production'), private.sk_num(s->>'length'), private.sk_num(s->>'wastage'), private.sk_num(s->>'pct'),
            private.sk_ms(d->>'rollCutStart'), private.sk_ms(d->>'rollCutEnd'), now())
    on conflict (company_id, id) do update set entry_date = excluded.entry_date, status = excluded.status, roll_no = excluded.roll_no,
      order_no = excluded.order_no, file_no = excluded.file_no, sf_no = excluded.sf_no, machine = excluded.machine,
      operator = excluded.operator, shift = excluded.shift, production_kg = excluded.production_kg, length_m = excluded.length_m,
      wastage_kg = excluded.wastage_kg, wastage_pct = excluded.wastage_pct, started_at = excluded.started_at,
      ended_at = excluded.ended_at, updated_at = now();
    if rn is not null then
      update public.rolls set cut_entry = p_id, cut_at = coalesce(private.sk_ms(d->>'rollCutStart'), now()), updated_at = now()
       where company_id = p_company and kind = 'woven' and roll_no = rn;
      if not found then
        insert into public.rolls (company_id, kind, series, roll_no, order_no, file_no, sf_no, cut_entry, cut_at)
        values (p_company, 'woven', '', rn, nullif(m->>'orderNo', ''), nullif(m->>'fileNo', ''), nullif(m->>'sfNo', ''), p_id,
                coalesce(private.sk_ms(d->>'rollCutStart'), now()))
        on conflict do nothing;
        perform private.sk_roll_bump(p_company, rn);
      end if;
    end if;
  end if;
  if old_rn is not null and old_rn is distinct from rn then
    update public.rolls set cut_entry = null, cut_at = null where company_id = p_company and kind = 'woven' and roll_no = old_rn and cut_entry = p_id;
    delete from public.rolls where company_id = p_company and loom_ref is null and wh_ref is null and cut_entry is null;
  end if;
end $$;

create or replace function private.sk_sync_cut_orders(p_company uuid, p_v text) returns void
language plpgsql security definer set search_path = public as $$
declare a jsonb; r jsonb; seen text[] := '{}'; vals jsonb;
begin
  begin a := coalesce(nullif(btrim(p_v), ''), '[]')::jsonb; exception when others then return; end;
  if jsonb_typeof(a) <> 'array' then return; end if;
  for r in select x from jsonb_array_elements(a) x loop
    continue when coalesce(r->>'id', '') = '';
    seen := seen || (r->>'id');
    -- values are kept under field ids; the field names are stamped on each order (labels)
    select coalesce(jsonb_object_agg(lower(regexp_replace(coalesce(r->'labels'->>kv.key, kv.key), '[^A-Za-z0-9]', '', 'g')), kv.value), '{}')
      into vals from jsonb_each(case when jsonb_typeof(r->'vals') = 'object' then r->'vals' else '{}' end) kv;
    insert into public.orders as o (company_id, source, src_ref, order_no, file_no, sf_no, size_cm, gsm, colour, bag_size, order_qty, status, data, updated_at)
    values (p_company, 'cutting', r->>'id', nullif(vals->>'orderno', ''), nullif(vals->>'fileno', ''), nullif(vals->>'sfno', ''),
            null, private.sk_num(vals->>'gsm'), nullif(coalesce(vals->>'fabriccolour', vals->>'colour'), ''), nullif(vals->>'bagsize', ''),
            private.sk_num(vals->>'orderqty'), coalesce(nullif(r->>'status', ''), 'open'), r, now())
    on conflict (company_id, source, src_ref) do update set order_no = excluded.order_no, file_no = excluded.file_no, sf_no = excluded.sf_no,
      gsm = excluded.gsm, colour = excluded.colour, bag_size = excluded.bag_size, order_qty = excluded.order_qty,
      status = excluded.status, data = excluded.data, updated_at = now()
    where o.data is distinct from excluded.data;
  end loop;
  delete from public.orders where company_id = p_company and source = 'cutting' and not (src_ref = any(seen));
end $$;

-- ---------- triggers ----------
create or replace function private.tg_loom_state() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.k <> 'app' then return new; end if;
  if tg_op = 'UPDATE' and new.v is not distinct from old.v then return new; end if;
  begin perform private.sk_sync_loom(new.company_id, new.v);
  exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'loom', auth.uid(), sqlerrm, 'table sync'); end;
  perform private.sk_feed(new.company_id, 'loom');
  return new;
end $$;
drop trigger if exists tg_loom_state on public.loom_state;
create trigger tg_loom_state after insert or update on public.loom_state for each row execute function private.tg_loom_state();

create or replace function private.tg_wh_kv() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.v is not distinct from old.v and new.deleted = old.deleted then return new; end if;
  begin perform private.sk_sync_wh(new.company_id, new.k, new.v, new.deleted);
  exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'warehouse', auth.uid(), sqlerrm, 'table sync'); end;
  if new.k not like 'rimg:%' then perform private.sk_feed(new.company_id, 'warehouse'); end if;
  return new;
end $$;
drop trigger if exists tg_wh_kv on public.wh_kv;
create trigger tg_wh_kv after insert or update on public.wh_kv for each row execute function private.tg_wh_kv();

create or replace function private.tg_comsyn_rec() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.data is not distinct from old.data and new.deleted = old.deleted then return new; end if;
  begin perform private.sk_sync_cut_rec(new.company_id, new.id, new.data, new.deleted);
  exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'cutting', auth.uid(), sqlerrm, 'table sync'); end;
  perform private.sk_feed(new.company_id, 'cutting');
  return new;
end $$;
drop trigger if exists tg_comsyn_rec on public.comsyn_records;
create trigger tg_comsyn_rec after insert or update on public.comsyn_records for each row execute function private.tg_comsyn_rec();

create or replace function private.tg_comsyn_state() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.v is not distinct from old.v then return new; end if;
  if new.k = 'comsyn_ord_v1' then
    begin perform private.sk_sync_cut_orders(new.company_id, new.v);
    exception when others then insert into public.app_errors(company_id, module, user_id, msg, src) values (new.company_id, 'cutting', auth.uid(), sqlerrm, 'table sync'); end;
  end if;
  perform private.sk_feed(new.company_id, 'cutting');
  return new;
end $$;
drop trigger if exists tg_comsyn_state on public.comsyn_state;
create trigger tg_comsyn_state after insert or update on public.comsyn_state for each row execute function private.tg_comsyn_state();

-- users and rights changed → open portals check the session again at once
create or replace function private.tg_people() returns trigger
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if tg_table_name = 'user_rights' then
    select company_id into cid from public.profiles where id = coalesce(new.user_id, old.user_id);
  else cid := coalesce(new.company_id, old.company_id); end if;
  if cid is not null then perform private.sk_feed(cid, 'users'); end if;
  return null;
end $$;
drop trigger if exists tg_people_p on public.profiles;
create trigger tg_people_p after insert or update of role, blocked, name or delete on public.profiles for each row execute function private.tg_people();
drop trigger if exists tg_people_r on public.user_rights;
create trigger tg_people_r after insert or update or delete on public.user_rights for each row execute function private.tg_people();
create or replace function private.tg_company() returns trigger
language plpgsql security definer set search_path = public as $$
begin perform private.sk_feed(new.id, 'users'); return null; end $$;
drop trigger if exists tg_company on public.companies;
create trigger tg_company after update of status, valid_till, modules on public.companies for each row execute function private.tg_company();

-- ---------- Loom: delete right checked by the server ----------
create or replace function public.loom_set_state(k text, v jsonb, base_ver bigint default null) returns bigint
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare me public.profiles := private.sk_need('loom', 'edit'); nv bigint; cv bigint; ov jsonb; gone int;
begin
  perform pg_advisory_xact_lock(hashtext('loom:' || me.company_id::text || ':' || loom_set_state.k));
  select s.ver, s.v into cv, ov from public.loom_state s where s.company_id = me.company_id and s.k = loom_set_state.k;
  if base_ver is not null and coalesce(cv, 0) <> base_ver then raise exception 'CONFLICT'; end if;
  if ov is not null and not private.sk_can('loom', 'delete') then
    select count(*) into gone from (
      (select 'E' || coalesce(x->>'id', '') from jsonb_array_elements(case when jsonb_typeof(ov->'ENTRIES') = 'array' then ov->'ENTRIES' else '[]' end) x
       union select 'R' || coalesce(x->>'id', x->>'no', '') from jsonb_array_elements(case when jsonb_typeof(ov->'ROLLS') = 'array' then ov->'ROLLS' else '[]' end) x)
      except
      (select 'E' || coalesce(x->>'id', '') from jsonb_array_elements(case when jsonb_typeof(v->'ENTRIES') = 'array' then v->'ENTRIES' else '[]' end) x
       union select 'R' || coalesce(x->>'id', x->>'no', '') from jsonb_array_elements(case when jsonb_typeof(v->'ROLLS') = 'array' then v->'ROLLS' else '[]' end) x)
    ) z;
    if gone > 0 then raise exception 'NO_PERMISSION: loom delete' using errcode = '42501'; end if;
  end if;
  insert into public.loom_state as s (company_id, k, v, ver, updated_at, updated_by)
  values (me.company_id, loom_set_state.k, loom_set_state.v, 1, now(), me.id)
  on conflict (company_id, k) do update set v = excluded.v, ver = s.ver + 1, updated_at = now(), updated_by = me.id
  returning s.ver into nv;
  return nv;
end $$;

-- ---------- roll numbers: one series for the company (C5) ----------
create or replace function private.sk_roll_start(p_company uuid) returns bigint
language sql stable security definer set search_path = public as $$
  select greatest(
    coalesce((select next_no from public.roll_series where company_id = p_company), 1000001),
    coalesce((select max(roll_no::bigint) + 1 from public.rolls where company_id = p_company and kind = 'woven' and roll_no ~ '^\d{1,15}$'), 0),
    coalesce((select max(roll_no) + 1 from public.roll_reserved where company_id = p_company), 0));
$$;

-- Loom: reserve n new numbers (one per layer)
create or replace function public.sk_roll_next(p_n int default 1, p_module text default 'loom') returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_need(case when p_module = 'warehouse' then 'warehouse' else 'loom' end, 'edit');
  st bigint; i int;
begin
  if p_n is null or p_n < 1 or p_n > 50 then raise exception 'BAD_COUNT'; end if;
  perform pg_advisory_xact_lock(hashtext('rollseq:' || me.company_id::text));
  st := private.sk_roll_start(me.company_id);
  for i in 0 .. p_n - 1 loop
    insert into public.roll_reserved(company_id, roll_no, by_user, module) values (me.company_id, st + i, me.id, p_module) on conflict do nothing;
  end loop;
  insert into public.roll_series as s (company_id, next_no) values (me.company_id, st + p_n)
  on conflict (company_id) do update set next_no = greatest(s.next_no, st + p_n);
  return (select json_agg((st + g)::text order by g) from generate_series(0, p_n - 1) g);
end $$;

-- Warehouse: the number to show on a new roll form (not reserved)
create or replace function public.sk_roll_peek() returns text
language plpgsql stable security definer set search_path = public as $$
declare cid uuid := private.sk_company_id();
begin
  if cid is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  return private.sk_roll_start(cid)::text;
end $$;

-- Warehouse: take a number for a new roll. If someone took it meanwhile, a fresh one is returned.
create or replace function public.sk_roll_take(p_no text default null) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_need('warehouse', 'edit'); n bigint; st bigint; taken boolean;
begin
  perform pg_advisory_xact_lock(hashtext('rollseq:' || me.company_id::text));
  if p_no ~ '^\s*\d{1,15}\s*$' then
    n := btrim(p_no)::bigint;
    taken := exists (select 1 from public.roll_reserved where company_id = me.company_id and roll_no = n)
          or exists (select 1 from public.rolls where company_id = me.company_id and kind = 'woven' and roll_no = btrim(p_no));
    if not taken then
      insert into public.roll_reserved(company_id, roll_no, by_user, module) values (me.company_id, n, me.id, 'warehouse');
      perform private.sk_roll_bump(me.company_id, n::text);
      return json_build_object('no', n::text, 'changed', false);
    end if;
  end if;
  st := private.sk_roll_start(me.company_id);
  insert into public.roll_reserved(company_id, roll_no, by_user, module) values (me.company_id, st, me.id, 'warehouse');
  perform private.sk_roll_bump(me.company_id, st::text);
  return json_build_object('no', st::text, 'changed', p_no is not null);
end $$;

-- admin: see / move the start of the series (never below a number already used)
create or replace function public.sk_roll_series_get() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail();
begin
  return json_build_object('next', private.sk_roll_start(me.company_id)::text);
end $$;
create or replace function public.sk_roll_series_set(p_next bigint) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail(); st bigint;
begin
  perform pg_advisory_xact_lock(hashtext('rollseq:' || me.company_id::text));
  st := private.sk_roll_start(me.company_id);
  if p_next is null or p_next < st then raise exception 'SERIES_TOO_LOW: %', st; end if;
  insert into public.roll_series as s (company_id, next_no) values (me.company_id, p_next)
  on conflict (company_id) do update set next_no = p_next;
  return json_build_object('next', p_next::text);
end $$;

-- ---------- lookups (C2 / C3) ----------
create or replace function public.sk_roll_lookup(p_no text, p_kind text default 'woven') returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); r public.rolls;
begin
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  if not (private.sk_can('loom','view') or private.sk_can('warehouse','view') or private.sk_can('cutting','view')) then
    raise exception 'NO_PERMISSION' using errcode = '42501'; end if;
  select * into r from public.rolls where company_id = me.company_id and kind = coalesce(p_kind, 'woven') and roll_no = btrim(p_no)
   order by (series = '') desc limit 1;
  if r.id is null then return null; end if;
  return json_build_object('roll_no', r.roll_no, 'kind', r.kind, 'status', r.status, 'order_no', r.order_no, 'file_no', r.file_no,
    'sf_no', r.sf_no, 'loom', r.loom, 'size', r.size_cm, 'gsm', r.gsm, 'colour', r.colour, 'fabric', r.fabric, 'lam', r.lam,
    'layers', r.layers, 'meter', r.meter, 'gross_kg', r.gross_kg, 'core_kg', r.core_kg, 'net_kg', r.net_kg,
    'made_at', r.made_at, 'received_on', r.received_on, 'issued', r.issued, 'cut_entry', r.cut_entry,
    'from_loom', r.loom_ref is not null, 'in_warehouse', r.wh_ref is not null);
end $$;

create or replace function public.sk_orders_search(p_q text default '', p_lim int default 20) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); q text := lower(btrim(coalesce(p_q, '')));
begin
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  if not (private.sk_can('loom','view') or private.sk_can('warehouse','view') or private.sk_can('cutting','view')) then
    raise exception 'NO_PERMISSION' using errcode = '42501'; end if;
  return coalesce((select json_agg(x) from (
    select o.source, o.src_ref, o.order_no, o.file_no, o.sf_no, o.party, o.size_cm as size, o.gsm, o.colour, o.fabric, o.lam,
           o.bag_size, o.qty_mtr, o.order_qty, o.due, o.status, o.updated_at
      from public.orders o
     where o.company_id = me.company_id and o.status not in ('complete', 'completed', 'closed')
       and (q = '' or lower(coalesce(o.order_no, '')) like '%' || q || '%' or lower(coalesce(o.file_no, '')) like '%' || q || '%'
            or lower(coalesce(o.party, '')) like '%' || q || '%' or lower(coalesce(o.sf_no, '')) = q)
     order by (o.source = 'loom') desc, o.updated_at desc
     limit least(greatest(coalesce(p_lim, 20), 1), 100)) x), '[]'::json);
end $$;

-- masters for dropdowns (C4): looms from Loom Planning
create or replace function public.sk_masters() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); v jsonb;
begin
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  select s.v into v from public.loom_state s where s.company_id = me.company_id and s.k = 'app';
  return json_build_object(
    'looms', coalesce((select json_agg(distinct coalesce(l->>'no', l->>'id') order by coalesce(l->>'no', l->>'id'))
                         from jsonb_array_elements(case when jsonb_typeof(v->'LOOMS') = 'array' then v->'LOOMS' else '[]' end) l
                        where coalesce(l->>'no', l->>'id', '') <> ''), '[]'::json),
    'people', coalesce((select json_agg(p.name order by p.name) from public.profiles p
                         where p.company_id = me.company_id and not p.blocked), '[]'::json));
end $$;

-- ---------- grants ----------
do $$ declare f text; begin
  foreach f in array array['sk_roll_next(integer, text)', 'sk_roll_peek()', 'sk_roll_take(text)', 'sk_roll_series_get()',
                           'sk_roll_series_set(bigint)', 'sk_roll_lookup(text, text)', 'sk_orders_search(text, integer)', 'sk_masters()',
                           'loom_set_state(text, jsonb, bigint)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
revoke all on function private.sk_feed(uuid, text), private.sk_roll_bump(uuid, text), private.sk_sync_loom(uuid, jsonb),
  private.sk_sync_wh(uuid, text, text, boolean), private.sk_sync_cut_rec(uuid, text, jsonb, boolean),
  private.sk_sync_cut_orders(uuid, text), private.sk_roll_start(uuid),
  private.tg_loom_state(), private.tg_wh_kv(), private.tg_comsyn_rec(), private.tg_comsyn_state(),
  private.tg_people(), private.tg_company() from public, anon, authenticated;

-- ---------- live updates (C8) ----------
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'change_feed') then
    execute 'alter publication supabase_realtime add table public.change_feed';
  end if;
end $$;

-- ---------- fill the tables from data already saved ----------
do $$ declare r record; begin
  for r in select company_id, v from public.loom_state where k = 'app' loop perform private.sk_sync_loom(r.company_id, r.v); end loop;
  for r in select company_id, k, v, deleted from public.wh_kv where k in ('rolls_v1', 'orders_v1') loop
    perform private.sk_sync_wh(r.company_id, r.k, r.v, r.deleted); end loop;
  for r in select company_id, id, data, deleted from public.comsyn_records loop
    perform private.sk_sync_cut_rec(r.company_id, r.id, r.data, r.deleted); end loop;
  for r in select company_id, v from public.comsyn_state where k = 'comsyn_ord_v1' loop
    perform private.sk_sync_cut_orders(r.company_id, r.v); end loop;
end $$;
