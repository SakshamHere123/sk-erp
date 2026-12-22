-- H4: find leftover test / junk entries in a company's data — READ ONLY, changes nothing.
--
-- Run in the Supabase SQL editor AFTER the live data has been moved (docs/MOVE_LIVE_DATA.md).
-- Put your company code in the first line below. Then delete what is really junk FROM THE APP SCREENS
-- (Loom Planning → Planning entry, Warehouse → Order Master / Roll Stock, Cutting → Records), not with SQL:
-- the screens keep the working data and the tables in step, and the Activity Log records who removed what.
-- (Deleting rows here would be undone at the next save, because these tables are rebuilt from the app data.)

with co as (select id from public.companies where code = 'sk-enterprises'),   -- <- your company code
o as (select o.* from public.orders o join co on co.id = o.company_id)
select 'order' as what, source, coalesce(order_no, '') as ref, coalesce(party, '') as party,
       case
         when coalesce(btrim(party), '') = '' and coalesce(btrim(order_no), '') = '' then 'no party and no order no.'
         when coalesce(btrim(party), '') ~* '^(test|demo|abc|xyz|asd|avs|qwe|aaa|zzz)\b' then 'party looks like a test name'
         when coalesce(order_no, '') ~* '(test|demo|dummy)' then 'order no. looks like a test'
         when coalesce(qty_mtr, 0) = 0 and coalesce(order_qty, 0) = 0 then 'no quantity'
         when size_cm is not null and (size_cm <= 0 or size_cm > 400) then 'size looks wrong'
         when gsm is not null and (gsm <= 0 or gsm > 400) then 'GSM looks wrong'
       end as why, created_at
  from o
 where coalesce(btrim(party), '') = '' and coalesce(btrim(order_no), '') = ''
    or coalesce(btrim(party), '') ~* '^(test|demo|abc|xyz|asd|avs|qwe|aaa|zzz)\b'
    or coalesce(order_no, '') ~* '(test|demo|dummy)'
    or (coalesce(qty_mtr, 0) = 0 and coalesce(order_qty, 0) = 0)
    or (size_cm is not null and (size_cm <= 0 or size_cm > 400))
    or (gsm is not null and (gsm <= 0 or gsm > 400))
union all
select 'roll', kind, roll_no, coalesce(order_no, ''),
       case when coalesce(net_kg, 0) <= 0 and coalesce(gross_kg, 0) <= 0 then 'no weight'
            when coalesce(net_kg, 0) > 2000 then 'weight looks too high'
            else 'no order' end, made_at
  from public.rolls r join co on co.id = r.company_id
 where (coalesce(net_kg, 0) <= 0 and coalesce(gross_kg, 0) <= 0 and status <> 'reserved')
    or coalesce(net_kg, 0) > 2000
    or coalesce(btrim(order_no), '') = ''
union all
select 'cutting entry', coalesce(machine, ''), coalesce(roll_no, ''), coalesce(order_no, ''),
       case when coalesce(production_kg, 0) <= 0 then 'no production' else 'wastage above 50%' end, entry_date::timestamptz
  from public.cutting_entries c join co on co.id = c.company_id
 where coalesce(production_kg, 0) <= 0 or coalesce(wastage_pct, 0) > 50
order by 1, 6 nulls first;
