// The match on the host's phone (DECISIONS "December 12 — Goal G4
// questions": the host's phone runs the match in the background).
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:codefather_core/room.dart';

import 'api.dart';

class HostedHuman {
  final String uid, name;
  final int character;
  const HostedHuman(this.uid, this.name, this.character);
  Json toJson() => {'uid': uid, 'name': name, 'character': character};
  factory HostedHuman.from(Map j) => HostedHuman(
    j['uid'] as String,
    j['name'] as String,
    j['character'] as int,
  );
}

/// Runs [OnlineMatch] on this phone: every 250 ms it applies the players'
/// new inputs, moves time to the wall clock (catching up when the browser
/// slowed the timer down), and writes what changed for the phones.
class HostRunner {
  final Cloud cloud;
  final String roomId;
  final List<HostedHuman> humans;
  final OnlineMatch om;
  final Map<String, int> seatOf;

  /// Called after every frame (the host's own screen reads [om]).
  final void Function(HostRunner runner) onFrame;
  void Function(Object error)? onError;

  HostRunner._(this.cloud, this.roomId, this.humans, this.om, this.onFrame)
    : seatOf = {
        for (final h in humans)
          h.uid: om.match.allSeats.firstWhere(
            (s) =>
                !om.match.seats[s]!.isBot &&
                om.match.seats[s]!.character.id == h.character,
          ),
      };

  static List<HumanPlayer> _players(List<HostedHuman> humans) => [
    for (final h in humans) HumanPlayer(h.name, h.character),
  ];

  /// The host pressed Start: deal a new match.
  static Future<HostRunner> begin(
    Cloud cloud,
    String roomId,
    RoomSettings settings, {
    required void Function(HostRunner) onFrame,
    int? seed,
  }) async {
    final players = (await cloud.players(roomId)).where((p) => !p.late);
    final picks = await cloud.picks(roomId);
    final humans = [
      for (final p in players) HostedHuman(p.uid, p.name, picks[p.uid]!),
    ];
    // A fixed seed only in test builds (CF_TEST_SEED), to reach a rare
    // moment such as «مسكتكم» on purpose; real rooms deal at random.
    seed ??= Random.secure().nextInt(1 << 30);
    await cloud.db.from('room_host').upsert({
      'room_id': roomId,
      'seed': seed,
      'humans': [for (final h in humans) h.toJson()],
      'settings': settingsJson(settings),
      'steps': 0,
    });
    final om = OnlineMatch(_players(humans), settings: settings, seed: seed);
    final r = HostRunner._(cloud, roomId, humans, om, onFrame);
    await r._publish(force: true);
    r._run();
    return r;
  }

  /// This phone took over (or the host came back): rebuild the match from
  /// the seed and the applied inputs, then continue.
  static Future<HostRunner> resume(
    Cloud cloud,
    String roomId, {
    required void Function(HostRunner) onFrame,
  }) async {
    final h = await cloud.db
        .from('room_host')
        .select()
        .eq('room_id', roomId)
        .single();
    final humans = [
      for (final x in h['humans'] as List) HostedHuman.from(x as Map),
    ];
    final settings = settingsFrom(
      Map<String, Object?>.from(h['settings'] as Map),
    );
    final rows = <Map<String, dynamic>>[];
    for (var from = 0; ; from += 1000) {
      final page = await cloud.db
          .from('room_inputs')
          .select()
          .eq('room_id', roomId)
          .not('step', 'is', null)
          .order('step', ascending: true)
          .order('id', ascending: true)
          .range(from, from + 999);
      rows.addAll(page);
      if (page.length < 1000) break;
    }
    final om = OnlineMatch(
      _players(humans),
      settings: settings,
      seed: h['seed'] as int,
    );
    final r = HostRunner._(cloud, roomId, humans, om, onFrame);
    var toStep = h['steps'] as int;
    final inputs = <(int, OnlineInput)>[];
    for (final row in rows) {
      final seat = r.seatOf[row['uid']];
      final step = row['step'] as int;
      toStep = max(toStep, step);
      if (seat != null) inputs.add((step, r._input(seat, row)));
      r._lastInput = max(r._lastInput, row['id'] as int);
    }
    // Same order as live: the inputs of a step, then one step of time.
    var i = 0;
    while (true) {
      while (i < inputs.length && inputs[i].$1 <= om.steps) {
        om.apply(inputs[i].$2);
        i++;
      }
      if (om.steps >= toStep && i >= inputs.length) break;
      om.advance();
    }
    await r._publish(force: true);
    r._run();
    return r;
  }

  OnlineInput _input(int seat, Map row) => OnlineInput(
    seat,
    row['kind'] as String,
    Map<String, Object?>.from(row['data'] as Map? ?? const {}),
  );

  // ---------------------------------------------------------- the loop

  Timer? _timer;
  final _clock = Stopwatch();
  int _baseSteps = 0;
  int _lastInput = 0;
  bool _busy = false, _stopped = false, _finished = false, _dirty = true;
  DateTime? _endedAt;
  DateTime _lastFetch = DateTime(0), _lastSteps = DateTime(0);

