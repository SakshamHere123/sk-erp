\set QUIET on
\pset tuples_only on
\pset format unaligned
create temp table _res(name text, ok boolean, info text);
grant all on _res to authenticated, anon, service_role;

insert into auth.users(id,email) values
 ('00000000-0000-0000-0000-00000000a001','o.a@x'),('00000000-0000-0000-0000-00000000a004','w.a@x'),
 ('00000000-0000-0000-0000-00000000a005','v.a@x'),('00000000-0000-0000-0000-00000000b001','o.b@x');
insert into companies(id,code,name) values
 ('10000000-0000-0000-0000-00000000000a','compa','Company A'),('10000000-0000-0000-0000-00000000000b','compb','Company B');
insert into profiles(id,company_id,login_id,name,role) values
 ('00000000-0000-0000-0000-00000000a001','10000000-0000-0000-0000-00000000000a','owner','Owner A','owner'),
 ('00000000-0000-0000-0000-00000000a004','10000000-0000-0000-0000-00000000000a','worker','Worker A','user'),
 ('00000000-0000-0000-0000-00000000a005','10000000-0000-0000-0000-00000000000a','viewer','Viewer A','user'),
 ('00000000-0000-0000-0000-00000000b001','10000000-0000-0000-0000-00000000000b','owner','Owner B','owner');
insert into user_rights values
 ('00000000-0000-0000-0000-00000000a004','loom','{}',true,false),
 ('00000000-0000-0000-0000-00000000a004','warehouse','{}',true,false),
 ('00000000-0000-0000-0000-00000000a004','cutting','{}',true,true),
 ('00000000-0000-0000-0000-00000000a005','loom','{board}',false,false);

create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', uid, false); end $$;
create or replace function pg_temp.try(n text, q text) returns void language plpgsql as $$
begin execute q; insert into _res values(n,false,'was allowed'); exception when others then insert into _res values(n,true,sqlerrm); end $$;
set role authenticated;

-- ---------- Loom saves → orders, rolls, production ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
select loom_set_state('app', '{
  "ENTRIES":[{"id":1,"party":"OLAN","file":"E-10207(01)","size":90,"gsm":80,"qty":1000,"act":1050,"colour":"WHITE","planned":true}],
  "ROLLS":[{"id":1,"no":"1000001","loom":"3","order":"OLAN E-10207(01) 90/80","size":90,"gsm0":80,"parts":1,"t":1766300000000},
           {"id":2,"no":"1000002","loom":"3","order":"OLAN E-10207(01) 90/80","size":90,"gsm0":80,"parts":1,"t":1766300001000}],
  "JOBS":{"3":{"order":"OLAN E-10207(01) 90/80","log":[{"t":1766300000000,"q":200,"m":200,"l":1,"u":"WORKER"},{"t":1766300100000,"q":150,"m":150,"l":1,"u":"WORKER"}]}},
  "LOOMS":[{"no":"1"},{"no":"2"},{"no":"3"}]}'::jsonb);
insert into _res select 'loom entry becomes an order (file + SF split)',
  (select file_no='E-10207' and sf_no='01' and party='OLAN' and qty_mtr=1050 and status='planned' from orders where source='loom'), '';
insert into _res select 'loom rolls become roll rows', (select count(*)=2 from rolls where status='made'), '';
insert into _res select 'loom production becomes rows', (select count(*)=2 and sum(mtr)=350 from loom_production), '';
insert into _res select 'roll series moved past loom rolls', sk_roll_peek()::bigint>=1000003, '';

-- ---------- Loom delete right on the server ----------
select pg_temp.try('worker without delete right cannot remove a roll',
  $q$select loom_set_state('app', (loom_get_state('app')->'v')::jsonb || '{"ROLLS":[{"id":1,"no":"1000001"}]}'::jsonb)$q$);
select pg_temp.try('worker without delete right cannot remove a planning entry',
  $q$select loom_set_state('app', ((loom_get_state('app')->'v')::jsonb || '{"ENTRIES":[]}'::jsonb))$q$);
insert into _res select 'worker can still edit an entry',
  loom_set_state('app', jsonb_set((loom_get_state('app')->'v')::jsonb, '{ENTRIES,0,colour}', '"RED"')) > 0, '';
insert into _res select 'edit shows in Order Master', (select colour='RED' from orders where source='loom'), '';
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
insert into _res select 'owner can remove a roll',
  loom_set_state('app', (loom_get_state('app')->'v')::jsonb || '{"ROLLS":[{"id":1,"no":"1000001","loom":"3","size":90,"gsm0":80,"t":1766300000000}]}'::jsonb) > 0, '';
insert into _res select 'removed roll row is gone', (select count(*)=0 from rolls where roll_no='1000002'), '';

-- ---------- one roll series ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
insert into _res select 'loom reserves 2 numbers', (select json_array_length(sk_roll_next(2))=2), '';
insert into _res select 'reserved numbers are not given again', (select (sk_roll_next(1)->>0)::bigint >= 1000005), '';
insert into _res select 'warehouse cannot take a reserved number', (sk_roll_take('1000003')->>'changed')='true', '';
insert into _res select 'warehouse can take a free typed number', (sk_roll_take('2000000')->>'no')='2000000', '';
insert into _res select 'series jumps past it', sk_roll_peek()='2000001', '';
select pg_temp.try('worker cannot move the series', $q$select sk_roll_series_set(9000000)$q$);
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
select pg_temp.try('owner cannot move the series below a used number', $q$select sk_roll_series_set(1500000)$q$);
insert into _res select 'owner can move the series up', (sk_roll_series_set(2500000)->>'next')='2500000', '';

