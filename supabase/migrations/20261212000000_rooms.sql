-- Online rooms (Goal G4), file 1 of 1.
-- The host's phone runs the match; the database only stores the room, who
-- joined, the players' inputs and what the host sends to each phone.
-- Row-level security makes sure a phone reads only what its player may
-- see: its own private state, never another player's night choice.
-- Players sign in anonymously (no account): each phone gets its own id.
-- Tests: supabase/tests/rooms_test.sql.

-- ------------------------------------------------------------- tables

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z]{6}$'),
  -- The phone that runs the match now (changes when the host drops).
  host uuid not null references auth.users on delete cascade,
  status text not null default 'lobby'
    check (status in ('lobby', 'playing', 'ended', 'cancelled')),
  settings jsonb not null default '{}',
  created_at timestamptz not null default now(),
  started_at timestamptz
);

create table public.room_players (
  room_id uuid not null references public.rooms on delete cascade,
  uid uuid not null references auth.users on delete cascade,
  real_name text not null check (char_length(btrim(real_name)) between 1 and 30),
  joined_at timestamptz not null default now(),
  -- Joined after the start: watches only (A04, د-11).
  late boolean not null default false,
  -- Has picked a character (which one stays secret: room_picks).
  picked boolean not null default false,
  primary key (room_id, uid)
);

-- Which character each human picked. Only the player and the host read it,
-- so nobody learns which character hides which real name (revealed at the
-- end of the match).
create table public.room_picks (
  room_id uuid not null references public.rooms on delete cascade,
  uid uuid not null references auth.users on delete cascade,
  character_id int not null check (character_id between 1 and 60),
  primary key (room_id, uid),
  unique (room_id, character_id)
);

-- The secret start of the match (the seed deals the roles) and how far
-- the host has moved time. Only the current host reads it.
create table public.room_host (
  room_id uuid primary key references public.rooms on delete cascade,
  seed bigint not null,
  humans jsonb not null,  -- [{uid, name, character}] in seat-taking order
  settings jsonb not null default '{}',
  steps int not null default 0,
  updated_at timestamptz not null default now()
);

-- What the players send. The host sets "step" when it applies an input;
-- the match can be rebuilt from the seed and these rows.
create table public.room_inputs (
  id bigint generated always as identity primary key,
  room_id uuid not null references public.rooms on delete cascade,
  uid uuid not null default auth.uid() references auth.users on delete cascade,
  kind text not null check (kind in ('ack', 'ready', 'night', 'done', 'vote', 'prison', 'say', 'ask')),
  data jsonb not null default '{}',
  created_at timestamptz not null default now(),
  step int
);
create index room_inputs_room on public.room_inputs (room_id, id);

-- What everyone in the room sees (players and spectators).
create table public.room_state (
  room_id uuid primary key references public.rooms on delete cascade,
  state jsonb not null,
  updated_at timestamptz not null default now()
);

-- What one player sees (his role, his turn).
create table public.room_private (
  room_id uuid not null references public.rooms on delete cascade,
  uid uuid not null references auth.users on delete cascade,
  state jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (room_id, uid)
);

-- The public lines of the match: the narrator, the judge and the players'
-- sentences ('feed'), and the public events ('event').
create table public.room_log (
  room_id uuid not null references public.rooms on delete cascade,
  kind text not null check (kind in ('feed', 'event')),
  idx int not null check (idx >= 0),
  body jsonb not null,
  primary key (room_id, kind, idx)
);

