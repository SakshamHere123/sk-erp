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
insert into fin_years values ('10000000-0000-0000-0000-00000000000a', date_trunc('year',current_date)::date, (date_trunc('year',current_date)+interval '1 year -1 day')::date);

create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', uid, false); end $$;
set role authenticated;

-- ---------- Loom ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
insert into _res select 'worker loom_login returns app rights', (loom_login('dev1','ua',null,'phone')->'rights'->>'_edit')='true', '';
insert into _res select 'worker saves loom state', loom_set_state('app','{"ROLLS":[{"no":"1000001"}]}'::jsonb)=1, '';
insert into _res select 'conflict: stale base_ver refused', true, '';
do $$ begin perform loom_set_state('app','{"x":1}'::jsonb, 0); update _res set ok=false, info='saved over newer' where name='conflict: stale base_ver refused'; exception when others then update _res set info=sqlerrm where name='conflict: stale base_ver refused'; end $$;
insert into _res select 'correct base_ver saves', loom_set_state('app','{"ROLLS":[{"no":"1000001"}],"x":2}'::jsonb, 1)=2, '';
insert into _res select 'roll lookup inside company', (loom_roll('app','1000001')->>'no')='1000001', '';
insert into _res select 'no location stored without consent (B11)', (loom_loc_log('dev1',1,2,'x')->>'reason')='no_consent', '';
do $$ begin perform loom_dev_list(); insert into _res values('worker cannot list devices',false,''); exception when others then insert into _res values('worker cannot list devices',true,sqlerrm); end $$;

select pg_temp.as_user('00000000-0000-0000-0000-00000000a005');
insert into _res select 'viewer can read loom state', (loom_get_state('app')->>'ver')='2', '';
do $$ begin perform loom_set_state('app','{"hacked":1}'::jsonb); insert into _res values('viewer cannot save loom (B3)',false,''); exception when others then insert into _res values('viewer cannot save loom (B3)', sqlerrm like 'NO_PERMISSION%', sqlerrm); end $$;
do $$ begin perform wh_kv_ver(); insert into _res values('viewer has no warehouse',false,''); exception when others then insert into _res values('viewer has no warehouse', sqlerrm like 'NO_PERMISSION%', sqlerrm); end $$;
do $$ begin perform comsyn_get_state(); insert into _res values('viewer has no cutting',false,''); exception when others then insert into _res values('viewer has no cutting', sqlerrm like 'NO_PERMISSION%', sqlerrm); end $$;

-- ---------- company B cannot see company A ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000b001');
insert into _res select 'company B sees empty loom state', (loom_get_state('app')->>'ver')='0', '';
insert into _res select 'company B roll lookup finds nothing', loom_roll('app','1000001') is null, '';
insert into _res select 'company B has its own state', loom_set_state('app','{"b":1}'::jsonb)=1, '';
reset role;
insert into _res select 'company A data untouched by B', (select v->>'x' from loom_state where company_id='10000000-0000-0000-0000-00000000000a')='2', '';
set role authenticated;

-- ---------- Warehouse ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
insert into _res select 'worker puts warehouse rolls', wh_kv_put('rolls_v1','[{"roll":"1000001","meter":500}]') > 0, '';
insert into _res select 'cutting can find warehouse roll', (wh_roll_find('1000001')->>'meter')='500', '';
do $$ begin perform wh_kv_del('rolls_v1'); insert into _res values('worker without delete right cannot delete (B3)',false,''); exception when others then insert into _res values('worker without delete right cannot delete (B3)', sqlerrm like 'NO_PERMISSION%', sqlerrm); end $$;
select pg_temp.as_user('00000000-0000-0000-0000-00000000b001');
insert into _res select 'company B cannot find A''s roll', wh_roll_find('1000001') is null, '';
insert into _res select 'company B warehouse version separate', wh_kv_ver()=0, '';

