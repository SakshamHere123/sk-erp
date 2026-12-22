-- SK ENTERPRISES — Live user status (Online / Offline + kaunsa module use ho raha hai)
-- Supabase → SQL Editor → paste → Run. Dobara chalana safe hai.
create table if not exists public.sk_presence (
  id   text primary key,
  mod  text,
  tab  text,
  dev  text,
  off  boolean not null default false,
  at   timestamptz not null default now()
);
alter table public.sk_presence enable row level security;
revoke all on public.sk_presence from anon, authenticated;

create or replace function public.sk_presence_ping(p_u text, p_p text, p_mod text default null, p_tab text default null, p_dev text default null)
returns json language plpgsql security definer set search_path to 'public' as $$
declare me public.sk_users; o boolean := (coalesce(p_mod,'') = 'offline');
begin
  me := public._sk_app_auth(p_u, p_p);
  insert into public.sk_presence(id, mod, tab, dev, off, at)
  values (me.id, case when o then null else left(p_mod,20) end, case when o then null else left(p_tab,60) end, left(p_dev,40), o, now())
  on conflict (id) do update set
    mod = case when o then public.sk_presence.mod else excluded.mod end,
    tab = case when o then public.sk_presence.tab else excluded.tab end,
    dev = excluded.dev, off = o, at = now();
  return json_build_object('ok', true);
end $$;

create or replace function public.sk_presence_list(p_u text, p_p text)
returns json language plpgsql security definer set search_path to 'public' as $$
begin
  perform public._sk_app_admin(p_u, p_p);
  return (select coalesce(json_agg(json_build_object('id', id, 'mod', mod, 'tab', tab, 'off', off,
            'age', greatest(0, extract(epoch from (now() - at)))::int)), '[]'::json) from public.sk_presence);
end $$;

grant execute on function public.sk_presence_ping(text, text, text, text, text) to anon, authenticated;
grant execute on function public.sk_presence_list(text, text) to anon, authenticated;