-- Quick emoji reactions: visual only, to everyone, never at a person (د-6, د-11).
create table public.room_reactions (
  id bigint generated always as identity primary key,
  room_id uuid not null references public.rooms on delete cascade,
  uid uuid not null default auth.uid() references auth.users on delete cascade,
  emoji text not null check (emoji in ('😂', '😱', '👏', '🔥', '🤔', '😢')),
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------- helpers

create function public.is_member(p_room uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.room_players
    where room_id = p_room and uid = auth.uid()
  );
$$;

create function public.is_host(p_room uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.rooms where id = p_room and host = auth.uid()
  );
$$;

-- --------------------------------------------------- row-level security

alter table public.rooms enable row level security;
alter table public.room_players enable row level security;
alter table public.room_picks enable row level security;
alter table public.room_host enable row level security;
alter table public.room_inputs enable row level security;
alter table public.room_state enable row level security;
alter table public.room_private enable row level security;
alter table public.room_log enable row level security;
alter table public.room_reactions enable row level security;

create policy "members read the room" on public.rooms
  for select to authenticated using (public.is_member(id));

create policy "members see who joined" on public.room_players
  for select to authenticated using (public.is_member(room_id));
create policy "a player leaves the lobby" on public.room_players
  for delete to authenticated using (
    uid = auth.uid()
    and exists (select 1 from public.rooms r where r.id = room_id and r.status = 'lobby')
  );

create policy "own pick or host" on public.room_picks
  for select to authenticated using (uid = auth.uid() or public.is_host(room_id));
create policy "pick in the lobby" on public.room_picks
  for insert to authenticated with check (
    uid = auth.uid() and public.is_member(room_id)
    and exists (select 1 from public.rooms r where r.id = room_id and r.status = 'lobby')
  );
create policy "change pick in the lobby" on public.room_picks
  for update to authenticated using (uid = auth.uid())
  with check (
    uid = auth.uid()
    and exists (select 1 from public.rooms r where r.id = room_id and r.status = 'lobby')
  );
create policy "drop pick in the lobby" on public.room_picks
  for delete to authenticated using (uid = auth.uid());

create policy "host only" on public.room_host
  for all to authenticated
  using (public.is_host(room_id)) with check (public.is_host(room_id));

create policy "players send inputs while playing" on public.room_inputs
  for insert to authenticated with check (
    uid = auth.uid() and public.is_member(room_id)
    and exists (select 1 from public.rooms r where r.id = room_id and r.status = 'playing')
  );
create policy "own inputs or host" on public.room_inputs
  for select to authenticated using (uid = auth.uid() or public.is_host(room_id));
create policy "host marks inputs applied" on public.room_inputs
  for update to authenticated
  using (public.is_host(room_id)) with check (public.is_host(room_id));

create policy "members read the public state" on public.room_state
  for select to authenticated using (public.is_member(room_id));
create policy "host writes the public state" on public.room_state
  for all to authenticated
  using (public.is_host(room_id)) with check (public.is_host(room_id));

create policy "own private state or host" on public.room_private
  for select to authenticated using (uid = auth.uid() or public.is_host(room_id));
create policy "host writes private states" on public.room_private
  for insert to authenticated with check (public.is_host(room_id));
create policy "host updates private states" on public.room_private
  for update to authenticated
  using (public.is_host(room_id)) with check (public.is_host(room_id));

create policy "members read the log" on public.room_log
  for select to authenticated using (public.is_member(room_id));
create policy "host writes the log" on public.room_log
  for all to authenticated
  using (public.is_host(room_id)) with check (public.is_host(room_id));

create policy "members react" on public.room_reactions
  for insert to authenticated with check (uid = auth.uid() and public.is_member(room_id));
create policy "members see reactions" on public.room_reactions
  for select to authenticated using (public.is_member(room_id));

-- "picked" follows room_picks, so the lobby updates without showing picks.
create function public.mark_picked() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    update public.room_players set picked = false
      where room_id = old.room_id and uid = old.uid;
    return old;
  end if;
  update public.room_players set picked = true
    where room_id = new.room_id and uid = new.uid;
  return new;
end;
$$;
create trigger room_picks_mark after insert or update or delete on public.room_picks
  for each row execute function public.mark_picked();

-- The server's time of every public or private update: a match whose host
-- wrote nothing for 60 seconds was left by everyone (ز-5).
create function public.touch() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
create trigger room_state_touch before insert or update on public.room_state
  for each row execute function public.touch();
create trigger room_private_touch before insert or update on public.room_private
  for each row execute function public.touch();
create trigger room_host_touch before insert or update on public.room_host
  for each row execute function public.touch();

-- ----------------------------------------------------------- functions

-- A new room with a six-letter code (ز-2); the creator is the host.
create function public.create_room(p_name text, p_settings jsonb default '{}')
returns table (room_id uuid, room_code text)
language plpgsql security definer set search_path = '' as $$
declare
  letters constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ'; -- no I or O
  v_code text;
  v_id uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  loop
    v_code := '';
    for i in 1..6 loop
      v_code := v_code || substr(letters, 1 + floor(random() * length(letters))::int, 1);
    end loop;
    exit when not exists (select 1 from public.rooms where code = v_code);
  end loop;
  insert into public.rooms (code, host, settings)
    values (v_code, auth.uid(), coalesce(p_settings, '{}'))
    returning id into v_id;
  insert into public.room_players (room_id, uid, real_name)
    values (v_id, auth.uid(), btrim(p_name));
  return query select v_id, v_code;
end;
$$;

-- Join with the code. Joining again returns the same room (reconnect).
-- After the start a newcomer only watches (A04).
create function public.join_room(p_code text, p_name text)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_room public.rooms;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into v_room from public.rooms where code = upper(btrim(p_code));
  if v_room.id is null then raise exception 'no such room'; end if;
  if exists (select 1 from public.room_players where room_id = v_room.id and uid = auth.uid()) then
    return v_room.id;
  end if;
  if v_room.status in ('ended', 'cancelled') then raise exception 'room closed'; end if;
  if v_room.status = 'lobby' and (
    select count(*) from public.room_players where room_id = v_room.id and not late
  ) >= 15 then
    raise exception 'room full';
  end if;
  insert into public.room_players (room_id, uid, real_name, late)
    values (v_room.id, auth.uid(), btrim(p_name), v_room.status <> 'lobby');
  return v_room.id;
end;
$$;

-- Which characters are taken (without who took them).
create function public.taken_characters(p_room uuid)
returns int[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(character_id order by character_id), '{}')
  from public.room_picks
  where room_id = p_room and public.is_member(p_room);
$$;

-- The host starts: everyone in the lobby must have picked a character.
create function public.start_room(p_room uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_host(p_room) then raise exception 'not the host'; end if;
  if exists (
    select 1 from public.room_players
    where room_id = p_room and not late and not picked
  ) then
    raise exception 'someone has not picked';
  end if;
  update public.rooms set status = 'playing', started_at = now()
    where id = p_room and status = 'lobby';
  if not found then raise exception 'not in the lobby'; end if;
end;
$$;

-- The host dropped: the longest-connected player takes over (25). Only
-- succeeds if the host is still the one the caller saw, so two phones
-- cannot both take over.
create function public.take_host(p_room uuid, p_old uuid)
returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from public.room_players
    where room_id = p_room and uid = auth.uid() and not late
  ) then
    return false;
  end if;
  update public.rooms set host = auth.uid()
    where id = p_room and host = p_old and status = 'playing';
  return found;
end;
$$;

-- The host closes his lobby, or everyone lost the connection during a
-- match: nobody (the host included) has run it for 60 seconds, and the
-- first phone back cancels it (ز-5).
create function public.cancel_room(p_room uuid)
returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_member(p_room) then return false; end if;
  update public.rooms r set status = 'cancelled'
    where r.id = p_room and r.status in ('lobby', 'playing')
      and (
        r.status = 'lobby' and r.host = auth.uid()
        or r.status = 'playing'
          and r.started_at < now() - interval '60 seconds'
          and not exists (
          select 1 from public.room_state s
          where s.room_id = p_room and s.updated_at > now() - interval '60 seconds'
        )
      );
  return found;
end;
$$;

-- The host marks the match over.
create function public.finish_room(p_room uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_host(p_room) then raise exception 'not the host'; end if;
  update public.rooms set status = 'ended' where id = p_room and status = 'playing';
end;
$$;

revoke all on function public.create_room, public.join_room, public.taken_characters,
  public.start_room, public.take_host, public.cancel_room, public.finish_room,
  public.is_member, public.is_host, public.mark_picked from public, anon;
grant execute on function public.create_room, public.join_room, public.taken_characters,
  public.start_room, public.take_host, public.cancel_room, public.finish_room,
  public.is_member, public.is_host to authenticated;

-- ------------------------------------------------------------ realtime

alter publication supabase_realtime add table
  public.rooms, public.room_players, public.room_inputs, public.room_state,
  public.room_private, public.room_log, public.room_reactions;
