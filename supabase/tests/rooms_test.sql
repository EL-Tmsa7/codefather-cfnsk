-- Goal G4: room rules and who may read what (supabase test db).
begin;
create extension if not exists pgtap with schema extensions;
select plan(37);

-- Three phones (anonymous users): host, guest, and a late spectator.
insert into auth.users (id, aud, role, is_anonymous) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated', true),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated', true),
  ('33333333-3333-3333-3333-333333333333', 'authenticated', 'authenticated', true),
  ('44444444-4444-4444-4444-444444444444', 'authenticated', 'authenticated', true);

create function pg_temp.as_user(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
$$;

set local role authenticated;

-- The host creates a room.
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
create temp table r on commit drop as select * from public.create_room('أحمد', '{"judge":"codefather"}');
select ok((select room_code ~ '^[A-HJ-NP-Z]{6}$' from r), 'the code is six letters without I or O');
select is((select count(*)::int from public.rooms), 1, 'the host reads his room');
select is((select host from public.rooms), '11111111-1111-1111-1111-111111111111'::uuid, 'the creator is the host');

-- Someone who has not joined sees nothing.
select pg_temp.as_user('44444444-4444-4444-4444-444444444444');
select is((select count(*)::int from public.rooms), 0, 'an outsider does not see the room');
select is((select count(*)::int from public.room_players), 0, 'an outsider does not see who joined');
select throws_ok(
  $$select public.join_room('ZZZZZZ', 'x')$$, 'P0001', 'no such room', 'a wrong code is refused');

-- The guest joins with the code (lower case and spaces are fine).
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select is(public.join_room(' ' || lower((select room_code from r)) || ' ', 'سلمى'),
  (select room_id from r), 'join with the code');
select is(public.join_room((select room_code from r), 'سلمى'),
  (select room_id from r), 'joining again returns the same room (reconnect)');
select is((select count(*)::int from public.room_players), 2, 'the guest sees both players');
select is((select late from public.room_players where uid = auth.uid()), false, 'a lobby joiner plays');

-- Picks: secret, but taken characters are known.
insert into public.room_picks (room_id, uid, character_id)
  values ((select room_id from r), auth.uid(), 7);
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
select throws_ok(
  format($$insert into public.room_picks (room_id, uid, character_id) values (%L, auth.uid(), 7)$$,
    (select room_id from r)),
  '23505', null, 'two players cannot pick the same character');
select throws_ok(
  $$select public.start_room((select room_id from r))$$, 'P0001', 'someone has not picked',
  'the host cannot start before everyone has picked');
insert into public.room_picks (room_id, uid, character_id)
  values ((select room_id from r), auth.uid(), 12);
select is(public.taken_characters((select room_id from r)), array[7, 12], 'taken characters are listed');
select is((select count(*)::int from public.room_picks), 2, 'the host reads every pick');
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select is((select count(*)::int from public.room_picks), 1, 'a player reads only his own pick');
select is((select bool_and(picked) from public.room_players), true, 'the lobby shows who has picked');
select throws_ok(
  $$select public.start_room((select room_id from r))$$, 'P0001', 'not the host', 'only the host starts');
select is((select count(*)::int from public.room_inputs), 0, 'no inputs before the start');

-- Start.
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
select lives_ok($$select public.start_room((select room_id from r))$$, 'the host starts');
insert into public.room_host (room_id, seed, humans) values ((select room_id from r), 42, '[]');
insert into public.room_state (room_id, state) values ((select room_id from r), '{"phase":"roleReveal"}');
insert into public.room_private (room_id, uid, state) values
  ((select room_id from r), '11111111-1111-1111-1111-111111111111', '{"role":"doctor"}'),
  ((select room_id from r), '22222222-2222-2222-2222-222222222222', '{"role":"mafia"}');

-- A late joiner only watches.
select pg_temp.as_user('33333333-3333-3333-3333-333333333333');
select is(public.join_room((select room_code from r), 'نور'), (select room_id from r), 'a late joiner gets in');
select is((select late from public.room_players where uid = auth.uid()), true, 'and only watches');
select is((select count(*)::int from public.room_private), 0, 'a spectator reads no private state');
select is((select count(*)::int from public.room_host), 0, 'a spectator cannot read the seed');
select is((select count(*)::int from public.room_state), 1, 'a spectator reads the public state');

-- The guest: his own private state only; his inputs are hidden from others.
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select is((select state->>'role' from public.room_private), 'mafia', 'a player reads only his own private state');
select is((select count(*)::int from public.room_host), 0, 'a player cannot read the seed');
insert into public.room_inputs (room_id, kind, data) values ((select room_id from r), 'night', '{"t":3}');
update public.room_state set state = '{"hacked":true}';
select pg_temp.as_user('33333333-3333-3333-3333-333333333333');
select is((select count(*)::int from public.room_inputs), 0, 'nobody reads another player''s night choice');
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
select is((select count(*)::int from public.room_inputs), 1, 'the host reads the inputs');
select is((select state->>'hacked' from public.room_state), null, 'a player cannot write the public state');

-- Host hand-over: a spectator cannot take over; a player can, once.
select pg_temp.as_user('33333333-3333-3333-3333-333333333333');
select is(public.take_host((select room_id from r), '11111111-1111-1111-1111-111111111111'), false,
  'a late spectator cannot become the host');
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select is(public.take_host((select room_id from r), '11111111-1111-1111-1111-111111111111'), true,
  'the longest-connected player takes over');
select is(public.take_host((select room_id from r), '11111111-1111-1111-1111-111111111111'), false,
  'a second take-over of the same old host fails');
select is((select count(*)::int from public.room_inputs), 1, 'the new host reads all inputs');

-- Cancelling: not right after the start (no state written yet), not
-- while someone runs the match (the host included).
reset role;
delete from public.room_state;
set local role authenticated;
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
select is(public.cancel_room((select room_id from r)), false,
  'a match that just started cannot be cancelled');
reset role;
insert into public.room_state (room_id, state) values ((select room_id from r), '{}');
update public.rooms set started_at = now() - interval '2 minutes';
set local role authenticated;
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select is(public.cancel_room((select room_id from r)), false,
  'a match that is being run cannot be cancelled');
select pg_temp.as_user('11111111-1111-1111-1111-111111111111');
select is(public.cancel_room((select room_id from r)), false,
  'not even by the old host');
reset role;
alter table public.room_state disable trigger room_state_touch;
update public.room_state set updated_at = now() - interval '61 seconds';
alter table public.room_state enable trigger room_state_touch;
set local role authenticated;
select pg_temp.as_user('22222222-2222-2222-2222-222222222222');
select is(public.cancel_room((select room_id from r)), true,
  'nobody ran the match for a minute: the first phone back cancels it');
select * from finish();
rollback;
