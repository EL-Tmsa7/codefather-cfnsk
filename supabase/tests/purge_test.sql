-- No recording (migration 20261218000000_no_recording.sql): rooms and
-- anonymous players are deleted after a match (supabase test db).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

insert into auth.users (id, aud, role, is_anonymous, created_at) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated', true, now()),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated', true, now()),
  -- Old ids: one with nothing left, one still signed in, one in a room.
  ('55555555-5555-5555-5555-555555555555', 'authenticated', 'authenticated', true, now() - interval '4 hours'),
  ('66666666-6666-6666-6666-666666666666', 'authenticated', 'authenticated', true, now() - interval '4 hours'),
  ('77777777-7777-7777-7777-777777777777', 'authenticated', 'authenticated', true, now() - interval '4 hours'),
  -- A real account (not anonymous) is never touched.
  ('88888888-8888-8888-8888-888888888888', 'authenticated', 'authenticated', false, now() - interval '4 hours');
insert into auth.sessions (id, user_id, created_at, updated_at, refreshed_at) values
  (gen_random_uuid(), '66666666-6666-6666-6666-666666666666', now() - interval '4 hours', now(), now());
-- A match started an hour ago, hosted by the old id 7777…
insert into public.rooms (id, code, host, status, created_at) values
  ('a0000000-0000-0000-0000-000000000005', 'EEEEEE', '77777777-7777-7777-7777-777777777777', 'playing', now() - interval '1 hour');

create function pg_temp.as_user(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
$$;

select has_column('public', 'room_players', 'display_name', 'the name is a display name');
select hasnt_column('public', 'room_players', 'real_name', 'no real name column');
select is((select count(*)::int from cron.job where jobname = 'purge-rooms' and schedule = '*/5 * * * *'),
  1, 'the clean-up runs every 5 minutes');

set local role authenticated;
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
create temp table r on commit drop as select * from public.create_room('أحمد', '{}');
select is((select display_name from public.room_players), 'أحمد', 'the display name is saved with the room');
select throws_ok($$select public.purge_rooms()$$, '42501', null, 'a phone cannot run the clean-up');

-- The guest joins, the match starts and ends.
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select public.join_room((select room_code from r), 'سلمى');
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
insert into public.room_picks (room_id, uid, character_id) values ((select room_id from r), auth.uid(), 1);
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
insert into public.room_picks (room_id, uid, character_id) values ((select room_id from r), auth.uid(), 2);
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
select public.start_room((select room_id from r));
insert into public.room_state (room_id, state) values ((select room_id from r), '{}');
insert into public.room_log (room_id, kind, idx, body) values ((select room_id from r), 'feed', 0, '{}');
select is(public.delete_room((select room_id from r)), false, 'a match being played is not deleted');
select public.finish_room((select room_id from r));
select isnt((select closed_at from public.rooms), null, 'the end time is saved');
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select is(public.delete_room((select room_id from r)), false, 'only the host deletes the room');
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
select is(public.delete_room((select room_id from r)), true, 'the host deletes the ended room');

reset role;
select is((select count(*)::int from public.rooms where code = (select room_code from r)), 0, 'the room is gone');
select is((select count(*)::int from public.room_players), 0, 'the players and names are gone');
select is((select count(*)::int from public.room_picks), 0, 'the picks are gone');
select is((select count(*)::int from public.room_state) + (select count(*)::int from public.room_log),
  0, 'the match state and log are gone');

-- The clean-up: fresh rooms stay; closed or old ones go.
insert into public.rooms (id, code, host, status, created_at, closed_at) values
  ('a0000000-0000-0000-0000-000000000001', 'AAAAAA', '11111111-1111-1111-1111-111111111111', 'lobby', now(), null),
  ('a0000000-0000-0000-0000-000000000002', 'BBBBBB', '11111111-1111-1111-1111-111111111111', 'ended', now(), now()),
  ('a0000000-0000-0000-0000-000000000003', 'CCCCCC', '11111111-1111-1111-1111-111111111111', 'cancelled', now(), now() - interval '2 minutes'),
  ('a0000000-0000-0000-0000-000000000004', 'DDDDDD', '11111111-1111-1111-1111-111111111111', 'playing', now() - interval '3 hours 1 minute', null);
select public.purge_rooms();
select is((select array_agg(code order by code) from public.rooms), array['AAAAAA', 'BBBBBB', 'EEEEEE'],
  'a fresh lobby, a room that just ended and a recent match stay');
select ok(not exists (select 1 from public.rooms where code = 'CCCCCC'),
  'a room cancelled over a minute ago is deleted');
select ok(not exists (select 1 from public.rooms where code = 'DDDDDD'),
  'a room older than 3 hours is deleted (the app was closed)');
select ok(not exists (select 1 from auth.users where id = '55555555-5555-5555-5555-555555555555'),
  'an old anonymous id with no room and no sign-in is deleted');
select ok(exists (select 1 from auth.users where id = '66666666-6666-6666-6666-666666666666'),
  'an anonymous id still signed in stays');
select ok(exists (select 1 from auth.users where id = '77777777-7777-7777-7777-777777777777')
  and exists (select 1 from auth.users where id = '88888888-8888-8888-8888-888888888888'),
  'an id hosting a room stays, and a real account is never touched');

select * from finish();
rollback;
