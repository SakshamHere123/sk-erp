\set QUIET on
\pset tuples_only on
\pset format unaligned
create temp table _res(name text, ok boolean, info text);
grant all on _res to authenticated, anon, service_role;

insert into auth.users(id,email) values
 ('00000000-0000-0000-0000-00000000a001','o.a@x'),('00000000-0000-0000-0000-00000000a004','w.a@x'),('00000000-0000-0000-0000-00000000b001','o.b@x');
insert into companies(id,code,name) values ('10000000-0000-0000-0000-00000000000a','compa','Company A'),('10000000-0000-0000-0000-00000000000b','compb','Company B');
insert into profiles(id,company_id,login_id,name,role) values
 ('00000000-0000-0000-0000-00000000a001','10000000-0000-0000-0000-00000000000a','owner','Owner A','owner'),
 ('00000000-0000-0000-0000-00000000a004','10000000-0000-0000-0000-00000000000a','worker','Worker A','user'),
 ('00000000-0000-0000-0000-00000000b001','10000000-0000-0000-0000-00000000000b','owner','Owner B','owner');
insert into user_rights values ('00000000-0000-0000-0000-00000000a004','loom','{}',true,false),('00000000-0000-0000-0000-00000000a004','warehouse','{}',true,false);

create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', uid, false); end $$;
create or replace function pg_temp.try(n text, q text) returns void language plpgsql as $$
begin execute q; insert into _res values(n,false,'was allowed'); exception when others then insert into _res values(n,true,sqlerrm); end $$;
create or replace function pg_temp.cnt() returns int language sql as $$ select count(*)::int from audit_log $$;
grant execute on function pg_temp.cnt() to authenticated;
create temp table _n(v int); grant all on _n to authenticated;

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
select loom_set_state('app', '{"ENTRIES":[{"id":1,"party":"OLAN","file":"E-1(01)","size":90,"gsm":80,"qty":100,"colour":"WHITE"}],
  "ROLLS":[{"id":1,"no":"1000001","loom":"3","size":90,"gsm0":80,"t":1766300000000}],"LOOMS":[{"no":"1"},{"no":"2"}],"REMARK":{}}'::jsonb);
reset role;
insert into _res select 'new order logged as add by the worker',
  exists(select 1 from audit_log where tbl='orders' and action='add' and user_name='Worker A' and module='loom' and label like 'Order E-1 (01) OLAN%'), '';
insert into _res select 'new roll logged', exists(select 1 from audit_log where tbl='rolls' and action='add' and label='Roll 1000001' and module='loom'), '';
insert into _n select pg_temp.cnt();
set role authenticated;
select loom_set_state('app', jsonb_set((loom_get_state('app')->'v')::jsonb, '{ENTRIES,0,colour}', '"RED"'));
reset role;
insert into _res select 'edit logged with old and new value',
  exists(select 1 from audit_log where tbl='orders' and action='edit' and changes->'colour'=jsonb_build_array('WHITE','RED')), '';
insert into _res select 'only the edit was logged (no noise from the rest)', pg_temp.cnt()-(select v from _n)=1, (pg_temp.cnt()-(select v from _n))::text;
truncate _n; insert into _n select pg_temp.cnt();
set role authenticated;
select loom_set_state('app', jsonb_set((loom_get_state('app')->'v')::jsonb, '{REMARK}', '{"x":"note"}'));
reset role;
insert into _res select 'a save that changes nothing important adds nothing', pg_temp.cnt()=(select v from _n), '';
set role authenticated;
select loom_set_state('app', jsonb_set((loom_get_state('app')->'v')::jsonb, '{LOOMS}', '[{"no":"1"},{"no":"2"},{"no":"3"}]'));
reset role;
insert into _res select 'master list change logged as a setting', exists(select 1 from audit_log where tbl='settings' and label='Loom Planning setting: LOOMS'), '';

-- Warehouse receives the roll
set role authenticated;
select wh_kv_put('rolls_v1','[{"id":"w1","src":"roll","roll":"1000001","machine":"Loom-3","size":"90","gsm":"80","meter":500,"gpw":51,"core":1,"phy":50,"date":"2026-12-20"}]');
select wh_kv_put('meta_v1','{"company":"SK","depts":"A"}');
select wh_kv_put('meta_v1','{"company":"SK Ent","depts":"A"}');
reset role;
insert into _res select 'warehouse receipt logged under Warehouse with weights',
  exists(select 1 from audit_log where tbl='rolls' and module='warehouse' and action='edit' and changes ? 'net_kg' and changes->'status'=jsonb_build_array('made','in_stock')), '';
