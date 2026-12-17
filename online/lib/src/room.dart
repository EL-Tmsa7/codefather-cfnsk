// One room on one phone: the lobby, the live copy of the match, who is
// connected, and taking over when the host drops.
import 'dart:async';

import 'package:codefather_core/room.dart';
import 'package:supabase/supabase.dart';

import 'api.dart';
import 'host.dart';

class OnlineRoom {
  final Cloud cloud;
  final String id;

  /// How long the host may be missing before the longest-connected player
  /// takes over (decision 25).
  static const hostGrace = Duration(seconds: 6);

  /// The host writes the public state at least every 2 seconds. A host
  /// that is still connected but silent this long (its app is in the
  /// background, its screen is off) is replaced too (found in the browser,
  /// 12 December: a hidden tab ran about once a minute).
  static const hostSilence = Duration(seconds: 10);
  DateTime _lastHostWord = DateTime.now();

  OnlineRoom(this.cloud, this.id);

  RoomInfo? info;
  List<LobbyPlayer> players = const [];
  List<int> taken = const [];
  int? myPick;

  /// The copy of the match this phone shows (the host's too).
  RemoteMatch? match;

  /// Set while this phone runs the match.
  HostRunner? runner;

  /// The realtime channel is joined.
  bool connected = false;

  /// Who is connected now: player id -> since when.
  final online = <String, DateTime>{};
  String? lastError;

  final _changes = StreamController<void>.broadcast();
  final _reactions = StreamController<String>.broadcast();
  Stream<void> get changes => _changes.stream;
  Stream<String> get reactions => _reactions.stream;

  String get me => cloud.uid;
  bool get isHost => info?.host == me;
  bool get hosting => runner != null;
  String get status => info?.status ?? 'lobby';
  LobbyPlayer? get myPlayer => players.where((p) => p.uid == me).firstOrNull;
  bool get late => myPlayer?.late ?? false;

  RealtimeChannel? _channel;
  Timer? _ticker;
  final _since = DateTime.now().toUtc();
  DateTime? _hostMissing;
  bool _taking = false, _closed = false;
  Future<void> _sending = Future.value();

  void _changed() {
    if (!_closed) _changes.add(null);
  }