-- ---------- Cutting ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
insert into _res select 'cutting heartbeat with session', (comsyn_heartbeat('sid1','dev1','Mozilla Android','Surat')->>'ok')='true', '';
insert into _res select 'loom heartbeat', (loom_heartbeat('s','dev1')->>'ok')='true', '';
insert into _res select 'cutting login shape', (comsyn_login('d1')->>'can_delete')='true', '';
insert into _res select 'cutting record upsert', (comsyn_rec_upsert('[{"id":"r1","x":1}]')->>'n')='1', '';
insert into _res select 'cutting records since', json_array_length(comsyn_rec_since(null,500))=1, '';
insert into _res select 'cutting delete allowed with right', (comsyn_rec_delete('["r1"]')->>'n')='1', '';
insert into _res select 'cutting audit add', (comsyn_audit_add('[{"a":"save","pn":"entry"}]')->>'ok')='true', '';
insert into _res select 'errors logged per company', (comsyn_err_log('boom')->>'ok')='true', '';
select pg_temp.as_user('00000000-0000-0000-0000-00000000b001');
insert into _res select 'company B sees no A records', json_array_length(comsyn_rec_since(null,500))=0, '';
insert into _res select 'company B sees no A errors', json_array_length(comsyn_err_list(60))=0, '';

-- ---------- financial years (C9) ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
do $$ begin perform sk_fy_delete(date_trunc('year',current_date)::date); insert into _res values('current FY cannot be deleted',false,''); exception when others then insert into _res values('current FY cannot be deleted', sqlerrm='CURRENT_FY', sqlerrm); end $$;
do $$ begin perform sk_fy_save(date_trunc('year',current_date)::date + 10, date_trunc('year',current_date)::date + 400); insert into _res values('overlapping FY refused',false,''); exception when others then insert into _res values('overlapping FY refused', sqlerrm='FY_OVERLAP', sqlerrm); end $$;
insert into _res select 'owner adds next FY', json_array_length(sk_fy_save((date_trunc('year',current_date)+interval '1 year')::date, (date_trunc('year',current_date)+interval '2 year -1 day')::date))=2, '';

-- ---------- consent then location ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a004');
insert into _res select 'consent recorded', (sk_set_location_consent(true)->>'ok')='true', '';
insert into _res select 'location stored after consent', (loom_loc_log('dev1',1,2,'x')->>'ok')='true', '';

-- ---------- agent push ----------
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
insert into _res select 'admin sets agent token', (loom_conn_set_token('live','a-very-long-secret-token-123456')->>'ok')='true', '';
reset role; set role anon;
do $$ begin perform loom_conn_push('compa','live','{"m":1}','wrong-token'); insert into _res values('agent with wrong token refused',false,''); exception when others then insert into _res values('agent with wrong token refused', sqlerrm='BAD_TOKEN', sqlerrm); end $$;
insert into _res select 'agent with right token accepted', (loom_conn_push('compa','live','{"m":1}','a-very-long-secret-token-123456')->>'ok')='true', '';
do $$ begin perform loom_get_state('app'); insert into _res values('signed-out cannot read loom',false,''); exception when others then insert into _res values('signed-out cannot read loom',true,sqlerrm); end $$;
do $$ begin perform wh_roll_find('1000001'); insert into _res values('signed-out cannot look up rolls',false,''); exception when others then insert into _res values('signed-out cannot look up rolls',true,sqlerrm); end $$;
do $$ begin perform loom_roll('app','1000001'); insert into _res values('signed-out cannot read loom rolls',false,''); exception when others then insert into _res values('signed-out cannot read loom rolls',true,sqlerrm); end $$;
do $$ begin perform count(*) from loom_state; insert into _res values('signed-out cannot read tables',false,''); exception when others then insert into _res values('signed-out cannot read tables',true,sqlerrm); end $$;
reset role; set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000a001');
insert into _res select 'owner reads agent data', (loom_conn_get('live')->'payload'->>'m')='1', '';
do $$ begin perform count(*) from wh_kv; insert into _res values('signed-in cannot read tables directly',false,''); exception when others then insert into _res values('signed-in cannot read tables directly',true,sqlerrm); end $$;
reset role;

select case when ok then 'PASS ' else 'FAIL ' end || name || case when ok then '' else '  -> '||coalesce(info,'') end from _res;
select (select count(*) from _res)||' checks, '||(select count(*) from _res where not coalesce(ok,false))||' failed';
