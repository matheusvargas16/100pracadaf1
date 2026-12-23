-- ============================================================
-- 100pracadaf1 · Online no Supabase
-- Antes de rodar: Authentication → Providers → Anonymous →
-- ative "Allow anonymous sign-ins" (o jogo entra sem cadastro).
-- Depois: cole tudo no SQL Editor e clique em Run.
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- tabelas ----------
create table if not exists public.rooms (
  code text primary key check (code ~ '^[0-9]{6}$'),
  name text not null,
  owner_id uuid not null,
  owner_nick text not null,
  status text not null default 'lobby',
  hide_ovr boolean not null default false,
  hide_money boolean not null default false,
  max_players int not null default 6,
  bot_count int not null default -1,
  is_public boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.room_players (
  room_code text not null references public.rooms(code) on delete cascade,
  player_id uuid not null,
  nick text not null check (char_length(nick) <= 24),
  team_name text default '',
  color text default '#7A0D2B',
  ready boolean not null default false,
  spectator boolean not null default false,
  bot boolean not null default false,
  connected boolean not null default true,
  team_id int,
  joined_at timestamptz not null default now(),
  primary key (room_code, player_id)
);

create table if not exists public.room_state (
  room_code text primary key references public.rooms(code) on delete cascade,
  leader_id uuid,
  leader_ts timestamptz,
  state jsonb,
  teams jsonb,
  bid jsonb not null default '{"amount":0,"uid":null,"lot_idx":-1}'::jsonb,
  lot_ends_at timestamptz,
  race jsonb,
  updated_at timestamptz not null default now()
);
alter table public.room_state replica identity full;
alter table public.room_players replica identity full;

create table if not exists public.room_chat (
  id bigint generated always as identity primary key,
  room_code text not null references public.rooms(code) on delete cascade,
  player_id uuid not null,
  nick text default '',
  txt text not null check (char_length(txt) <= 200),
  sys boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.room_intents (
  id bigint generated always as identity primary key,
  room_code text not null references public.rooms(code) on delete cascade,
  player_id uuid not null,
  type text not null check (type in ('pass', 'pick')),
  lot_idx int,
  item_id text,
  created_at timestamptz not null default now()
);

create table if not exists public.room_strat (
  room_code text not null references public.rooms(code) on delete cascade,
  player_id uuid not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (room_code, player_id)
);

create table if not exists public.room_ready (
  room_code text not null references public.rooms(code) on delete cascade,
  key text not null,
  player_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (room_code, key, player_id)
);

-- ---------- reparo de tabelas de uma versão anterior ----------
alter table public.rooms add column if not exists name text;
alter table public.rooms add column if not exists owner_nick text;
alter table public.rooms add column if not exists status text not null default 'lobby';
alter table public.rooms add column if not exists hide_ovr boolean not null default false;
alter table public.rooms add column if not exists hide_money boolean not null default false;
alter table public.rooms add column if not exists max_players int not null default 6;
alter table public.rooms add column if not exists bot_count int not null default -1;
alter table public.rooms add column if not exists is_public boolean not null default true;
alter table public.rooms add column if not exists created_at timestamptz not null default now();
alter table public.room_players add column if not exists team_name text default '';
alter table public.room_players add column if not exists color text default '#7A0D2B';
alter table public.room_players add column if not exists ready boolean not null default false;
alter table public.room_players add column if not exists spectator boolean not null default false;
alter table public.room_players add column if not exists bot boolean not null default false;
alter table public.room_players add column if not exists connected boolean not null default true;
alter table public.room_players add column if not exists team_id int;
alter table public.room_players add column if not exists joined_at timestamptz not null default now();
alter table public.room_chat add column if not exists nick text default '';
alter table public.room_chat add column if not exists sys boolean not null default false;
alter table public.room_chat add column if not exists created_at timestamptz not null default now();

-- ---------- funções auxiliares (security definer) ----------
create or replace function public.is_participant(p_code text)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.room_players
    where room_code = p_code and player_id = auth.uid());
$$;

create or replace function public.is_player_not_spectator(p_code text)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.room_players
    where room_code = p_code and player_id = auth.uid()
      and not spectator and not bot);
$$;

create or replace function public.is_room_leader(p_code text)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.room_state
    where room_code = p_code and leader_id = auth.uid());
$$;

create or replace function public.is_room_owner(p_code text)
returns boolean language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.rooms
    where code = p_code and owner_id = auth.uid());
$$;

create or replace function public.server_now_ms()
returns bigint language sql security definer set search_path = public stable as $$
  select (extract(epoch from clock_timestamp()) * 1000)::bigint;
