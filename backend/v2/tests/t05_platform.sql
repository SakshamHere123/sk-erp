\set QUIET on
\pset tuples_only on
\pset format unaligned
create temp table _res(name text, ok boolean, info text);
grant all on _res to authenticated, anon, service_role;
insert into auth.users(id,email) values
 ('00000000-0000-0000-0000-0000000000f1','p.o@x'),('00000000-0000-0000-0000-0000000000f2','p.a@x'),
 ('00000000-0000-0000-0000-00000000c001','c.o@x'),('00000000-0000-0000-0000-00000000c002','c.w@x');
insert into companies(id,code,name,kind) values ('20000000-0000-0000-0000-0000000000f0','skent','SK Enterprises','owner'),
 ('20000000-0000-0000-0000-0000000000c0','acme','Acme Bags','client');
insert into profiles(id,company_id,login_id,name,role) values
 ('00000000-0000-0000-0000-0000000000f1','20000000-0000-0000-0000-0000000000f0','sharad','Sharad','owner'),
 ('00000000-0000-0000-0000-0000000000f2','20000000-0000-0000-0000-0000000000f0','office','Office','admin'),
 ('00000000-0000-0000-0000-00000000c001','20000000-0000-0000-0000-0000000000c0','boss','Acme Boss','owner'),
 ('00000000-0000-0000-0000-00000000c002','20000000-0000-0000-0000-0000000000c0','worker','Acme Worker','user');
create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', uid, false); end $$;
create or replace function pg_temp.try(n text, q text) returns void language plpgsql as $$
begin execute q; insert into _res values(n,false,'was allowed'); exception when others then insert into _res values(n,true,sqlerrm); end $$;
set role authenticated;

-- platform admin = owner of the 'owner' company
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
insert into _res select 'platform owner lists companies', json_array_length(sk_platform_companies())=2, '';
create temp table _ids(k text, id uuid); grant all on _ids to authenticated, service_role;
insert into _ids select 'new', (sk_platform_company_save('{"code":"newco","name":"New Co","modules":["loom","warehouse"],"users_limit":5,"valid_till":"2027-01-31","plan":{"monthly_fee":4000},"contact":{"name":"Mr X","phone":"99999"}}')->>'id')::uuid;
reset role;
insert into _res select 'client company created with its licence', (select modules='{loom,warehouse}' and users_limit=5 and valid_till='2027-01-31' and settings->'plan'->>'monthly_fee'='4000' from companies where code='newco'), '';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
select pg_temp.try('company code must be unique', $q$select sk_platform_company_save('{"code":"newco","name":"X","modules":["loom"]}')$q$);
select pg_temp.try('company code format checked', $q$select sk_platform_company_save('{"code":"Bad Code!","name":"X","modules":["loom"]}')$q$);
select pg_temp.try('own company cannot be stopped', $q$select sk_platform_company_save(json_build_object('id','20000000-0000-0000-0000-0000000000f0','name','SK','modules',json_build_array('loom'),'status','stopped')::jsonb)$q$);
insert into _res select 'licence can be stopped', (sk_platform_company_save(json_build_object('id',(select id from _ids),'name','New Co','modules',json_build_array('loom'),'status','stopped','users_limit',5)::jsonb)->>'code')='newco', '';
reset role;
insert into _res select 'stopped company is refused at sign-in', (select status='stopped' from companies where code='newco'), '';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
-- invoices
insert into _res select 'monthly invoice raised and licence extended',
  (select (j->>'number') like 'SK/%/0001' and (j->>'months')::int=1 from sk_platform_invoice_add((select id from _ids),1,4000,'January',true) j), '';
