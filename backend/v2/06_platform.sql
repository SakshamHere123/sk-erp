-- =====================================================================================
--  SK ENTERPRISES ERP — v2 part 6: selling (Part F)
--  Run after 01–05. Safe to run again.
--
--  Platform admins = owners of the company whose kind is 'owner' (the seller, e.g. "skent").
--  They manage client companies and their licences (F1, F3), raise monthly invoices (F4) and reset the demo (F5).
--  Every company can set its own name, logo, colour and units (F2) and download all its data (F4 data export).
-- =====================================================================================

create table if not exists public.platform_invoices (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  number text not null unique,
  issued_on date not null default current_date,
  period_from date not null, period_to date not null,
  months int not null check (months between 1 and 36),
  amount numeric(12,2) not null check (amount >= 0),
  note text, paid boolean not null default false, paid_on date,
  created_by uuid, created_at timestamptz not null default now()
);
alter table public.platform_invoices enable row level security;
revoke all on public.platform_invoices from public, anon, authenticated;
create index if not exists platform_invoices_co on public.platform_invoices(company_id, issued_on desc);

create or replace function private.sk_platform_or_fail() returns public.profiles
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_me();
begin
  if me.id is null or me.role <> 'owner'
     or not exists (select 1 from public.companies where id = me.company_id and kind = 'owner') then
    raise exception 'NOT_PLATFORM_ADMIN' using errcode = '42501';
  end if;
  return me;
end $$;

-- ---------- F2: branding ----------
create or replace function private.sk_brand_clean(b jsonb) returns jsonb
language plpgsql immutable set search_path = pg_catalog as $$
declare o jsonb := '{}'; logo text; u jsonb;
begin
  if b is null or jsonb_typeof(b) <> 'object' then return '{}'; end if;
  if length(btrim(coalesce(b->>'name', ''))) between 1 and 80 then o := o || jsonb_build_object('name', btrim(b->>'name')); end if;
  if coalesce(b->>'colour', '') ~ '^#[0-9a-fA-F]{6}$' then o := o || jsonb_build_object('colour', lower(b->>'colour')); end if;
  logo := coalesce(b->>'logo', '');
  if logo ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$' and length(logo) <= 300000 then o := o || jsonb_build_object('logo', logo);
  elsif logo <> '' then raise exception 'BAD_LOGO'; end if;
  if jsonb_typeof(b->'units') = 'array' then
    select coalesce(jsonb_agg(left(btrim(x), 40)), '[]') into u
      from (select jsonb_array_elements_text(b->'units') x limit 10) z where btrim(x) <> '';
    o := o || jsonb_build_object('units', u);
  end if;
  foreach logo in array array['address','phone','email','gstin'] loop
    if length(btrim(coalesce(b->>logo, ''))) between 1 and 200 then o := o || jsonb_build_object(logo, btrim(b->>logo)); end if;
  end loop;
  return o;
end $$;

