// Goal G4: two phones and a late spectator play one room on the local
// Supabase server (npx supabase start). The host drops in the middle and
// the other phone takes over; a phone that comes back keeps its seat.
// After the end the host deletes the room: nothing is kept (18 December).
//
// Run: dart test test/rooms_live_test.dart (needs the local server).
@Tags(['live'])
@Timeout(Duration(minutes: 12))
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:codefather_online/codefather_online.dart';
import 'package:test/test.dart';

final url = Platform.environment['SUPABASE_URL'] ?? 'http://127.0.0.1:54321';
// The well-known key of every local Supabase server (not a secret).
final key =
    Platform.environment['SUPABASE_KEY'] ??
    'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH';

Future<void> until(
  bool Function() ok, {
  Duration timeout = const Duration(seconds: 30),
  String what = '',
  String Function()? state,
}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) {
      throw TimeoutException('waiting: $what ${state?.call() ?? ''}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// A careless but legal player using only its own phone's copy.
class Player {
  final OnlineRoom room;
  final Random r;
  Timer? _t;
  int acted = 0;
  Player(this.room, int seed) : r = Random(seed);

  void start() =>
      _t = Timer.periodic(const Duration(milliseconds: 300), (_) => _play());
  void stop() => _t?.cancel();

  final _done = <Object>{};
  bool _once(Object key) => _done.add(key);

  void _play() {
    final m = room.match;
    final me = m?.me;
    if (m == null || me == null || !m.loaded || m.ended) return;
    if (m.gateNeed.contains(me) && !m.acked) {
      if (_once(('ack', m.phase, m.round, m.verdict, m.holding))) m.ack();
      return;
    }
    final t = m.currentTurn;
    if (t != null && t.seat == me && m.turnStarted && !m.holding) {
      if (!_once(('turn', m.round, t.kind, m.phase))) return;
      acted++;
      switch (t.kind) {
        case TurnKind.night:
          final o = m.nightOptions(me);
          if (o.isNotEmpty) m.confirmNight(o[r.nextInt(o.length)]);
          m.endTurn();
        case TurnKind.vote:
          final others = m.living.where((s) => s != me).toList();
          m.castVote(others[r.nextInt(others.length)]);
        case TurnKind.prison:
          m.castPrison({for (final a in m.accused) a: r.nextBool()});
        case TurnKind.roleCard:
          break;
      }
      return;
    }
    if (m.phase == RoomPhase.discussion && m.playing && !m.isReady) {
      if (_once(('say', m.round))) {
        final target = m.living.firstWhere((s) => s != me);
        m.speak(Statement(me, StatementKind.suspect, target: target));
      } else if (_once(('ready', m.round))) {
        m.endDiscussion();
      }
    }
  }
}

void main() {
  late Cloud a, b, c;
  final storeB = MemoryStore();

  setUpAll(() async {
    try {
      final s = await Socket.connect('127.0.0.1', 54321);
      s.destroy();
    } catch (_) {
      fail('The local Supabase server is not running (npx supabase start).');
    }
    a = Cloud(url, key);
    b = Cloud(url, key);
    c = Cloud(url, key);
    await a.signIn(MemoryStore());
    await b.signIn(storeB);
    await c.signIn(MemoryStore());
    HostRunner.timeScale = 4;
  });

  tearDownAll(() async {
    await a.dispose();
    await b.dispose();
    await c.dispose();
  });

  test('a room: create, join, pick, start, play, host drops, take over, '
      'late spectator, reconnect, end', () async {
    // Short timings so the test takes minutes, not half an hour.
    final (id, code) = await a.createRoom('أحمد', {
      'judgeOn': true,
      'judge': 'codefather',
      'story': 'short',
      'turn': 6,
      'discussion': 16,
      'bot': .5,
    });
    expect(code, matches(RegExp(r'^[A-Z]{6}$')));
    expect(await b.joinRoom(code.toLowerCase(), 'سلمى'), id);

    final ra = OnlineRoom(a, id), rb = OnlineRoom(b, id);
    await ra.open();
    await rb.open();
    await until(() => ra.connected && rb.connected, what: 'both connected');
    await until(() => rb.players.length == 2, what: 'guest sees two players');

    await ra.pick(4);
    // The same character twice is refused.
    await expectLater(rb.pick(4), throwsA(anything));
    await rb.pick(33);
    await until(
      () => ra.players.length == 2 && ra.players.every((p) => p.picked),
      what: 'host sees both picked',
      state: () => '${ra.players.map((p) => '${p.name}:${p.picked}')}',
    );
    await until(() => ra.taken.length == 2, what: 'taken characters');
    expect(ra.taken, [4, 33]);
    expect(rb.isHost, isFalse);

    await ra.start();
    await until(
      () => rb.match?.loaded == true && rb.match?.me != null,
      what: 'guest receives the match',
    );
    final hostSeat = ra.runner!.seatOf[a.uid]!;
    final guestSeat = rb.match!.me!;
    expect(guestSeat, ra.runner!.seatOf[b.uid]);
    expect(rb.match!.seats[hostSeat]!.isBot, isFalse);
    // The guest knows its own role and nobody else's living role.
    final om = ra.runner!.om.match;
    expect(rb.match!.roleOf(guestSeat), om.roleOf(guestSeat));
    if (om.roleOf(guestSeat) != Role.mafia ||
        om.roleOf(hostSeat) != Role.mafia) {
      expect(() => rb.match!.roleOf(hostSeat), throwsStateError);
    }

    final pa = Player(ra, 1)..start();
    final pb = Player(rb, 2)..start();

    // Play until the second day.
    await until(
      () => ra.runner!.om.match.round >= 2 || ra.runner!.om.match.ended,
      timeout: const Duration(minutes: 3),
      what: 'day 2',
    );
    // The guest's copy follows the host's match.
    await until(
      () => rb.match!.phase == ra.runner!.om.match.phase,
      what: 'same phase',
    );
    expect(pb.acted, greaterThan(0));

    // A late joiner only watches.
    expect(await c.joinRoom(code, 'نور'), id);
    final rc = OnlineRoom(c, id);
    await rc.open();
    await until(() => rc.match?.loaded == true, what: 'spectator sees');
    expect(rc.late, isTrue);
    expect(rc.match!.me, isNull);
    for (final x in rc.match!.living) {
      expect(() => rc.match!.roleOf(x), throwsStateError); // living: hidden
    }

    if (!ra.runner!.om.match.ended) {
      // The host's phone drops.
      final stepsBefore = ra.runner!.om.steps;
      pa.stop();
      await ra.close();
      final dropped = DateTime.now();
      await until(
        () => rb.hosting,
        timeout: const Duration(seconds: 40),
        what: 'the guest takes over',
      );
      final took = DateTime.now().difference(dropped);
      // ignore: avoid_print
      print(
        'host hand-over after ${took.inMilliseconds} ms, '
        'rebuilt at step ${rb.runner!.om.steps} (host was at $stepsBefore)',
      );
      expect(rb.isHost, isTrue);
      // The host saves its step every 3 real seconds and this test runs 4
      // times faster: up to (3 + 1) s x 4 / 0.25 s = 64 steps behind.
      expect(rb.runner!.om.steps, greaterThanOrEqualTo(stepsBefore - 64));

      // The old host comes back on the same phone: his seat waits for him.
      final a2 = OnlineRoom(a, id);
      await a2.open();
      await until(() => a2.match?.me == hostSeat, what: 'old host back');
      expect(a2.hosting, isFalse);
      final pa2 = Player(a2, 3)..start();

      await until(
        () => rb.runner!.om.match.ended,
        timeout: const Duration(minutes: 6),
        what: 'the match ends',
      );
      pa2.stop();
      await until(() => a2.match!.ended, what: 'old host sees the end');
      await a2.close();
    }
    pb.stop();
    await until(() => rb.match!.ended, what: 'guest sees the end');
    final s = rb.match!.summary!;
    expect(s.seats.where((x) => !x.info.isBot).map((x) => x.info.realName), [
      for (final x in s.seats.where((x) => !x.info.isBot))
        x.info.seat == hostSeat ? 'أحمد' : 'سلمى',
    ]);
    await until(() => rb.status == 'ended', what: 'room ended');
    await until(() => rc.match!.ended, what: 'spectator sees the end');
    // ignore: avoid_print
    print(
      'outcome ${s.outcome.name}, ${rb.match!.feed.length} feed lines, '
      'spectator has ${rc.match!.feed.length}',
    );
    expect(rc.match!.feed.length, rb.match!.feed.length);

    // About 20 seconds after the end the host deletes the room with
    // everything in it (the phones keep the end on their screens).
    final gone = DateTime.now().add(const Duration(seconds: 60));
    while (await b.room(id) != null) {
      if (DateTime.now().isAfter(gone)) fail('the room was not deleted');
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    expect(await c.players(id), isEmpty, reason: 'no names left');
    expect(rb.match!.ended, isTrue);
    expect(rb.status, 'ended', reason: 'the end stays on the screen');
    await rb.close();
    await rc.close();

    // The guest's phone comes back later with its saved sign-in: same
    // player id, but the room is gone.
    final b2 = Cloud(url, key);
    await b2.signIn(storeB);
    expect(b2.uid, b.uid);
    await expectLater(
      b2.joinRoom(code, 'سلمى'),
      throwsA(predicate((e) => '$e'.contains('no such room'))),
    );
    await b2.dispose();
  });

  test('a host that stays connected but goes silent is replaced', () async {
    final (id, code) = await a.createRoom('أحمد', {
      'turn': 6,
      'discussion': 16,
      'bot': .5,
    });
    await b.joinRoom(code, 'سلمى');
    final ra = OnlineRoom(a, id), rb = OnlineRoom(b, id);
    await ra.open();
    await rb.open();
    await until(() => ra.connected && rb.connected, what: 'connected');
    await ra.pick(7);
    await rb.pick(8);
    await until(
      () => ra.players.length == 2 && ra.players.every((p) => p.picked),
      what: 'picked',
    );
    // A long lobby must not count as host silence once the match starts
    // (found in the browser: the guest took over seconds after the start).
    await Future<void>.delayed(const Duration(seconds: 12));
    await ra.start();
    await until(() => rb.match?.loaded == true, what: 'guest sees');
    await Future<void>.delayed(const Duration(seconds: 12));
    expect(rb.hosting, isFalse, reason: 'the host is running the match');
    expect(ra.hosting, isTrue);
    // An emoji from one phone reaches the other (found on Ahmed's phone:
    // the button never sent anything).
    final got = <String>[];
    final sub = rb.reactions.listen(got.add);
    ra.react('😂'); // not awaited, like the button
    await until(() => got.contains('😂'), what: 'the emoji arrives');
    await sub.cancel();
    // The host's app goes to the background: still connected, silent.
    ra.runner!.stop();
    final silent = DateTime.now();
    await until(
      () => rb.hosting,
      timeout: const Duration(seconds: 40),
      what: 'the guest takes over from a silent host',
    );
    final took = DateTime.now().difference(silent);
    // ignore: avoid_print
    print('silent host replaced after ${took.inMilliseconds} ms');
    expect(took, lessThan(const Duration(seconds: 25)));
    expect(ra.connected, isTrue);
    await until(() => ra.info?.host == b.uid, what: 'old host sees the change');
    await ra.close();
    await rb.close();
  });
}
