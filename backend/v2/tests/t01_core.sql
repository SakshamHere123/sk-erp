-- Security tests for 01_core_auth.sql. Each check prints PASS/FAIL.
\set QUIET on
\pset tuples_only on
\pset format unaligned
create temp table _res(name text, ok boolean, info text);
grant all on _res to authenticated, anon, service_role;

-- fixtures (as superuser)
insert into auth.users(id,email) values
 ('00000000-0000-0000-0000-00000000a001','owner.a@x'),('00000000-0000-0000-0000-00000000a002','admin.a@x'),
 ('00000000-0000-0000-0000-00000000a003','admin2.a@x'),('00000000-0000-0000-0000-00000000a004','user.a@x'),
 ('00000000-0000-0000-0000-00000000b001','owner.b@x');
insert into companies(id,code,name,modules) values
 ('10000000-0000-0000-0000-00000000000a','compa','Company A','{loom,warehouse,cutting}'),
 ('10000000-0000-0000-0000-00000000000b','compb','Company B','{loom}');
insert into profiles(id,company_id,login_id,name,role) values
 ('00000000-0000-0000-0000-00000000a001','10000000-0000-0000-0000-00000000000a','owner','Owner A','owner'),
 ('00000000-0000-0000-0000-00000000a002','10000000-0000-0000-0000-00000000000a','admin','Admin A','admin'),
 ('00000000-0000-0000-0000-00000000a003','10000000-0000-0000-0000-00000000000a','admin2','Admin2 A','admin'),
 ('00000000-0000-0000-0000-00000000a004','10000000-0000-0000-0000-00000000000a','worker','Worker A','user'),
 ('00000000-0000-0000-0000-00000000b001','10000000-0000-0000-0000-00000000000b','owner','Owner B','owner');
insert into user_rights(user_id,module,tabs,can_edit,can_delete) values
 ('00000000-0000-0000-0000-00000000a004','loom','{board}',false,false);

create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', uid, false); end $$;

-- ---------- worker (user role, loom view only) ----------
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
insert into _res select 'worker sees only own company people', (select count(*) from profiles)=4 and not exists(select 1 from profiles where login_id='owner' and name='Owner B'), (select string_agg(name,',') from profiles);
insert into _res select 'worker cannot see other company', not exists(select 1 from companies where code='compb'), '';
insert into _res select 'worker: loom view yes', private.sk_can('loom','view'), '';
insert into _res select 'worker: loom edit no (B3)', not private.sk_can('loom','edit'), '';
insert into _res select 'worker: warehouse view no', not private.sk_can('warehouse','view'), '';
do $$ begin perform sk_users_list(); insert into _res values('worker cannot list users',false,''); exception when others then insert into _res values('worker cannot list users',true,sqlerrm); end $$;
do $$ begin update profiles set role='owner' where id=auth.uid(); insert into _res values('worker cannot change own role (direct write)', (select role from profiles where id=auth.uid())='user',''); exception when others then insert into _res values('worker cannot change own role (direct write)',true,sqlerrm); end $$;
do $$ begin insert into user_rights values(auth.uid(),'warehouse','{}',true,true); insert into _res values('worker cannot grant self rights',false,''); exception when others then insert into _res values('worker cannot grant self rights',true,sqlerrm); end $$;
do $$ begin perform private.sk_need('loom','edit'); insert into _res values('sk_need raises NO_PERMISSION',false,''); exception when others then insert into _res values('sk_need raises NO_PERMISSION', sqlerrm like 'NO_PERMISSION%', sqlerrm); end $$;
insert into _res select 'session returns rights', (sk_session('loom')->'rights'->'loom'->>'edit')='false', sk_session()::text;

-- ---------- admin ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a002');
insert into _res select 'admin can list users', json_array_length(sk_users_list())=4, '';
do $$ begin perform sk_user_update('00000000-0000-0000-0000-00000000a004', null, null, '{"loom":{"tabs":[],"edit":true,"delete":false},"bogus":{"edit":true}}'); insert into _res values('admin updates a user''s rights', (select can_edit from user_rights where user_id='00000000-0000-0000-0000-00000000a004' and module='loom') and not exists(select 1 from user_rights where module not in ('loom','warehouse','cutting')),''); exception when others then insert into _res values('admin updates a user''s rights',false,sqlerrm); end $$;
do $$ begin perform sk_user_block('00000000-0000-0000-0000-00000000a003', true); insert into _res values('admin cannot block another admin (B5)',false,''); exception when others then insert into _res values('admin cannot block another admin (B5)',true,sqlerrm); end $$;
do $$ begin perform sk_user_block('00000000-0000-0000-0000-00000000a001', true); insert into _res values('admin cannot block owner',false,''); exception when others then insert into _res values('admin cannot block owner',true,sqlerrm); end $$;
do $$ begin perform sk_user_update('00000000-0000-0000-0000-00000000a004', null, 'admin', null); insert into _res values('admin cannot make admins',false,''); exception when others then insert into _res values('admin cannot make admins',true,sqlerrm); end $$;
do $$ begin perform sk_user_block('00000000-0000-0000-0000-00000000a002', true); insert into _res values('admin cannot block self',false,''); exception when others then insert into _res values('admin cannot block self',true,sqlerrm); end $$;
do $$ begin perform sk_user_update('00000000-0000-0000-0000-00000000b001', 'hacked', null, null); insert into _res values('admin cannot touch other company',false,''); exception when others then insert into _res values('admin cannot touch other company',true,sqlerrm); end $$;