$$;

create or replace function public.place_bid(p_code text, p_amount int, p_lot_idx int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  st public.room_state%rowtype;
  v_budget int;
  v_team jsonb;
  v_teamstate jsonb;
  v_lot_id text;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'login');
  end if;
  if not public.is_player_not_spectator(p_code) then
    return jsonb_build_object('ok', false, 'error', 'sala');
  end if;
  select * into st from public.room_state where room_code = p_code for update;
  if not found or st.state is null then
    return jsonb_build_object('ok', false, 'error', 'lote');
  end if;
  if coalesce((st.state->'g'->>'lotIdx')::int, -999) <> p_lot_idx
     or coalesce((st.state->'g'->'lot'->>'over')::boolean, true) then
    return jsonb_build_object('ok', false, 'error', 'lote');
  end if;
  if st.lot_ends_at is null or now() > st.lot_ends_at then
    return jsonb_build_object('ok', false, 'error', 'prazo');
  end if;
  if coalesce((st.bid->>'lot_idx')::int, -1) = p_lot_idx
     and p_amount <= coalesce((st.bid->>'amount')::int, 0) then
    return jsonb_build_object('ok', false, 'error', 'atual');
  end if;
  if p_amount <= 0 then
    return jsonb_build_object('ok', false, 'error', 'atual');
  end if;
  select value into v_team from jsonb_each(coalesce(st.teams, '{}'::jsonb))
    where value->>'uid' = auth.uid()::text limit 1;
  if v_team is null then
    return jsonb_build_object('ok', false, 'error', 'sala');
  end if;
  v_budget := coalesce((v_team->>'budget')::int, 0);
  if p_amount > v_budget then
    return jsonb_build_object('ok', false, 'error', 'saldo');
  end if;
  v_lot_id := st.state->'g'->'lot'->>'id';
  select t into v_teamstate from jsonb_array_elements(
    coalesce(st.state->'g'->'teams', '[]'::jsonb)) t
    where t->>'uid' = auth.uid()::text limit 1;
  if v_teamstate is not null and v_lot_id is not null then
    if v_lot_id like 'd%'
       and jsonb_array_length(coalesce(v_teamstate->'roster', '[]'::jsonb)) >= 2 then
      return jsonb_build_object('ok', false, 'error', 'vaga');
    elsif v_lot_id like 'e%'
       and coalesce(v_teamstate->'engine', 'null'::jsonb) <> 'null'::jsonb then
      return jsonb_build_object('ok', false, 'error', 'vaga');
    elsif v_lot_id like 'c%'
       and coalesce(v_teamstate->'chassis', 'null'::jsonb) <> 'null'::jsonb then
      return jsonb_build_object('ok', false, 'error', 'vaga');
    elsif v_lot_id like 'g%'
       and coalesce(v_teamstate->'engineer', 'null'::jsonb) <> 'null'::jsonb then
      return jsonb_build_object('ok', false, 'error', 'vaga');
    end if;
  end if;
  if st.lot_ends_at - now() < interval '2 seconds' then
    st.lot_ends_at := now() + interval '5 seconds';
  end if;
  update public.room_state
    set bid = jsonb_build_object('amount', p_amount, 'uid', auth.uid(),
          'lot_idx', p_lot_idx, 'ts', now()),
        lot_ends_at = st.lot_ends_at, updated_at = now()
    where room_code = p_code;
  return jsonb_build_object('ok', true, 'amount', p_amount,
    'lot_ends_at', (extract(epoch from st.lot_ends_at) * 1000)::bigint);
end;
$$;

create or replace function public.claim_leader(p_code text)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_ok boolean := false;
begin
  if auth.uid() is null or not public.is_player_not_spectator(p_code) then
    return false;
  end if;
  update public.room_state
    set leader_id = auth.uid(), leader_ts = now(), updated_at = now()
    where room_code = p_code
      and (leader_id is null or leader_id = auth.uid()
           or leader_ts is null or leader_ts < now() - interval '6 seconds')
  returning true into v_ok;
  return coalesce(v_ok, false);
end;
$$;

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.rooms, public.room_players,
  public.room_state, public.room_chat, public.room_intents,
  public.room_strat, public.room_ready to anon, authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;
grant execute on function public.server_now_ms(),
  public.place_bid(text, int, int), public.claim_leader(text),
  public.is_participant(text), public.is_player_not_spectator(text),
  public.is_room_leader(text), public.is_room_owner(text)
  to anon, authenticated;