create or replace function public.sk_brand_get() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_me(); c public.companies; p jsonb;
begin
  if me.id is null then raise exception 'NOT_SIGNED_IN' using errcode = '28000'; end if;
  select * into c from public.companies where id = me.company_id;
  select coalesce(settings->'brand'->'product', '"SK Enterprises"') into p from public.companies where kind = 'owner' order by created_at limit 1;
  return json_build_object('brand', coalesce(c.settings->'brand', '{}'), 'kind', c.kind, 'setup_done', coalesce((c.settings->>'setup_done')::boolean, false),
                           'product', coalesce(p #>> '{}', 'SK Enterprises'), 'company_name', c.name);
end $$;

create or replace function public.sk_brand_save(p_brand jsonb, p_setup_done boolean default null) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail(); b jsonb := private.sk_brand_clean(p_brand); old jsonb;
begin
  select settings->'brand' into old from public.companies where id = me.company_id;
  update public.companies set settings = jsonb_set(settings || case when p_setup_done is null then '{}'::jsonb
                                                                    else jsonb_build_object('setup_done', p_setup_done) end,
                                                   '{brand}', b)
   where id = me.company_id;
  perform private.sk_audit(me.company_id, 'settings', 'companies', me.company_id::text, 'Company name, logo and units',
                           'edit', private.sk_diff(coalesce(old, '{}') - 'logo', b - 'logo', '{}'));
  return json_build_object('brand', b);
end $$;

-- ---------- F1 / F3: companies and licences (platform admins) ----------
create or replace function public.sk_platform_companies() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_platform_or_fail();
begin
  return coalesce((select json_agg(x order by x.kind = 'owner' desc, x.name) from (
    select c.id, c.code, c.name, c.kind, c.status, c.modules, c.users_limit, c.valid_till,
           case when c.valid_till is null then null else c.valid_till - current_date end as days_left,
           c.settings->'plan' as plan, c.settings->'contact' as contact, c.created_at,
           (select count(*) from public.profiles p where p.company_id = c.id) as users,
           (select count(*) from public.profiles p where p.company_id = c.id and p.role = 'owner') as owners,
           (select max(last_seen) from public.profiles p where p.company_id = c.id) as last_seen,
           (select coalesce(sum(pg_column_size(s.v)), 0) from public.loom_state s where s.company_id = c.id)
         + (select coalesce(sum(pg_column_size(w.v)), 0) from public.wh_kv w where w.company_id = c.id)
         + (select coalesce(sum(pg_column_size(r.data)), 0) from public.comsyn_records r where r.company_id = c.id) as data_bytes,
           (select json_build_object('number', i.number, 'issued_on', i.issued_on, 'amount', i.amount, 'paid', i.paid)
              from public.platform_invoices i where i.company_id = c.id order by i.issued_on desc, i.id desc limit 1) as last_invoice
      from public.companies c) x), '[]'::json);
end $$;

-- (the parameter is p_data, not p: the website's request filter removes any field named "p")
drop function if exists public.sk_platform_company_save(jsonb);
create or replace function public.sk_platform_company_save(p_data jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare p jsonb := p_data; me public.profiles := private.sk_platform_or_fail(); cid uuid := nullif(p->>'id', '')::uuid; c public.companies;
  v_code text := lower(btrim(coalesce(p->>'code', ''))); v_mods text[]; v_kind text := coalesce(nullif(p->>'kind', ''), 'client');
  v_status text := coalesce(nullif(p->>'status', ''), 'active'); v_lim int := coalesce(nullif(p->>'users_limit', '')::int, 10);
  v_till date := nullif(p->>'valid_till', '')::date; v_set jsonb;
begin
  select coalesce(array_agg(m), '{}') into v_mods from jsonb_array_elements_text(coalesce(p->'modules', '[]')) m where m in ('loom','warehouse','cutting');
  if array_length(v_mods, 1) is null then raise exception 'PICK_A_MODULE'; end if;
  if v_kind not in ('client','demo') then raise exception 'BAD_KIND'; end if;
  if v_status not in ('active','stopped') then raise exception 'BAD_STATUS'; end if;
  if length(btrim(coalesce(p->>'name', ''))) = 0 then raise exception 'NAME_REQUIRED'; end if;
  v_set := jsonb_build_object('plan', coalesce(p->'plan', '{}'), 'contact', coalesce(p->'contact', '{}'));
  if cid is null then
    if v_code !~ '^[a-z0-9][a-z0-9-]{1,30}$' then raise exception 'BAD_CODE'; end if;
    if exists (select 1 from public.companies where code = v_code) then raise exception 'CODE_TAKEN'; end if;
    insert into public.companies(code, name, modules, users_limit, valid_till, status, kind, settings)
    values (v_code, btrim(p->>'name'), v_mods, v_lim, v_till, v_status, v_kind,
            v_set || jsonb_build_object('brand', jsonb_build_object('name', btrim(p->>'name'))))
    returning * into c;
    perform private.sk_audit(me.company_id, 'settings', 'companies', c.id::text, 'Client company ' || c.code || ' created', 'add',
                             jsonb_build_object('name', c.name, 'modules', c.modules, 'valid_till', c.valid_till, 'users_limit', c.users_limit));
  else
    select * into c from public.companies where id = cid;
    if c.id is null then raise exception 'NO_SUCH_COMPANY'; end if;
    if c.kind = 'owner' then
      if v_status <> 'active' then raise exception 'OWN_COMPANY_ALWAYS_ACTIVE'; end if;
      v_kind := 'owner';
    end if;
    update public.companies set name = btrim(p->>'name'), modules = v_mods, users_limit = v_lim, valid_till = v_till,
           status = v_status, kind = v_kind, settings = settings || v_set
     where id = cid returning * into c;
    perform private.sk_audit(me.company_id, 'settings', 'companies', c.id::text, 'Licence of ' || c.code, 'edit',
                             jsonb_build_object('status', c.status, 'modules', c.modules, 'valid_till', c.valid_till, 'users_limit', c.users_limit));
  end if;
  return json_build_object('id', c.id, 'code', c.code);
end $$;

-- the admin-users server function (service key) checks this before creating a client's first owner
create or replace function public.sk_platform_prepare_owner(p_caller uuid, p_company uuid, p_login text, p_name text) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles; c public.companies; lid text := lower(btrim(p_login));
begin
  select * into me from public.profiles where id = p_caller and not blocked;
  if me.id is null or me.role <> 'owner' or not exists (select 1 from public.companies where id = me.company_id and kind = 'owner') then
    raise exception 'NOT_PLATFORM_ADMIN'; end if;
  select * into c from public.companies where id = p_company;
  if c.id is null then raise exception 'NO_SUCH_COMPANY'; end if;
  if lid !~ '^[a-z0-9][a-z0-9._-]{1,31}$' then raise exception 'BAD_LOGIN_ID'; end if;
  if length(btrim(coalesce(p_name, ''))) = 0 then raise exception 'NAME_REQUIRED'; end if;
  if exists (select 1 from public.profiles where company_id = c.id and login_id = lid) then raise exception 'LOGIN_ID_TAKEN'; end if;
  if (select count(*) from public.profiles where company_id = c.id) >= c.users_limit then raise exception 'USER_LIMIT_REACHED'; end if;
  return json_build_object('company_id', c.id, 'email', public.sk_login_email(c.code, lid), 'login', lid);
end $$;

-- ---------- F4: monthly invoices ----------
create or replace function public.sk_platform_invoice_add(p_company uuid, p_months int, p_amount numeric, p_note text default null,
                                                          p_extend boolean default true) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_platform_or_fail(); c public.companies; f date; t date; fy text; n int; num text; i public.platform_invoices;
begin
  select * into c from public.companies where id = p_company;
  if c.id is null then raise exception 'NO_SUCH_COMPANY'; end if;
  if p_months is null or p_months < 1 or p_months > 36 then raise exception 'BAD_MONTHS'; end if;
  perform pg_advisory_xact_lock(hashtext('invoice-number'));
  f := greatest(coalesce(c.valid_till + 1, current_date), current_date);
  t := (f + make_interval(months => p_months))::date - 1;
  fy := case when extract(month from current_date) >= 4 then to_char(current_date, 'YYYY') || '-' || to_char(current_date + interval '1 year', 'YY')
             else to_char(current_date - interval '1 year', 'YYYY') || '-' || to_char(current_date, 'YY') end;
  select count(*) + 1 into n from public.platform_invoices where number like 'SK/' || fy || '/%';
  num := 'SK/' || fy || '/' || lpad(n::text, 4, '0');
  insert into public.platform_invoices(company_id, number, period_from, period_to, months, amount, note, created_by)
  values (c.id, num, f, t, p_months, coalesce(p_amount, 0), nullif(btrim(coalesce(p_note, '')), ''), me.id) returning * into i;
  if p_extend then update public.companies set valid_till = t where id = c.id; end if;
  perform private.sk_audit(me.company_id, 'settings', 'platform_invoices', i.number, 'Invoice ' || i.number || ' for ' || c.code, 'add',
                           jsonb_build_object('amount', i.amount, 'months', i.months, 'period_to', i.period_to, 'licence_extended', p_extend));
  return row_to_json(i);
end $$;

create or replace function public.sk_platform_invoices(p_company uuid default null) returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_platform_or_fail();
begin
  return coalesce((select json_agg(x order by x.issued_on desc, x.id desc) from (
    select i.*, c.code, c.name as company_name, c.settings->'contact' as contact, c.settings->'brand' as brand
      from public.platform_invoices i join public.companies c on c.id = i.company_id
     where p_company is null or i.company_id = p_company limit 500) x), '[]'::json);
end $$;

create or replace function public.sk_platform_invoice_paid(p_id bigint, p_paid boolean) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_platform_or_fail(); i public.platform_invoices;
begin
  update public.platform_invoices set paid = p_paid, paid_on = case when p_paid then current_date end where id = p_id returning * into i;
  if i.id is null then raise exception 'NO_SUCH_INVOICE'; end if;
  perform private.sk_audit(me.company_id, 'settings', 'platform_invoices', i.number, 'Invoice ' || i.number || case when p_paid then ' paid' else ' marked unpaid' end, 'edit', null);
  return row_to_json(i);
end $$;

-- the seller's own details for invoices and paperwork (kept in the owner company's settings)
create or replace function public.sk_platform_seller() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_platform_or_fail();
begin
  return coalesce((select settings->'seller' from public.companies where id = me.company_id), '{}')::json;
end $$;
drop function if exists public.sk_platform_seller_save(jsonb);
create or replace function public.sk_platform_seller_save(p_data jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare p jsonb := p_data; me public.profiles := private.sk_platform_or_fail(); s jsonb := '{}'; k text;
begin
  foreach k in array array['name','address','phone','email','gstin','pan','upi','bank','terms','product'] loop
    if length(btrim(coalesce(p->>k, ''))) between 1 and 400 then s := s || jsonb_build_object(k, btrim(p->>k)); end if;
  end loop;
  update public.companies set settings = jsonb_set(settings, '{seller}', s)
                                       || case when s ? 'product' then jsonb_build_object('brand', coalesce(settings->'brand', '{}') || jsonb_build_object('product', s->>'product')) else '{}'::jsonb end
   where id = me.company_id;
  return s::json;
end $$;

-- ---------- F4: download all of a company's data (admins of that company) ----------
create or replace function public.sk_company_export() returns json
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := private.sk_admin_or_fail(); cid uuid := me.company_id;
begin
  return json_build_object(
    'exported_at', now(), 'format', 'sk-erp-export-1',
    'company', (select json_build_object('code', code, 'name', name, 'modules', modules, 'valid_till', valid_till, 'brand', settings->'brand')
                  from public.companies where id = cid),
    'people', coalesce((select json_agg(json_build_object('login', login_id, 'name', name, 'role', role, 'blocked', blocked, 'created_at', created_at))
                          from public.profiles where company_id = cid), '[]'),
    'rights', coalesce((select json_agg(json_build_object('login', p.login_id, 'module', r.module, 'tabs', r.tabs, 'edit', r.can_edit, 'delete', r.can_delete))
                          from public.user_rights r join public.profiles p on p.id = r.user_id where p.company_id = cid), '[]'),
    'financial_years', coalesce((select json_agg(json_build_object('from', s, 'to', e)) from public.fin_years where company_id = cid), '[]'),
    'orders', coalesce((select json_agg(o) from (select source, order_no, file_no, sf_no, party, size_cm, gsm, colour, fabric, lam, bag_size,
                          qty_mtr, order_qty, due, status, created_at, updated_at from public.orders where company_id = cid) o), '[]'),
    'rolls', coalesce((select json_agg(r) from (select kind, series, roll_no, status, order_no, file_no, sf_no, loom, size_cm, gsm, colour, fabric,
                          lam, layers, meter, gross_kg, core_kg, net_kg, actual_gsm, made_at, received_on, issued, cut_at from public.rolls where company_id = cid) r), '[]'),
    'loom_production', coalesce((select json_agg(x) from (select loom, at, order_name, mtr, qty, layers, by_user, finished from public.loom_production where company_id = cid) x), '[]'),
    'cutting_entries', coalesce((select json_agg(x) from (select id, entry_date, status, roll_no, order_no, file_no, sf_no, machine, operator, shift,
                          production_kg, length_m, wastage_kg, wastage_pct from public.cutting_entries where company_id = cid) x), '[]'),
    'app_data', json_build_object(
       'loom', (select json_object_agg(k, v) from public.loom_state where company_id = cid),
       'warehouse', (select json_object_agg(k, v) from public.wh_kv where company_id = cid and not deleted and k not like 'rimg:%'),
       'cutting_settings', (select json_object_agg(k, v) from public.comsyn_state where company_id = cid),
       'cutting_records', (select json_agg(data) from public.comsyn_records where company_id = cid and not deleted)),
    'activity_log_last_year', coalesce((select json_agg(x order by x.at) from (select at, user_name, module, label, action, changes from public.audit_log
                          where company_id = cid and at > now() - interval '1 year') x), '[]'));
end $$;

-- ---------- F5: demo company with sample data ----------
create or replace function private.sk_demo_fill(cid uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t0 bigint := (extract(epoch from now()) * 1000)::bigint; base bigint := 2000001;
begin
  perform set_config('sk.module', 'loom', true);
  insert into public.loom_state(company_id, k, v, ver) values (cid, 'app', jsonb_build_object(
    'ENTRIES', jsonb_build_array(
      jsonb_build_object('id',1,'party','DEMO AGRO','file','D-101(01)','size',90,'gsm',80,'qty',4000,'act',4200,'wast',5,'colour','WHITE','ftype','Flat','lam','UN-LAMINATED','planned',true,'t',t0),
      jsonb_build_object('id',2,'party','DEMO CEMENT','file','D-102(01)','size',60,'gsm',75,'qty',6000,'act',6300,'wast',5,'colour','WHITE','ftype','Tubular','lam','LAMINATED','planned',true,'t',t0),
      jsonb_build_object('id',3,'party','DEMO FOODS','file','D-103(02)','size',110,'gsm',100,'qty',3000,'act',3150,'wast',5,'colour','BLUE','ftype','Flat','lam','UN-LAMINATED','planned',false,'t',t0),
      jsonb_build_object('id',4,'party','DEMO POLYMERS','file','D-104(01)','size',75,'gsm',90,'qty',2500,'act',2625,'wast',5,'colour','WHITE','ftype','Flat','lam','LAMINATED','planned',false,'t',t0)),
    'eSeq', 5,
    'JOBS', jsonb_build_object(
      '1', jsonb_build_object('order','DEMO AGRO D-101(01) 90/80','size',90,'gsm',80,'layer',1,'qty',4200,'done',1350,'ts',t0-86400000,'eid',1,
             'log', jsonb_build_array(jsonb_build_object('t',t0-7200000,'q',700,'m',700,'l',1,'u','DEMO'), jsonb_build_object('t',t0-3600000,'q',650,'m',650,'l',1,'u','DEMO'))),
      '2', jsonb_build_object('order','DEMO CEMENT D-102(01) 60/75','size',60,'gsm',75,'layer',2,'qty',6300,'done',2400,'ts',t0-86400000,'eid',2,
             'log', jsonb_build_array(jsonb_build_object('t',t0-5400000,'q',1200,'m',600,'l',2,'u','DEMO'), jsonb_build_object('t',t0-1800000,'q',1200,'m',600,'l',2,'u','DEMO')))),
    'ROLLS', jsonb_build_array(
      jsonb_build_object('id',1,'no',(base)::text,'loom','1','order','DEMO AGRO D-101(01) 90/80','size',90,'gsm0',80,'parts',1,'mtr',500,'t',t0-7000000),
      jsonb_build_object('id',2,'no',(base+1)::text,'loom','2','order','DEMO CEMENT D-102(01) 60/75','size',60,'gsm0',75,'parts',2,'mtr',600,'t',t0-5000000),
      jsonb_build_object('id',3,'no',(base+2)::text,'loom','2','order','DEMO CEMENT D-102(01) 60/75','size',60,'gsm0',75,'parts',2,'mtr',600,'t',t0-5000000)),
    'rollSeq', base+3,
    'CFG', jsonb_build_object('company','DEMO WEAVERS PVT LTD','short','DEMO WEAVERS','unit','Unit 1','setup',true)), 1);
  perform set_config('sk.module', 'warehouse', true);
  insert into public.wh_kv(company_id, k, v, ver) values
    (cid, 'rolls_v1', jsonb_build_array(
       jsonb_build_object('id','dw1','src','roll','roll',(base)::text,'machine','Loom-1','order','DEMO AGRO D-101(01)','file','D-101','sf','01','size','90','gsm','80','meter',500,'gpw',41,'core',1,'phy',40,'date',to_char(current_date,'YYYY-MM-DD')),
       jsonb_build_object('id','dw2','src','roll','roll',(base+1)::text,'machine','Loom-2','order','DEMO CEMENT D-102(01)','file','D-102','sf','01','size','60','gsm','75','meter',600,'gpw',28,'core',1,'phy',27,'date',to_char(current_date,'YYYY-MM-DD')))::text,
     nextval('public.wh_kv_seq')),
    (cid, 'orders_v1', jsonb_build_array(
       jsonb_build_object('id','do1','orderNo','DEMO AGRO D-101(01)','fileNo','D-101','sfNo','01','size','90','gsm','80','colour','WHITE'))::text,
     nextval('public.wh_kv_seq')),
    (cid, 'meta_v1', jsonb_build_object('company','DEMO WEAVERS PVT LTD','coFrom','DEMO WEAVERS PVT LTD','seq',base+3)::text, nextval('public.wh_kv_seq'));
  perform set_config('sk.module', 'cutting', true);
  insert into public.comsyn_state(company_id, k, v) values (cid, 'comsyn_ord_v1', jsonb_build_array(
     jsonb_build_object('id','dc1','labels',jsonb_build_object('of_order_no','Order No.','of_file_no','File No.','of_sf_no','Sf No.','of_bag_size','Bag Size','of_gsm','GSM','of_order_qty','Order Qty.'),
       'vals',jsonb_build_object('of_order_no','DEMO AGRO','of_file_no','D-101','of_sf_no','01','of_bag_size','56x90','of_gsm','80','of_order_qty','20000')))::text);
  perform set_config('sk.module', '', true);
end $$;

create or replace function public.sk_platform_demo_reset(p_company uuid) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles := private.sk_platform_or_fail(); c public.companies;
begin
  select * into c from public.companies where id = p_company;
  if c.id is null or c.kind <> 'demo' then raise exception 'ONLY_DEMO_COMPANIES'; end if;
  delete from public.loom_versions where company_id = c.id;
  delete from public.loom_state where company_id = c.id;
  delete from public.wh_kv where company_id = c.id;
  delete from public.comsyn_state where company_id = c.id;
  delete from public.comsyn_records where company_id = c.id;
  delete from public.orders where company_id = c.id;  delete from public.rolls where company_id = c.id;
  delete from public.loom_production where company_id = c.id; delete from public.cutting_entries where company_id = c.id;
  delete from public.roll_reserved where company_id = c.id; delete from public.roll_series where company_id = c.id;
  perform private.sk_demo_fill(c.id);
  update public.companies set settings = jsonb_set(settings, '{brand}', coalesce(settings->'brand', '{}') || '{"name":"DEMO WEAVERS PVT LTD"}'::jsonb)
   where id = c.id;
  perform private.sk_audit(me.company_id, 'settings', 'companies', c.id::text, 'Demo company ' || c.code || ' reset with sample data', 'restore', null);
  return json_build_object('ok', true);
end $$;

-- ---------- grants ----------
do $$ declare f text; begin
  foreach f in array array['sk_brand_get()', 'sk_brand_save(jsonb, boolean)', 'sk_platform_companies()', 'sk_platform_company_save(jsonb)',
                           'sk_platform_invoice_add(uuid, integer, numeric, text, boolean)', 'sk_platform_invoices(uuid)',
                           'sk_platform_invoice_paid(bigint, boolean)', 'sk_platform_seller()', 'sk_platform_seller_save(jsonb)',
                           'sk_company_export()', 'sk_platform_demo_reset(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
revoke all on function public.sk_platform_prepare_owner(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.sk_platform_prepare_owner(uuid, uuid, text, text) to service_role;
revoke all on function private.sk_platform_or_fail(), private.sk_brand_clean(jsonb), private.sk_demo_fill(uuid) from public, anon, authenticated;