insert into _res select 'warehouse setting change logged with old and new',
  exists(select 1 from audit_log where module='warehouse' and tbl='settings' and changes->'company'=jsonb_build_array('SK','SK Ent')), '';

-- people and rights
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
select sk_user_update('00000000-0000-0000-0000-00000000a004','Worker A','user','{"loom":{"tabs":[],"edit":true,"delete":true}}');
reset role;
insert into _res select 'rights change logged with the owner as the person',
  exists(select 1 from audit_log where module='users' and user_name='Owner A' and label='Rights of worker for loom' and changes ? 'can_delete'), '';
set role service_role;
select sk_admin_log('00000000-0000-0000-0000-00000000a001','00000000-0000-0000-0000-00000000a004','reset_password');
reset role;
insert into _res select 'password reset logged with the admin''s name',
  exists(select 1 from audit_log where action='password' and user_name='Owner A' and label like 'User worker%'), '';

-- nobody can change the log
select pg_temp.try('log rows cannot be edited (even by the database owner)', $q$update audit_log set user_name='x'$q$);
select pg_temp.try('log rows cannot be deleted', $q$delete from audit_log$q$);
select pg_temp.try('log cannot be emptied', $q$truncate audit_log$q$);
set role authenticated;
select pg_temp.try('signed-in users cannot read the table directly', $q$select count(*) from audit_log$q$);
select pg_temp.try('signed-in users cannot write to it', $q$insert into audit_log(company_id,module,tbl,action) values ('10000000-0000-0000-0000-00000000000a','x','x','add')$q$);

-- reading
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
select pg_temp.try('a worker cannot open the Activity Log', $q$select sk_audit_list()$q$);
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
insert into _res select 'owner sees the log, newest first', (select json_array_length(j)>5 and (j->0->>'id')::bigint>(j->1->>'id')::bigint from sk_audit_list() j), '';
insert into _res select 'filter by module', (select bool_and(x->>'module'='warehouse') and count(*)>0 from json_array_elements(sk_audit_list(null,null,null,'warehouse')) x), '';
insert into _res select 'filter by person', (select bool_and(x->>'user_name'='Worker A') and count(*)>0 from json_array_elements(sk_audit_list(null,null,'00000000-0000-0000-0000-00000000a004')) x), '';
insert into _res select 'search text', (select count(*)>0 from json_array_elements(sk_audit_list(null,null,null,null,'1000001')) x), '';
insert into _res select 'date filter (tomorrow on: nothing)', json_array_length(sk_audit_list(current_date+1)) = 0, '';
select pg_temp.try('owner cannot remove log rows newer than a year', $q$select sk_audit_purge(current_date)$q$);
select pg_temp.as_user('00000000-0000-0000-0000-00000000b001');
insert into _res select 'other company sees none of company A''s entries', (select count(*)=0 from json_array_elements(sk_audit_list()) x where x->>'label' not like 'User owner (Owner B)%'), sk_audit_list()::text;

-- Loom version history
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
insert into _res select 'a copy of the Loom data was kept', json_array_length(sk_loom_versions())=1, sk_loom_versions()::text;
insert into _res select 'only one copy per 10 minutes', (select count(*)=1 from json_array_elements(sk_loom_versions())), '';
reset role;
create temp table _vid(id bigint); grant all on _vid to authenticated;
insert into _vid select id from loom_versions limit 1;
set role authenticated;
select loom_set_state('app', (loom_get_state('app')->'v')::jsonb || '{"ENTRIES":[]}'::jsonb);
insert into _res select 'orders gone after the entry was removed', (select count(*)=0 from orders where source='loom'), '';
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
select pg_temp.try('a worker cannot restore a version', $q$select sk_loom_version_restore((select id from _vid))$q$);
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
select sk_loom_version_restore((select id from _vid));
insert into _res select 'restore brings the old data back (orders table too)', (select count(*)=1 from orders where source='loom'), '';
insert into _res select 'the data from before the restore was kept too', (select count(*)=1 from json_array_elements(sk_loom_versions()) x where x->>'reason'='before restore'), '';
reset role;
insert into _res select 'restore logged', exists(select 1 from audit_log where action='restore' and user_name='Owner A'), '';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000b001');
select pg_temp.try('other company cannot restore it', $q$select sk_loom_version_restore((select id from _vid))$q$);
reset role;

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  -> '||coalesce(info,'') end from _res;
select (select count(*) from _res)||' checks, '||(select count(*) from _res where not coalesce(ok,false))||' failed';