alter table public.rooms enable row level security;
alter table public.room_players enable row level security;
alter table public.room_state enable row level security;
alter table public.room_chat enable row level security;
alter table public.room_intents enable row level security;
alter table public.room_strat enable row level security;
alter table public.room_ready enable row level security;

drop policy if exists rooms_select on public.rooms;
create policy rooms_select on public.rooms
  for select to anon, authenticated using (true);
drop policy if exists rooms_insert on public.rooms;
create policy rooms_insert on public.rooms
  for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists rooms_update on public.rooms;
create policy rooms_update on public.rooms
  for update to authenticated
  using (owner_id = auth.uid() or public.is_room_leader(code))
  with check (owner_id = auth.uid() or public.is_room_leader(code)
              or owner_id in (select player_id from public.room_players
                              where room_code = code));
drop policy if exists rooms_delete on public.rooms;
create policy rooms_delete on public.rooms
  for delete to authenticated using (owner_id = auth.uid());

drop policy if exists players_select on public.room_players;
create policy players_select on public.room_players
  for select to anon, authenticated using (true);
drop policy if exists players_insert on public.room_players;
create policy players_insert on public.room_players
  for insert to authenticated
  with check (player_id = auth.uid()
              or (bot and public.is_room_owner(room_code)));
drop policy if exists players_update on public.room_players;
create policy players_update on public.room_players
  for update to authenticated
  using (player_id = auth.uid() or public.is_room_leader(room_code)
         or public.is_room_owner(room_code))
  with check (player_id = auth.uid() or public.is_room_leader(room_code)
              or public.is_room_owner(room_code));
drop policy if exists players_delete on public.room_players;
create policy players_delete on public.room_players
  for delete to authenticated
  using (player_id = auth.uid() or public.is_room_owner(room_code));

drop policy if exists state_select on public.room_state;
create policy state_select on public.room_state
  for select to anon, authenticated using (true);
drop policy if exists state_insert on public.room_state;
create policy state_insert on public.room_state
  for insert to authenticated
  with check (public.is_room_owner(room_code) and leader_id = auth.uid());
drop policy if exists state_update on public.room_state;
create policy state_update on public.room_state
  for update to authenticated
  using (leader_id = auth.uid())
  with check (leader_id = auth.uid() or public.is_room_owner(room_code));

drop policy if exists chat_select on public.room_chat;
create policy chat_select on public.room_chat
  for select to anon, authenticated using (true);
drop policy if exists chat_insert on public.room_chat;
create policy chat_insert on public.room_chat
  for insert to authenticated
  with check (player_id = auth.uid()
    and public.is_player_not_spectator(room_code)
    and (not sys or public.is_room_leader(room_code)));

drop policy if exists intents_select on public.room_intents;
create policy intents_select on public.room_intents
  for select to anon, authenticated using (true);
drop policy if exists intents_insert on public.room_intents;
create policy intents_insert on public.room_intents
  for insert to authenticated
  with check (player_id = auth.uid()
    and public.is_player_not_spectator(room_code));

drop policy if exists strat_select on public.room_strat;
create policy strat_select on public.room_strat
  for select to anon, authenticated using (true);
drop policy if exists strat_write on public.room_strat;
create policy strat_write on public.room_strat
  for all to authenticated
  using (player_id = auth.uid())
  with check (player_id = auth.uid()
    and public.is_player_not_spectator(room_code));

drop policy if exists ready_select on public.room_ready;
create policy ready_select on public.room_ready
  for select to anon, authenticated using (true);
drop policy if exists ready_insert on public.room_ready;
create policy ready_insert on public.room_ready
  for insert to authenticated
  with check (player_id = auth.uid()
    and public.is_player_not_spectator(room_code));
drop policy if exists ready_delete on public.room_ready;
create policy ready_delete on public.room_ready
  for delete to authenticated using (player_id = auth.uid());

do $$
begin
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and tablename = 'rooms') then
    alter publication supabase_realtime add table public.rooms;
  end if;
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and tablename = 'room_players') then
    alter publication supabase_realtime add table public.room_players;
  end if;
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and tablename = 'room_state') then
    alter publication supabase_realtime add table public.room_state;
  end if;
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and tablename = 'room_chat') then
    alter publication supabase_realtime add table public.room_chat;
  end if;
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and tablename = 'room_intents') then
    alter publication supabase_realtime add table public.room_intents;
  end if;
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and tablename = 'room_strat') then
    alter publication supabase_realtime add table public.room_strat;
  end if;
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and tablename = 'room_ready') then
    alter publication supabase_realtime add table public.room_ready;
  end if;
end $$;