-- ---------- owner ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
do $$ begin perform sk_user_block('00000000-0000-0000-0000-00000000a003', true); insert into _res values('owner can block an admin', (select blocked from profiles where id='00000000-0000-0000-0000-00000000a003'),''); exception when others then insert into _res values('owner can block an admin',false,sqlerrm); end $$;

-- ---------- blocked admin ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a003');
insert into _res select 'blocked person has no rights', not private.sk_can('loom','view') and private.sk_me() is not distinct from null, '';
do $$ begin perform sk_session(); insert into _res values('blocked person: session refused',false,''); exception when others then insert into _res values('blocked person: session refused', sqlerrm='BLOCKED', sqlerrm); end $$;

-- ---------- company stopped ----------
reset role;
update companies set status='stopped' where code='compa';
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
insert into _res select 'stopped company: owner loses access', not private.sk_can('loom','view'), '';
do $$ begin perform sk_session(); insert into _res values('stopped company: session refused',false,''); exception when others then insert into _res values('stopped company: session refused', sqlerrm='COMPANY_STOPPED', sqlerrm); end $$;
reset role;
update companies set status='active', valid_till=current_date-1 where code='compa';
set role authenticated;
do $$ begin perform sk_session(); insert into _res values('expired licence: session refused',false,''); exception when others then insert into _res values('expired licence: session refused', sqlerrm='LICENCE_EXPIRED', sqlerrm); end $$;
reset role;
update companies set valid_till=null where code='compa';

-- ---------- company B owner only has loom ----------
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000b001');
insert into _res select 'module outside plan refused even for owner', private.sk_can('loom','edit') and not private.sk_can('cutting','view'), '';
insert into _res select 'company B sees only itself', (select count(*) from profiles)=1 and (select count(*) from user_rights)=0, '';

-- ---------- signed out ----------
reset role; set role anon;
do $$ begin perform count(*) from profiles; insert into _res values('signed-out cannot read people',false,''); exception when others then insert into _res values('signed-out cannot read people',true,sqlerrm); end $$;
do $$ begin perform sk_session(); insert into _res values('signed-out cannot get a session',false,''); exception when others then insert into _res values('signed-out cannot get a session',true,sqlerrm); end $$;
insert into _res select 'login email helper works', sk_login_email(' SKENT ','Sparsh')='sparsh.skent@users.skerp.app', '';

-- ---------- service-role helpers ----------
reset role; set role authenticated;
do $$ begin perform sk_admin_prepare_user('00000000-0000-0000-0000-00000000a001','x','X','user'); insert into _res values('browser cannot call service-only helpers',false,''); exception when others then insert into _res values('browser cannot call service-only helpers',true,sqlerrm); end $$;
reset role; set role service_role;
insert into _res select 'prepare user returns hidden email', (sk_admin_prepare_user('00000000-0000-0000-0000-00000000a001','New.Guy','New Guy','user')->>'email')='new.guy.compa@users.skerp.app', '';
do $$ begin perform sk_admin_prepare_user('00000000-0000-0000-0000-00000000a002','bossy','B','admin'); insert into _res values('admin cannot create admins',false,''); exception when others then insert into _res values('admin cannot create admins', sqlerrm='ONLY_OWNER_MAKES_ADMINS', sqlerrm); end $$;
do $$ begin perform sk_admin_prepare_user('00000000-0000-0000-0000-00000000a001','worker','W','user'); insert into _res values('duplicate login id refused',false,''); exception when others then insert into _res values('duplicate login id refused', sqlerrm='LOGIN_ID_TAKEN', sqlerrm); end $$;
reset role; update companies set users_limit=4 where code='compa'; set role service_role;
do $$ begin perform sk_admin_prepare_user('00000000-0000-0000-0000-00000000a001','fifth','F','user'); insert into _res values('user limit enforced',false,''); exception when others then insert into _res values('user limit enforced', sqlerrm='USER_LIMIT_REACHED', sqlerrm); end $$;
reset role;

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  -> '||coalesce(info,'') end from _res;
select (select count(*) from _res)||' checks, '||(select count(*) from _res where not coalesce(ok,false))||' failed';
