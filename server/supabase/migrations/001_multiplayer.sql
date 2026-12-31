-- Codebox Engine multiplayer persistence schema for Supabase.
-- Apply with `supabase db push` or paste into the Supabase SQL editor.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "profiles_select_authenticated" on public.profiles;
create policy "profiles_select_authenticated"
  on public.profiles for select
  to authenticated
  using (true);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
  on public.profiles for insert
  to authenticated
  with check (id = auth.uid());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
  on public.profiles for update
  to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

create table if not exists public.lobbies (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  host_id uuid not null references auth.users(id) on delete cascade,
  song_id text,
  difficulty text,
  mod_mode text not null default 'host_only' check (mod_mode in ('host_only', 'cosmetic', 'approval')),
  mod_profile_hash text,
  base_version text,
  status text not null default 'waiting' check (status in ('waiting', 'ready', 'starting', 'playing', 'finished', 'cancelled')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '1 hour')
);

create index if not exists lobbies_code_idx on public.lobbies (code);
create index if not exists lobbies_status_idx on public.lobbies (status);

create table if not exists public.lobby_players (
  lobby_id uuid not null references public.lobbies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('player1', 'player2', 'spectator')),
  ready boolean not null default false,
  connected boolean not null default true,
  install_state text not null default 'ready',
  mod_profile_hash text,
  last_seen timestamptz not null default now(),
  joined_at timestamptz not null default now(),
  primary key (lobby_id, user_id),
  unique (lobby_id, role)
);

create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  lobby_id uuid references public.lobbies(id) on delete set null,
  song_id text not null,
  difficulty text,
  chart_hash text not null,
  mod_profile_hash text,
  base_version text,
  status text not null default 'playing' check (status in ('playing', 'finished', 'abandoned')),
  start_at timestamptz not null default now(),
  ended_at timestamptz,
  winner_id uuid references auth.users(id) on delete set null,
  end_reason text check (end_reason in ('death', 'forfeit', 'song_end', 'disconnect_timeout')),
  created_at timestamptz not null default now()
);

create index if not exists matches_lobby_idx on public.matches (lobby_id);

create table if not exists public.match_results (
  match_id uuid not null references public.matches(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('player1', 'player2')),
  score integer not null default 0,
  accuracy numeric,
  max_combo integer not null default 0,
  misses integer not null default 0,
  disconnected boolean not null default false,
  submitted_at timestamptz not null default now(),
  primary key (match_id, user_id)
);

alter table public.lobbies enable row level security;
alter table public.lobby_players enable row level security;
alter table public.matches enable row level security;
alter table public.match_results enable row level security;

-- Lobby read access is intentionally broad for code-based joining. Tighten
-- these policies if you add private/friends-only lobbies.
drop policy if exists "lobbies_select_authenticated" on public.lobbies;
create policy "lobbies_select_authenticated"
  on public.lobbies for select
  to authenticated
  using (true);

drop policy if exists "lobbies_insert_host" on public.lobbies;
create policy "lobbies_insert_host"
  on public.lobbies for insert
  to authenticated
  with check (host_id = auth.uid());

drop policy if exists "lobbies_update_host" on public.lobbies;
create policy "lobbies_update_host"
  on public.lobbies for update
  to authenticated
  using (host_id = auth.uid())
  with check (host_id = auth.uid());

drop policy if exists "lobby_players_select_authenticated" on public.lobby_players;
create policy "lobby_players_select_authenticated"
  on public.lobby_players for select
  to authenticated
  using (true);

drop policy if exists "lobby_players_insert_self" on public.lobby_players;
create policy "lobby_players_insert_self"
  on public.lobby_players for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists "lobby_players_update_self" on public.lobby_players;
create policy "lobby_players_update_self"
  on public.lobby_players for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "matches_select_participants" on public.matches;
create policy "matches_select_participants"
  on public.matches for select
  to authenticated
  using (
    exists (
      select 1 from public.lobby_players lp
      where lp.lobby_id = matches.lobby_id and lp.user_id = auth.uid()
    )
  );

drop policy if exists "match_results_select_participants" on public.match_results;
create policy "match_results_select_participants"
  on public.match_results for select
  to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.match_results r2
      where r2.match_id = match_results.match_id and r2.user_id = auth.uid()
    )
  );

-- Match lifecycle and final results are written by trusted server code using
-- the Supabase service-role key, so no client insert/update policies are
-- granted for matches or match_results.
