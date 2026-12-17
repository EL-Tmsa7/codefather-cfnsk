-- No recording of online matches (after the discussion, 18 December), file 2.
-- The database still holds a room while it is played, so the phones stay in
-- step, but nothing is kept after it:
--   * the host deletes the room about 20 seconds after the end (delete_room);
--   * an ended or cancelled room is deleted one minute after it closed;
--   * any room older than 3 hours is deleted (someone closed the app);
--   * an anonymous player id with no room and no sign-in for 3 hours is
--     deleted too.
-- The clean-up (purge_rooms) runs every 5 minutes on the server and each
-- time a room is created.
-- The player's name is a display name only (no real name) and goes with
-- the room. Depends on file 1 (20261212000000_rooms.sql).
-- Tests: supabase/tests/rooms_test.sql and supabase/tests/purge_test.sql.

alter table public.room_players rename column real_name to display_name;

-- When the room ended or was cancelled.
alter table public.rooms add column closed_at timestamptz;

-- --------------------------------------------------------- clean-up

create function public.purge_rooms()
returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.rooms
    where created_at < now() - interval '3 hours'
       or (status in ('ended', 'cancelled')
           and coalesce(closed_at, created_at) < now() - interval '1 minute');
  delete from auth.users u
    where u.is_anonymous
      and u.created_at < now() - interval '3 hours'
      and not exists (select 1 from public.room_players p where p.uid = u.id)
      and not exists (select 1 from public.rooms r where r.host = u.id)
      and not exists (
        select 1 from auth.sessions s
        where s.user_id = u.id
          and coalesce(s.refreshed_at, s.updated_at, s.created_at)
              > now() - interval '3 hours'
      );
end;
$$;

-- The host removes the room once the phones have the last state.
create function public.delete_room(p_room uuid)
returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.rooms
    where id = p_room and host = auth.uid() and status in ('ended', 'cancelled');
  return found;
end;
$$;

-- ------------------------------------- file 1 functions, display name

create or replace function public.create_room(p_name text, p_settings jsonb default '{}')
returns table (room_id uuid, room_code text)
language plpgsql security definer set search_path = '' as $$
declare
  letters constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ'; -- no I or O
  v_code text;
  v_id uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  perform public.purge_rooms();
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
  insert into public.room_players (room_id, uid, display_name)
    values (v_id, auth.uid(), btrim(p_name));
  return query select v_id, v_code;
end;
$$;

create or replace function public.join_room(p_code text, p_name text)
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
  insert into public.room_players (room_id, uid, display_name, late)
    values (v_room.id, auth.uid(), btrim(p_name), v_room.status <> 'lobby');
  return v_room.id;
end;
$$;

create or replace function public.cancel_room(p_room uuid)
returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_member(p_room) then return false; end if;
  update public.rooms r set status = 'cancelled', closed_at = now()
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

create or replace function public.finish_room(p_room uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_host(p_room) then raise exception 'not the host'; end if;
  update public.rooms set status = 'ended', closed_at = now()
    where id = p_room and status = 'playing';
end;
$$;

revoke all on function public.purge_rooms, public.delete_room from public, anon, authenticated;
grant execute on function public.delete_room to authenticated;

-- ------------------------------------------------- every 5 minutes

create extension if not exists pg_cron with schema pg_catalog;
grant usage on schema cron to postgres;
select cron.schedule('purge-rooms', '*/5 * * * *', 'select public.purge_rooms()');