  Future<void> open() async {
    await _reload();
    _subscribe();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!hosting) match?.tick(.25);
      _watchHost();
      _backup();
      _changed();
    });
  }

  // ------------------------------------------------- backup reading
  // Live updates can be dropped on the way (seen with the cloud project,
  // 12 December: the host never saw the guest's pick). Every 3 seconds
  // without one, the phone reads the room itself.

  static const backupEvery = Duration(seconds: 3);
  DateTime _lastEvent = DateTime.now(), _lastPoll = DateTime(0);
  int? _seenStep;
  bool _polling = false;

  Future<void> _backup() async {
    final now = DateTime.now();
    if (_polling || _closed || now.difference(_lastPoll) < backupEvery) return;
    final lobby = status == 'lobby';
    final playing = status == 'playing' && !hosting;
    if (!lobby && !playing) return;
    if (playing && now.difference(_lastEvent) < backupEvery) return;
    _lastPoll = now;
    _polling = true;
    try {
      final row = await cloud.db
          .from('rooms')
          .select()
          .eq('id', id)
          .maybeSingle();
      if (row == null) {
        _gone();
        return;
      }
      await _onRoom(row);
      await _reloadPlayers();
      final m = match;
      if (status != 'playing' || hosting || m == null) return;
      final st = await cloud.db
          .from('room_state')
          .select()
          .eq('room_id', id)
          .maybeSingle();
      if (st != null) _publicArrived(Map<String, Object?>.from(st['state']));
      final pv = await cloud.db
          .from('room_private')
          .select()
          .eq('room_id', id)
          .eq('uid', me)
          .maybeSingle();
      if (pv != null) m.applyPrivate(Map<String, Object?>.from(pv['state']));
      await _fetchLog();
    } catch (e) {
      lastError = '$e';
    } finally {
      _polling = false;
      _changed();
    }
  }

  /// A public state from the host, live or read back. The host's step
  /// moving on means the host is alive (no clock comparison between
  /// phones and the server).
  void _publicArrived(Json state) {
    final m = match;
    if (m == null || hosting) return;
    final step = state['step'] as int?;
    if (step != null && step != _seenStep) {
      _seenStep = step;
      _lastHostWord = DateTime.now();
    }
    m.applyPublic(state);
    if (m.feed.length < m.feedLen || m.publicLog.length < m.logLen) {
      _fetchLog();
    }
  }

  Future<void> close() async {
    _closed = true;
    _ticker?.cancel();
    runner?.stop();
    runner = null;
    final ch = _channel;
    if (ch != null) await cloud.db.removeChannel(ch);
  }

  /// Reads the room again; false when it is gone.
  Future<bool> _readRoom() async {
    final i = await cloud.room(id);
    if (i == null) {
      if (info == null) throw StateError('room gone');
      _gone();
      return false;
    }
    info = i;
    return true;
  }

  /// The room was deleted (after the match, or by the clean-up: nothing is
  /// kept, 18 December). An ended match stays on the screen; anything
  /// else shows as cancelled.
  void _gone() {
    final i = info;
    if (i == null || i.status == 'ended' || i.status == 'cancelled') return;
    runner?.stop();
    runner = null;
    info = RoomInfo(i.id, i.code, i.host, 'cancelled', i.settings, i.startedAt);
    _changed();
  }

  Future<void> _reload() async {
    if (!await _readRoom()) return;
    await _reloadPlayers();
    if (status != 'lobby' && status != 'cancelled') await _loadMatch();
    _changed();
  }

  int _playersVersion = 0;

  /// Refreshes the lobby; when refreshes overlap, only the newest counts.
  Future<void> _reloadPlayers() async {
    final v = ++_playersVersion;
    final p = await cloud.players(id);
    final lobby = status == 'lobby';
    final t = lobby ? await cloud.taken(id) : taken;
    final mine = lobby ? await cloud.myPick(id) : myPick;
    if (v != _playersVersion) return;
    players = p;
    taken = t;
    myPick = mine;
    _changed();
  }

  Future<void> _loadMatch() async {
    if (isHost && status == 'playing' && !hosting && !_starting) {
      // Everyone, the host too, was gone for a minute: the match is
      // cancelled, not resumed (ز-5; found in the browser, 12 December).
      if (await cloud.cancel(id)) {
        await _readRoom();
        _changed();
        return;
      }
      await _host(resume: true);
      return;
    }
    if (hosting) return;
    final m = match ??= RemoteMatch(_send);
    final st = await cloud.db
        .from('room_state')
        .select()
        .eq('room_id', id)
        .maybeSingle();
    if (st != null) {
      final at = DateTime.tryParse(st['updated_at'] as String? ?? '');
      // A state written long ago does not count as the host speaking now.
      if (at == null ||
          DateTime.now().toUtc().difference(at.toUtc()) < hostSilence) {
        _lastHostWord = DateTime.now();
      }
      m.applyPublic(Map<String, Object?>.from(st['state']));
    }
    final pv = await cloud.db
        .from('room_private')
        .select()
        .eq('room_id', id)
        .eq('uid', me)
        .maybeSingle();
    if (pv != null) m.applyPrivate(Map<String, Object?>.from(pv['state']));
    await _fetchLog();
  }

  /// Fetches the feed lines and public events this phone is missing.
  Future<void> _fetchLog() async {
    final m = match;
    if (m == null || hosting) return;
    for (final kind in ['feed', 'event']) {
      final have = kind == 'feed' ? m.feed.length : m.publicLog.length;
      final rows = await cloud.db
          .from('room_log')
          .select()
          .eq('room_id', id)
          .eq('kind', kind)
          .gte('idx', have)
          .order('idx', ascending: true);
      for (final r in rows) {
        final body = Map<String, Object?>.from(r['body'] as Map);
        if (kind == 'feed') {
          m.putFeed(r['idx'] as int, body);
        } else {
          m.putEvent(r['idx'] as int, body);
        }
      }
    }
    _changed();
  }

  void _subscribe() {
    PostgresChangeFilter room(String column) => PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: column,
      value: id,
    );
    final ch = cloud.db.channel(
      'room:$id',
      opts: RealtimeChannelConfig(key: me),
    );
    ch
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'rooms',
        filter: room('id'),
        callback: (p) => _onRoom(p.newRecord),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'room_players',
        filter: room('room_id'),
        callback: (_) => _reloadPlayers(),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'room_state',
        filter: room('room_id'),
        callback: (p) {
          final m = match;
          if (hosting || m == null || p.newRecord.isEmpty) return;
          _lastEvent = DateTime.now();
          _publicArrived(Map<String, Object?>.from(p.newRecord['state']));
          _changed();
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'room_private',
        filter: room('room_id'),
        callback: (p) {
          if (hosting || p.newRecord['uid'] != me) return;
          match?.applyPrivate(Map<String, Object?>.from(p.newRecord['state']));
          _changed();
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'room_log',
        filter: room('room_id'),
        callback: (p) {
          final m = match;
          final r = p.newRecord;
          if (hosting || m == null || r.isEmpty) return;
          final body = Map<String, Object?>.from(r['body'] as Map);
          if (r['kind'] == 'feed') {
            m.putFeed(r['idx'] as int, body);
          } else {
            m.putEvent(r['idx'] as int, body);
          }
          _changed();
        },
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'room_reactions',
        filter: room('room_id'),
        callback: (p) => _reactions.add(p.newRecord['emoji'] as String),
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'room_inputs',
        filter: room('room_id'),
        callback: (_) => runner?.inputsArrived(),
      )
      ..onPresenceSync((_) => _onPresence())
      ..subscribe((status, error) async {
        if (_closed) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          connected = true;
          await ch.track({'uid': me, 'since': _since.toIso8601String()});
          await _reload(); // catch up on what happened while away
        } else {
          connected = false;
        }
        _changed();
      });
    _channel = ch;
  }

  void _onPresence() {
    final ch = _channel;
    if (ch == null) return;
    online.clear();
    for (final s in ch.presenceState()) {
      for (final p in s.presences) {
        final uid = p.payload['uid'] as String?;
        final since = DateTime.tryParse(p.payload['since'] as String? ?? '');
        if (uid == null || since == null) continue;
        final had = online[uid];
        online[uid] = had == null || since.isBefore(had) ? since : had;
      }
    }
    _changed();
  }

  Future<void> _onRoom(Map<String, dynamic> row) async {
    if (row.isEmpty) return;
    final was = info;
    info = RoomInfo.from(row);
    // A new host, or the match just started: the host's silence counts
    // from now (found in the browser, 12 December: the guest took over
    // seconds after the start, counting from when it opened the lobby).
    if (was?.host != info!.host || was?.status != info!.status) {
      _lastHostWord = DateTime.now();
    }
    if (hosting && info!.host != me) {
      // Another phone took over while this one was away.
      runner?.stop();
      runner = null;
    }
    if (was?.status != info!.status && info!.status != 'lobby') {
      await _loadMatch();
    }
    _changed();
  }

  // --------------------------------------------------------- the host

  /// The host pressed Start.
  bool _starting = false;

  Future<void> start({int? seed}) async {
    _starting = true;
    try {
      await _start(seed);
    } finally {
      _starting = false;
    }
  }

  Future<void> _start(int? seed) async {
    await cloud.start(id);
    await _readRoom();
    final settings = settingsFrom(info!.settings);
    match ??= RemoteMatch(_send);
    runner = await HostRunner.begin(
      cloud,
      id,
      settings,
      onFrame: _hostFrame,
      seed: seed,
    );
    _changed();
  }

  Future<void> _host({required bool resume}) async {
    match ??= RemoteMatch(_send);
    runner = await HostRunner.resume(cloud, id, onFrame: _hostFrame);
    _changed();
  }

  /// The host's own screen reads the match directly (no round trip).
  void _hostFrame(HostRunner r) {
    final m = match;
    if (m == null || r != runner) return;
    final om = r.om;
    m.applyPublic(om.publicState());
    m.applyPrivate(om.privateState(r.seatOf[me]!));
    for (var i = m.feed.length; i < om.feed.length; i++) {
      m.putFeed(i, feedJson(om.feed[i]));
    }
    final log = om.publicLog;
    for (var i = m.publicLog.length; i < log.length; i++) {
      m.putEvent(i, eventJson(log[i]));
    }
    _changed();
  }

  /// Every 250 ms: is the host still here? If not, and this phone has been
  /// connected the longest, it takes over (25); if nobody ran the match
  /// for a minute, everyone had dropped and the match is cancelled (ز-5).
  Future<void> _watchHost() async {
    final i = info;
    if (i == null || i.status != 'playing' || isHost || !connected || late) {
      _hostMissing = null;
      return;
    }
    final now = DateTime.now();
    final silent = now.difference(_lastHostWord) > hostSilence;
    if (online.containsKey(i.host) && !silent) {
      _hostMissing = null;
      return;
    }
    _hostMissing ??= now;
    if (!silent && now.difference(_hostMissing!) < hostGrace) return;
    if (_taking) return;
    final candidates =
        players
            .where(
              (p) => !p.late && p.uid != i.host && online.containsKey(p.uid),
            )
            .toList()
          ..sort((a, b) {
            final c = online[a.uid]!.compareTo(online[b.uid]!);
            return c != 0 ? c : a.uid.compareTo(b.uid);
          });
    if (candidates.isEmpty || candidates.first.uid != me) return;
    _taking = true;
    try {
      if (await cloud.cancel(id)) {
        await _readRoom();
      } else if (await cloud.takeHost(id, i.host)) {
        if (await _readRoom()) await _host(resume: true);
      }
    } catch (e) {
      lastError = '$e';
    } finally {
      _taking = false;
      _hostMissing = null;
      _lastHostWord = DateTime.now();
      _changed();
    }
  }

  // -------------------------------------------------------- the player

  void _send(String kind, Json data) {
    _sending = _sending.then((_) async {
      try {
        await cloud.sendInput(id, kind, data);
        runner?.inputsArrived();
      } catch (e) {
        lastError = '$e';
        _changed();
      }
    });
  }

  Future<void> pick(int character) async {
    await cloud.pick(id, character);
    await _reloadPlayers();
  }

  /// A quick emoji to everyone (visual only); it comes back to this phone
  /// with the others' through the live channel.
  Future<void> react(String emoji) async {
    try {
      await cloud.react(id, emoji);
    } catch (e) {
      lastError = '$e';
      _changed();
    }
  }

  /// Leaves the room: from the lobby the seat is freed (the host's leaving
  /// closes the room); during a match the seat waits (د-9).
  Future<void> leave() async {
    if (status == 'lobby') {
      if (isHost) {
        await cloud.cancel(id);
      } else {
        await cloud.leave(id);
      }
    }
    await close();
  }
}