-- ---------- Warehouse receives the loom roll ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
select wh_kv_put('rolls_v1', '[{"id":"w1","src":"roll","roll":"1000001","machine":"Loom-3","order":"OLAN E-10207(01)","file":"E-10207","sf":"01","size":"90","gsm":"80","meter":510,"gpw":61.5,"core":1.5,"phy":60,"date":"2026-12-20"},
                             {"id":"w2","src":"lam","roll":"872454","machine":"Lamination Plant - 2","size":"90","gsm":"95","meter":480,"phy":55,"date":"2026-12-21"}]');
insert into _res select 'loom roll received: one row, in stock, weighed',
  (select count(*)=1 and min(status)='in_stock' and min(net_kg)=60 and min(meter)=510 and min(loom)='3' from rolls where kind='woven' and roll_no='1000001'), '';
insert into _res select 'lamination roll kept in its own series', (select count(*)=1 from rolls where kind='lam' and series='Lamination Plant - 2'), '';
insert into _res select 'lookup by roll number (C3)',
  (select (j->>'status')='in_stock' and (j->>'from_loom')='true' and (j->>'net_kg')::numeric=60 and (j->>'file_no')='E-10207' from sk_roll_lookup('1000001') j), '';
insert into _res select 'lookup of unknown roll is empty', sk_roll_lookup('99') is null, '';
select wh_kv_put('orders_v1', '[{"id":"o1","orderNo":"OLAN E-10207(01)","fileNo":"E-10207","sfNo":"01","size":"90","gsm":"80"}]');
insert into _res select 'warehouse order in Order Master', (select count(*)=1 from orders where source='warehouse'), '';

-- ---------- Cutting ----------
select comsyn_rec_upsert('[{"id":"c1","date":"2026-12-21","status":"started","rollCutStart":"2026-12-21T09:00:00Z",
   "meta":{"rollNo":"1000001","orderNo":"OLAN E-10207(01)","fileNo":"E-10207","sfNo":"01","machine":"GCL","operator":"SONU","shift":"A"},
   "summary":{"production":58,"length":500,"wastage":2,"pct":3.4}}]');
insert into _res select 'cutting entry becomes a row', (select production_kg=58 and operator='SONU' and entry_date='2026-12-21' from cutting_entries where id='c1'), '';
insert into _res select 'roll shows as cut', (select status='cut' from rolls where kind='woven' and roll_no='1000001'), '';
select comsyn_rec_delete('["c1"]');
insert into _res select 'deleting the cutting entry puts the roll back in stock', (select status='in_stock' from rolls where kind='woven' and roll_no='1000001'), '';
select comsyn_set_state('comsyn_ord_v1', '[{"id":"co1","labels":{"of_order_no":"Order No.","of_file_no":"File No.","of_bag_size":"Bag Size","of_gsm":"GSM"},"vals":{"of_order_no":"SML-1","of_file_no":"E-10207","of_bag_size":"90x110","of_gsm":"80"}}]');
insert into _res select 'cutting order in Order Master', (select bag_size='90x110' and file_no='E-10207' from orders where source='cutting'), '';
insert into _res select 'order search finds all three, Loom first',
  (select json_array_length(j)=3 and (j->0->>'source')='loom' from sk_orders_search('e-10207') j), '';
insert into _res select 'masters list the looms (C4)', (select json_array_length(sk_masters()->'looms')=3), '';

-- ---------- who can see what ----------
insert into _res select 'change feed written for all three areas', (select count(*)=3 from change_feed where area in ('loom','warehouse','cutting')), '';
select pg_temp.as_user('00000000-0000-0000-0000-00000000a005');
insert into _res select 'loom viewer can read rolls', (select count(*)>0 from rolls), '';
insert into _res select 'loom viewer sees no cutting entries', (select count(*)=0 from cutting_entries), '';
select pg_temp.try('viewer cannot write rolls directly', $q$insert into rolls(company_id,roll_no) values ('10000000-0000-0000-0000-00000000000a','1')$q$);
select pg_temp.try('viewer cannot reserve roll numbers', $q$select sk_roll_next(1)$q$);
select pg_temp.as_user('00000000-0000-0000-0000-00000000b001');
insert into _res select 'other company sees none of the rolls', (select count(*)=0 from rolls), '';
insert into _res select 'other company sees none of the orders', (select count(*)=0 from orders), '';
insert into _res select 'other company lookup is empty', sk_roll_lookup('1000001') is null, '';
insert into _res select 'other company has its own series', sk_roll_peek()='1000001', '';
reset role;
set role anon;
select pg_temp.as_user('');
select pg_temp.try('signed-out cannot read rolls', $q$select count(*) from rolls$q$);
reset role;
update user_rights set can_edit=false where user_id='00000000-0000-0000-0000-00000000a004' and module='loom';
insert into _res select 'rights change written to change feed', exists(select 1 from change_feed where area='users' and company_id='10000000-0000-0000-0000-00000000000a'), '';

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
insert into _res select 'odd data never blocks a save', loom_set_state('app', '{"ENTRIES":[{"id":1,"party":"OLAN","file":"E-10207(01)","due":"not a date","size":"abc"}],"ROLLS":"broken","JOBS":{"3":{"log":[{"t":"x"}]}}}'::jsonb) > 0, '';
reset role;
select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  -> '||coalesce(info,'') end from _res;
select (select count(*) from _res)||' checks, '||(select count(*) from _res where not coalesce(ok,false))||' failed';