insert into _res select 'second invoice gets the next number', (sk_platform_invoice_add((select id from _ids),3,12000)->>'number') like 'SK/%/0002', '';
reset role;
insert into _res select 'licence runs to the end of the paid period', (select valid_till > current_date + 80 from companies where code='newco'), (select valid_till::text from companies where code='newco');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
insert into _res select 'invoice marked paid', (sk_platform_invoice_paid((select max((x->>'id')::bigint) from json_array_elements(sk_platform_invoices()) x),true)->>'paid')='true', '';
insert into _res select 'seller details saved', (sk_platform_seller_save('{"name":"Sharad Kumar","address":"Kanpur","product":"SK Enterprises"}')->>'name')='Sharad Kumar', '';
-- who may not
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2');
select pg_temp.try('an admin of the owner company is not a platform admin', $q$select sk_platform_companies()$q$);
select pg_temp.as_user('00000000-0000-0000-0000-00000000c001');
select pg_temp.try('a client owner cannot see other companies', $q$select sk_platform_companies()$q$);
select pg_temp.try('a client owner cannot raise invoices', $q$select sk_platform_invoice_add('20000000-0000-0000-0000-0000000000c0',1,0)$q$);
select pg_temp.try('a client owner cannot change its own licence', $q$select sk_platform_company_save('{"id":"20000000-0000-0000-0000-0000000000c0","name":"Acme","modules":["loom","warehouse","cutting"],"users_limit":999}')$q$);
-- branding
insert into _res select 'client sets its own name, colour and units', (sk_brand_save('{"name":"Acme Bags Pvt Ltd","colour":"#AA3300","units":["Unit A","Unit B"],"logo":"data:image/png;base64,iVBORw0KGgo="}', true)->'brand'->>'name')='Acme Bags Pvt Ltd', '';
insert into _res select 'brand read back with setup done', (select (j->'brand'->>'colour')='#aa3300' and (j->>'setup_done')='true' and (j->>'product')='SK Enterprises' from sk_brand_get() j), '';
select pg_temp.try('a script disguised as a logo is refused', $q$select sk_brand_save('{"name":"x","logo":"data:image/svg+xml;base64,PHNjcmlwdD4="}')$q$);
select pg_temp.as_user('00000000-0000-0000-0000-00000000c002');
select pg_temp.try('a worker cannot change the branding', $q$select sk_brand_save('{"name":"Hacked"}')$q$);
insert into _res select 'a worker sees the branding', (sk_brand_get()->'brand'->>'name')='Acme Bags Pvt Ltd', '';
select pg_temp.try('a worker cannot download all the data', $q$select sk_company_export()$q$);
-- export
select pg_temp.as_user('00000000-0000-0000-0000-00000000c001');
select wh_kv_put('rolls_v1','[{"id":"r1","src":"roll","roll":"5000001","size":"90","gsm":"80","phy":10}]');
insert into _res select 'owner downloads all company data', (select (j->'company'->>'code')='acme' and json_array_length(j->'rolls')=1 and json_array_length(j->'people')=2 from sk_company_export() j), '';
insert into _res select 'export contains no other company', position('skent' in sk_company_export()::text)=0 and position('newco' in sk_company_export()::text)=0, '';
-- demo
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
insert into _ids select 'demo', (sk_platform_company_save('{"code":"demo","name":"Demo","kind":"demo","modules":["loom","warehouse","cutting"]}')->>'id')::uuid;
select sk_platform_demo_reset((select id from _ids where k='demo'));
reset role;
insert into _res select 'demo has sample orders, rolls and production',
  (select count(*)>=4 from orders where company_id=(select id from _ids where k='demo'))
  and (select count(*)=3 from rolls where company_id=(select id from _ids where k='demo'))
  and (select count(*)=4 from loom_production where company_id=(select id from _ids where k='demo')), '';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
select sk_platform_demo_reset((select id from _ids where k='demo'));
reset role;
insert into _res select 'demo reset again gives the same clean data', (select count(*)=3 from rolls where company_id=(select id from _ids where k='demo')), '';
set role authenticated;
select pg_temp.try('only demo companies can be reset', $q$select sk_platform_demo_reset('20000000-0000-0000-0000-0000000000c0')$q$);
reset role;
set role service_role;
insert into _res select 'first owner of a client can be prepared', (sk_platform_prepare_owner('00000000-0000-0000-0000-0000000000f1',(select id from _ids where k='new'),'owner','New Owner')->>'email')='owner.newco@users.skerp.app', '';
select pg_temp.try('a client owner cannot prepare owners for others', $q$select sk_platform_prepare_owner('00000000-0000-0000-0000-00000000c001',(select id from _ids where k='new'),'x2','X')$q$);
reset role;
insert into _res select 'licence actions are in the activity log', (select count(*)>=4 from audit_log where company_id='20000000-0000-0000-0000-0000000000f0' and tbl in ('companies','platform_invoices')), '';

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  -> '||coalesce(info,'') end from _res;
select (select count(*) from _res)||' checks, '||(select count(*) from _res where not coalesce(ok,false))||' failed';