  bool get running => !_stopped;

  /// How long the room stays after the end, so every phone gets the last
  /// state before the host deletes it.
  static Duration keepAfterEnd = const Duration(seconds: 20);

  /// Tests only: how much faster than the wall clock the match runs.
  static double timeScale = 1;

  void _run() {
    _baseSteps = om.steps;
    _clock.start();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => frame());
  }

  /// A player sent something (from the realtime channel).
  void inputsArrived() => _dirty = true;

  void stop() {
    _stopped = true;
    _timer?.cancel();
  }

  /// One frame; public for tests that drive the clock themselves.
  Future<void> frame() async {
    if (_busy || _stopped) return;
    _busy = true;
    try {
      final now = DateTime.now();
      if (_dirty || now.difference(_lastFetch) > const Duration(seconds: 1)) {
        _dirty = false;
        _lastFetch = now;
        await _applyInputs();
      }
      final due =
          _baseSteps +
          (_clock.elapsedMilliseconds * timeScale / (OnlineMatch.step * 1000))
              .floor();
      for (var n = 0; om.steps < due && n < 2400; n++) {
        om.advance();
      }
      await _publish();
      if (om.match.ended && !_finished) {
        _finished = true;
        _endedAt = DateTime.now();
        await cloud.finish(roomId);
      }
      // The last state is out; the phones need nothing more from the host,
      // and the room is deleted with everything in it (nothing is kept,
      // 18 December; the server's clean-up deletes it too if this phone
      // is gone by then).
      final end = _endedAt;
      if (end != null && DateTime.now().difference(end) > keepAfterEnd) {
        stop();
        await cloud.deleteRoom(roomId);
      }
    } catch (e) {
      onError?.call(e);
    } finally {
      _busy = false;
    }
    if (!_stopped) onFrame(this);
  }

  Future<void> _applyInputs() async {
    final rows = await cloud.db
        .from('room_inputs')
        .select()
        .eq('room_id', roomId)
        .isFilter('step', null)
        .gt('id', _lastInput)
        .order('id', ascending: true);
    if (rows.isEmpty) return;
    final ids = <int>[];
    for (final row in rows) {
      final seat = seatOf[row['uid']];
      if (seat != null) om.apply(_input(seat, row));
      ids.add(row['id'] as int);
      _lastInput = max(_lastInput, row['id'] as int);
    }
    // The step they were applied at: a replay applies them at the same one.
    await cloud.db
        .from('room_inputs')
        .update({'step': om.steps})
        .inFilter('id', ids);
  }

  // ------------------------------------------------- what the phones see

  int _feedSent = 0, _logSent = 0;
  String? _publicKey;
  DateTime _publicAt = DateTime(0);
  final _privateSent = <String, String>{};

  /// The public state without its running clocks: a change in this means
  /// something happened; the clocks alone are resent every 2 seconds.
  static String _shape(Json pub) {
    final j = Map<String, Object?>.of(pub)
      ..remove('step')
      ..remove('left')
      ..remove('disc');
    final g = j['gate'];
    if (g is Map) j['gate'] = Map.of(g)..remove('left');
    return jsonEncode(j);
  }

  Future<void> _publish({bool force = false}) async {
    final db = cloud.db;
    if (force) {
      _feedSent = 0;
      _logSent = 0;
    }
    final feed = om.feed;
    final log = om.publicLog;
    final rows = [
      for (var i = _feedSent; i < feed.length; i++)
        {
          'room_id': roomId,
          'kind': 'feed',
          'idx': i,
          'body': feedJson(feed[i]),
        },
      for (var i = _logSent; i < log.length; i++)
        {
          'room_id': roomId,
          'kind': 'event',
          'idx': i,
          'body': eventJson(log[i]),
        },
    ];
    for (var i = 0; i < rows.length; i += 400) {
      await db
          .from('room_log')
          .upsert(rows.sublist(i, min(i + 400, rows.length)));
    }
    _feedSent = feed.length;
    _logSent = log.length;

    final private = <Json>[];
    for (final h in humans) {
      final p = om.privateState(seatOf[h.uid]!);
      final key = jsonEncode(p);
      if (force || _privateSent[h.uid] != key) {
        private.add({'room_id': roomId, 'uid': h.uid, 'state': p});
        _privateSent[h.uid] = key;
      }
    }
    if (private.isNotEmpty) await db.from('room_private').upsert(private);

    final pub = om.publicState();
    final shape = _shape(pub);
    final now = DateTime.now();
    if (force ||
        shape != _publicKey ||
        now.difference(_publicAt) > const Duration(seconds: 2)) {
      await db.from('room_state').upsert({'room_id': roomId, 'state': pub});
      _publicKey = shape;
      _publicAt = now;
    }
    if (force || now.difference(_lastSteps) > const Duration(seconds: 3)) {
      await db
          .from('room_host')
          .update({'steps': om.steps})
          .eq('room_id', roomId);
      _lastSteps = now;
    }
  }
}
