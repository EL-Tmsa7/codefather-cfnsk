/// Online rooms (Goal G4): the host's phone runs the match, every other
/// phone shows a copy built from what the host sends to its player.
///
/// Decisions: DECISIONS "December 12 — Goal G4 questions" (the host's phone
/// runs the match; turns go seat by seat for humans and bots; a bot's turn
/// lasts 15 seconds; votes stay hidden until everyone has voted).
///
/// * [OnlineMatch] wraps a [RoomMatch] on the host. Time moves in fixed
///   steps of [OnlineMatch.step] seconds and every player input is applied
///   at a known step, so the whole match can be rebuilt from its seed and
///   its inputs ([OnlineMatch.replay]); this is how another phone takes
///   over when the host drops (decision 25).
/// * [OnlineMatch.publicState] is what everyone may see;
///   [OnlineMatch.privateState] is what one player may see. Neither
///   reveals a hidden role or another player's night choice.
/// * [RemoteMatch] is the player's copy; its actions become inputs sent
///   to the host.
///
/// Pure Dart: the network lives in the app.
library;

import 'dart:convert';

import '../data/characters.dart';
import '../judge.dart' show Event;
import '../judges.dart' show JudgeId;
import '../match.dart' show Role, Outcome;
import 'facts.dart';
import 'match_view.dart';
import 'room_match.dart';
import 'statements.dart';
import 'story.dart';

typedef Json = Map<String, Object?>;

// ---------------------------------------------------------------- JSON

Json statementJson(Statement s) => {
  'sp': s.speaker,
  'k': s.kind.name,
  if (s.target != null) 't': s.target,
  if (s.reason != null) 'r': s.reason,
  if (s.quoted != null) 'q': s.quoted,
  if (s.votedFor != null) 'v': s.votedFor,
};

Statement statementFrom(Json j) => Statement(
  j['sp'] as int,
  StatementKind.values.byName(j['k'] as String),
  target: j['t'] as int?,
  reason: j['r'] as String?,
  quoted: j['q'] as String?,
  votedFor: j['v'] as int?,
);

Json feedJson(FeedEntry e) => {
  'r': e.round,
  'k': e.kind.name,
  'x': e.text,
  if (e.speaker != null) 'sp': e.speaker,
  if (e.catchphrase != null) 'c': e.catchphrase,
  if (e.statement != null) 'st': statementJson(e.statement!),
  if (e.clips.isNotEmpty) 'a': e.clips,
};

FeedEntry feedFrom(Json j) => FeedEntry(
  j['r'] as int,
  FeedKind.values.byName(j['k'] as String),
  j['x'] as String,
  speaker: j['sp'] as int?,
  catchphrase: j['c'] as String?,
  statement: j['st'] == null ? null : statementFrom(_map(j['st'])),
  clips: [for (final c in (j['a'] as List? ?? const [])) c as String],
);

Json eventJson(Event e) => {
  'q': e.seq,
  'r': e.round,
  'p': e.phase,
  'y': e.type,
  if (e.actor != null) 'a': e.actor,
  if (e.target != null) 't': e.target,
  if (e.claimedRole != null) 'c': e.claimedRole,
  if (e.result != null) 's': e.result,
  'v': e.visibility,
  if (e.note.isNotEmpty) 'n': e.note,
  if (e.isBot != null) 'b': e.isBot,
};

Event eventFrom(Json j) => Event(
  j['q'] as int,
  j['r'] as int,
  j['p'] as String,
  j['y'] as String,
  actor: j['a'] as int?,
  target: j['t'] as int?,
  claimedRole: j['c'] as String?,
  result: j['s'] as String?,
  visibility: j['v'] as String,
  note: j['n'] as String? ?? '',
  isBot: j['b'] as bool?,
);

Json settingsJson(RoomSettings s) => {
  'judgeOn': s.judgeOn,
  'judge': s.judge.name,
  'story': s.story.name,
  'turn': s.turnSeconds,
  'discussion': s.discussionSeconds,
  'bot': s.botTurnSeconds,
  'night': s.nightSeconds,
  'vote': s.voteSeconds,
  'botVote': s.botVoteSeconds,
  'talkWait': s.talkWaitSeconds,
};

RoomSettings settingsFrom(Json j) => RoomSettings(
  judgeOn: j['judgeOn'] as bool? ?? true,
  judge: JudgeId.values.byName(j['judge'] as String? ?? 'codefather'),
  story: StorySetting.values.byName(j['story'] as String? ?? 'short'),
  turnSeconds: _num(j['turn'], 60),
  discussionSeconds: _num(j['discussion'], 300),
  botTurnSeconds: _num(j['bot'], 15),
  nightSeconds: _num(j['night'], 90),
  voteSeconds: _num(j['vote'], 15),
  botVoteSeconds: _num(j['botVote'], 5),
  talkWaitSeconds: _num(j['talkWait'], 10),
  online: true,
);

Json _verdictJson(Verdict v) => {
  'p': v.prison,
  'o': v.out,
  'b': [
    for (final e in v.ballots.entries) [e.key, e.value],
  ],
  'a': [
    for (final e in v.approvals.entries) [e.key, e.value],
  ],
  'e': v.eligible,
};

Verdict _verdictFrom(Json j) => Verdict(
  prison: j['p'] as bool,
  out: _ints(j['o']),
  ballots: _intMap(j['b']),
  approvals: _intMap(j['a']),
  eligible: j['e'] as int,
);

Json _lineJson(EndLine l) => {'s': l.speaker, 'x': l.text, 'a': l.clips};
EndLine _lineFrom(Json j) => EndLine(j['s'] as String, j['x'] as String, [
  for (final c in j['a'] as List) c as String,
]);

Json _summaryJson(MatchSummary s) => {
  'o': s.outcome.name,
  'r': s.reason,
  'seats': [
    for (final x in s.seats)
      {
        's': x.info.seat,
        'c': x.info.character.id,
        'n': x.info.realName,
        'role': x.role.name,
        'alive': x.alive,
      },
  ],
  'story': s.story.map(_lineJson).toList(),
  'judge': s.judge.map(_lineJson).toList(),
};

MatchSummary _summaryFrom(Json j) => MatchSummary(
  Outcome.values.byName(j['o'] as String),
  j['r'] as String,
  [
    for (final x in (j['seats'] as List).map(_map))
      SeatSummary(
        SeatInfo(
          x['s'] as int,
          characterById(x['c'] as int),
          x['n'] as String?,
        ),
        Role.values.byName(x['role'] as String),
        x['alive'] as bool,
      ),
  ],
  [for (final l in (j['story'] as List).map(_map)) _lineFrom(l)],
  [for (final l in (j['judge'] as List).map(_map)) _lineFrom(l)],
);

Json _map(Object? o) => Map<String, Object?>.from(o as Map);
double _num(Object? o, double fallback) =>
    o == null ? fallback : (o as num).toDouble();
List<int> _ints(Object? o) => [
  for (final x in (o as List? ?? const [])) x as int,
];
Map<int, int> _intMap(Object? o) => {
  for (final p in (o as List? ?? const [])) (p as List)[0] as int: p[1] as int,
};

// ------------------------------------------------------------- the host

/// One action of a player, as the host receives it. The host fills [seat]
/// from who sent it; a phone never names its own seat.
class OnlineInput {
  final int seat;

  /// ack (a held moment, the morning, a verdict), ready (to vote), night
  /// (a night choice), done (end of a night turn), vote, prison, say, ask.
  final String kind;
  final Json data;
  const OnlineInput(this.seat, this.kind, [this.data = const {}]);

  Json toJson() => {'kind': kind, 'data': data};
}

/// The match on the host's phone.
class OnlineMatch {
  /// Seconds per step. The host applies the waiting inputs, then moves
  /// time one step; a replay does exactly the same.
  static const step = .25;

  /// How long a held moment, the morning or a verdict waits for the humans
  /// who have not pressed (a disconnected player must not block the match);
  /// with no living human (only spectators) it waits [emptyGateSeconds].
  static const gateSeconds = 45.0, emptyGateSeconds = 8.0;

  final RoomMatch match;
  int steps = 0;

  /// Who pressed "continue" at the current waiting moment.
  final acks = <int>{};

  /// Who pressed "ready to vote" today.
  final ready = <int>{};
  List<int> gateNeed = const [];
  double gateLeft = 0;
  Object? _gate;
  int? _readyRound;

  OnlineMatch(
    List<HumanPlayer> humans, {
    RoomSettings settings = const RoomSettings(),
    required int seed,
  }) : match = RoomMatch(
         humans,
         settings: settings.copyWith(online: true),
         seed: seed,
       ) {
    _sync();
  }

  /// Rebuilds the match from its start and its inputs ([step], input) in
  /// the order they were applied, then moves time to [toStep].
  static OnlineMatch replay(
    List<HumanPlayer> humans,
    RoomSettings settings,
    int seed,
    List<(int, OnlineInput)> inputs,
    int toStep,
  ) {
    final o = OnlineMatch(humans, settings: settings, seed: seed);
    var i = 0;
    while (true) {
      while (i < inputs.length && inputs[i].$1 <= o.steps) {
        o.apply(inputs[i].$2);
        i++;
      }
      if (o.steps >= toStep && i >= inputs.length) break;
      o.advance();
    }
    return o;
  }

  /// Applies one input; false when it is not allowed now (it changes
  /// nothing). Never throws.
  bool apply(OnlineInput i) {
    final ok = _apply(i);
    _sync();
    return ok;
  }

  /// Moves time one step.
  void advance() {
    match.tick(step);
    if (_gate != null) gateLeft -= step;
    steps++;
    _sync();
  }

  bool _apply(OnlineInput i) {
    final m = match;
    final seat = i.seat;
    final t = m.currentTurn;
    final mine = t != null && m.turnStarted && !t.bot && t.seat == seat;
    try {
      switch (i.kind) {
        case 'ack':
          if (_gate == null || !gateNeed.contains(seat)) return false;
          return acks.add(seat);
        case 'ready':
          if (m.phase != RoomPhase.discussion ||
              !m.livingHumans.contains(seat)) {
            return false;
          }
          // {'on': false} takes it back (pressed by mistake).
          if (i.data['on'] == false) return ready.remove(seat);
          return ready.add(seat);
        case 'night':
          m.confirmNightFor(seat, i.data['t'] as int?);
          return true;
        case 'done':
          m.endNightFor(seat);
          return true;
        case 'vote':
          if (!mine || t.kind != TurnKind.vote) return false;
          m.castVote(i.data['t'] as int?);
          return true;
        case 'prison':
          if (!mine || t.kind != TurnKind.prison) return false;
          m.castPrison(_boolMap(i.data['a']));
          return true;
        case 'say':
          final s = statementFrom(_map(i.data['st']));
          if (s.speaker != seat || !_honest(s)) return false;
          m.speak(s);
          return true;
        case 'ask':
          m.askJudge(seat);
          return true;
      }
    } on StateError {
      return false;
    } on ArgumentError {
      return false;
    } on TypeError {
      return false; // a malformed input
    }
    return false;
  }

  /// A sentence may only carry a ready-made reason or quote: the words
  /// come from the match, never from the sender (هـ-5).
  bool _honest(Statement s) {
    final m = match;
    if (s.kind.needsTarget && s.target == null) return false;
    if (s.reason != null) {
      final target = s.target;
      final ok = m
          .reasonsFor(s.kind, s.speaker, target)
          .any((f) => f.text == s.reason);
      if (!ok) return false;
    }
    if (s.kind == StatementKind.challenge) {
      final ok = m
          .challengeable(s.speaker)
          .any(
            (f) =>
                f.speaker == s.target &&
                (f.statement?.sentence(m.name) ?? f.text) == s.quoted,
          );
      if (!ok) return false;
    } else if (s.quoted != null) {
      return false;
    }
    return true;
  }

  static Map<int, bool> _boolMap(Object? o) => {
    for (final p in (o as List? ?? const []))
      (p as List)[0] as int: p[1] as bool,
  };

  /// The moments that wait for the humans: a held phase (role card, night
  /// falling, «مسكتكم»), the morning news, a verdict.
  Object? _gateToken() {
    final m = match;
    if (m.ended) return null;
    if (m.holding) return ('hold', m.phase, m.round);
    if (m.phase == RoomPhase.morning) return ('morning', m.round);
    if (m.phase == RoomPhase.verdict) return ('verdict', m.verdict);
    return null;
  }

  void _sync() {
    final m = match;
    for (var guard = 0; guard < 16; guard++) {
      final g = _gateToken();
      if (g != _gate) {
        _gate = g;
        acks.clear();
        if (g != null) {
          gateNeed = m.phase == RoomPhase.roleReveal
              ? m.humanSeats
              : m.livingHumans;
          gateLeft = gateNeed.isEmpty ? emptyGateSeconds : gateSeconds;
        } else {
          gateNeed = const [];
        }
      }
      if (g == null) break;
      final all = gateNeed.isNotEmpty && gateNeed.every(acks.contains);
      if (!all && gateLeft > 0) break;
      if (m.holding) {
        m.release();
      } else {
        m.continueGame();
      }
    }
    if (m.phase == RoomPhase.discussion) {
      if (_readyRound != m.round) {
        _readyRound = m.round;
        ready.clear();
      }
      final need = m.livingHumans;
      if (need.isNotEmpty && need.every(ready.contains) && m.botsQuiet) {
        m.endDiscussion();
        _sync();
      }
    }
  }

  // ------------------------------------------------------ what is sent

  /// What every phone in the room may see (players and spectators).
  Json publicState() {
    final m = match;
    final t = m.currentTurn;
    final v = m.verdict;
    final s = m.summary;
    return {
      'step': steps,
      'phase': m.phase.name,
      'round': m.round,
      'holding': m.holding,
      'settings': settingsJson(m.settings),
      'seats': [
        for (final x in m.allSeats)
          {'s': x, 'c': m.seats[x]!.character.id, 'b': m.seats[x]!.isBot},
      ],
      'alive': m.living,
      // Roles of the dead, the expelled and the jailed are always public
      // (A07, V01).
      'revealed': [
        for (final x in m.allSeats)
          if (!m.alive.contains(x)) [x, m.roleOf(x).name],
      ],
      'turn': t == null ? null : {'s': t.seat, 'k': t.kind.name, 'b': t.bot},
      'started': m.turnStarted,
      'nightOpen': m.nightOpen,
      'nightLeft': m.nightLeft,
      'left': m.turnLeft,
      'done': m.doneTurns,
      'disc': m.discussionLeft,
      'botsDone': m.botsDone,
      'asked': m.askedToday,
      'hintOpen': m.hintAvailable,
      'canAsk': m.canAsk,
      'hint': m.hintTarget,
      'verdict': v == null ? null : _verdictJson(v),
      'accused': m.accused,
      'reasons': [
        for (final e in m.gotchaReasons.entries) [e.key, e.value],
      ],
      'phaseFeed': m.phaseFeed,
      'feedLen': m.feed.length,
      'logLen': m.game.publicEvents.length,
      'gate': _gate == null
          ? null
          : {
              'need': gateNeed,
              'acked': [...acks]..sort(),
              'left': gateLeft,
            },
      'ready': [...ready]..sort(),
      'readyBots': m.phase == RoomPhase.discussion ? m.readyBots : 0,
      'summary': s == null ? null : _summaryJson(s),
    };
  }

  /// What only the player in [seat] may see.
  Json privateState(int seat) {
    final m = match;
    final role = m.roleOf(seat);
    final night = m.phase == RoomPhase.night;
    final myNight = m.nightOpen && m.nightWaiting.contains(seat);
    final options = myNight ? m.nightOptions(seat) : const <int>[];
    return {
      'seat': seat,
      'role': role.name,
      'mates': m.mafiaTeammates(seat),
      'opts': options,
      if (role == Role.mafia && night)
        'picks': [
          for (final e in m.mafiaTeamPicks().entries) [e.key, e.value],
        ],
      'myNight': myNight,
      if (role == Role.mafia && myNight)
        'agree': [
          for (final o in [0, ...options]) [o, m.botsAgreeWith(o)],
        ],
      if (myNight && m.sawOf(seat) != null) 'saw': m.sawOf(seat),
      if (m.phase == RoomPhase.discussion) ...{
        'talkWait': m.talkWait(seat),
        'reply': m.owesReply(seat),
      },
      if (role == Role.doctor) 'prev': m.previousProtection,
      if (role == Role.mafia) 'targetless': m.targetless,
    };
  }

  /// The feed and the public events, for the rows the phones read.
  List<FeedEntry> get feed => match.feed;
  List<Event> get publicLog => match.publicLog;
}

// ---------------------------------------------------- a player's copy

/// An online player's (or spectator's) copy of the match. The app feeds it
/// the public state, the player's private state, the feed and the public
/// events; its actions are sent to the host through [send].
class RemoteMatch implements MatchView {
  final void Function(String kind, Json data) send;
  RemoteMatch(this.send);

  @override
  RoomSettings settings = const RoomSettings(online: true);
  @override
  Map<int, SeatInfo> seats = const {};
  @override
  RoomPhase phase = RoomPhase.roleReveal;
  @override
  int round = 1;
  @override
  Set<int> alive = {};
  @override
  final feed = <FeedEntry>[];
  @override
  final publicLog = <Event>[];
  @override
  int phaseFeed = 0;
  @override
  PrivateTurn? currentTurn;
  String? _turnKey;
  @override
  bool turnStarted = false, holding = false;
  @override
  bool nightOpen = false;
  @override
  double nightLeft = 0;
  bool _myNight = false;
  double _talkWait = 0;
  bool _reply = false;
  PrivateTurn? _hostTurn;
  bool _hostStarted = false;
  double _hostLeft = 0;
  PrivateTurn? _nightTurn;
  int? _nightTurnRound;
  @override
  List<int> doneTurns = const [];
  @override
  double turnLeft = 0, discussionLeft = 0;
  @override
  bool botsDone = false, askedToday = false, hintAvailable = false;
  bool _canAsk = false;
  @override
  int? hintTarget;
  @override
  Verdict? verdict;
  String? _verdictKey;
  @override
  List<int> accused = const [];
  @override
  Map<int, String?> gotchaReasons = const {};
  @override
  MatchSummary? summary;

  /// Public: how far the host is, how many feed lines and public events
  /// exist (the app fetches the missing ones).
  int step = 0, feedLen = 0, logLen = 0;

  /// The current waiting moment: who must press, who did, time left.
  List<int> gateNeed = const [], gateAcked = const [];
  double gateLeft = 0;
  bool get gateOpen => gateNeed.isNotEmpty || gateLeft > 0;
  List<int> readySeats = const [];
  int _readyBots = 0;
  @override
  int get readyCount => readySeats.length + _readyBots;
  @override
  int get readyTotal => living.length;
  @override
  bool get readyPressed => isReady;
  @override
  void toggleReady() => send('ready', {'on': !isReady});
  final _revealed = <int, Role>{};

  // Private.
  /// This phone's seat; null for a spectator who joined late.
  int? me;
  Role? myRole;
  List<int> _mates = const [], _options = const [];
  Map<int, int> _picks = const {};
  Map<int, bool> _agree = const {};
  @override
  bool? detectiveSawMafia;
  @override
  int? previousProtection;
  @override
  int targetless = 0;

  bool get loaded => seats.isNotEmpty;

  void applyPublic(Json j) {
    step = j['step'] as int;
    phase = RoomPhase.values.byName(j['phase'] as String);
    round = j['round'] as int;
    holding = j['holding'] as bool;
    settings = settingsFrom(_map(j['settings']));
    seats = {
      for (final x in (j['seats'] as List).map(_map))
        x['s'] as int: SeatInfo(
          x['s'] as int,
          characterById(x['c'] as int),
          // Real names stay hidden until the end; '' marks a human.
          x['b'] as bool ? null : '',
        ),
    };
    alive = {..._ints(j['alive'])};
    _revealed
      ..clear()
      ..addAll({
        for (final p in (j['revealed'] as List))
          (p as List)[0] as int: Role.values.byName(p[1] as String),
      });
    // The same turn stays the same object (the screens compare turns).
    final t = j['turn'];
    final tKey = t == null ? null : '$round ${jsonEncode(t)}';
    if (tKey != _turnKey) {
      _turnKey = tKey;
      _hostTurn = t == null
          ? null
          : PrivateTurn(
              _map(t)['s'] as int,
              TurnKind.values.byName(_map(t)['k'] as String),
              bot: _map(t)['b'] as bool,
            );
    }
    _hostStarted = j['started'] as bool;
    nightOpen = j['nightOpen'] as bool? ?? false;
    nightLeft = _num(j['nightLeft'], 0);
    _hostLeft = _num(j['left'], 0);
    doneTurns = _ints(j['done']);
    discussionLeft = _num(j['disc'], 0);
    botsDone = j['botsDone'] as bool;
    askedToday = j['asked'] as bool;
    hintAvailable = j['hintOpen'] as bool;
    _canAsk = j['canAsk'] as bool;
    hintTarget = j['hint'] as int?;
    // The same verdict stays the same object: the screens remember which
    // verdict they already showed (the gate scene, the vote count).
    final vj = j['verdict'];
    final vKey = vj == null ? null : jsonEncode(vj);
    if (vKey != _verdictKey) {
      _verdictKey = vKey;
      verdict = vj == null ? null : _verdictFrom(_map(vj));
    }
    accused = _ints(j['accused']);
    gotchaReasons = {
      for (final p in (j['reasons'] as List))
        (p as List)[0] as int: p[1] as String?,
    };
    phaseFeed = j['phaseFeed'] as int;
    feedLen = j['feedLen'] as int;
    logLen = j['logLen'] as int;
    // A phone that took over as host rebuilt the match from the saved
    // inputs and may be a few seconds behind: lines past its count go.
    if (feed.length > feedLen) feed.removeRange(feedLen, feed.length);
    if (publicLog.length > logLen) {
      publicLog.removeRange(logLen, publicLog.length);
    }
    final g = j['gate'];
    gateNeed = g == null ? const [] : _ints(_map(g)['need']);
    gateAcked = g == null ? const [] : _ints(_map(g)['acked']);
    gateLeft = g == null ? 0 : _num(_map(g)['left'], 0);
    readySeats = _ints(j['ready']);
    _readyBots = j['readyBots'] as int? ?? 0;
    summary = j['summary'] == null ? null : _summaryFrom(_map(j['summary']));
    _syncTurn();
  }

  void applyPrivate(Json? j) {
    if (j == null) return;
    me = j['seat'] as int;
    myRole = Role.values.byName(j['role'] as String);
    _mates = _ints(j['mates']);
    _options = _ints(j['opts']);
    _picks = _intMap(j['picks']);
    _agree = {
      for (final p in (j['agree'] as List? ?? const []))
        (p as List)[0] as int: p[1] as bool,
    };
    detectiveSawMafia = j['saw'] as bool?;
    previousProtection = j['prev'] as int?;
    targetless = j['targetless'] as int? ?? 0;
    _myNight = j['myNight'] as bool? ?? false;
    _talkWait = _num(j['talkWait'], 0);
    _reply = j['reply'] as bool? ?? false;
    _syncTurn();
  }

  /// The turn this phone shows: the host's turn (vote, prison), or during
  /// the shared night this player's own night while he has not finished.
  void _syncTurn() {
    if (nightOpen) {
      if (_myNight && me != null) {
        if (_nightTurnRound != round || _nightTurn?.seat != me) {
          _nightTurnRound = round;
          _nightTurn = PrivateTurn(me!, TurnKind.night);
        }
        currentTurn = _nightTurn;
        turnStarted = true;
        turnLeft = nightLeft;
      } else {
        currentTurn = null;
        turnStarted = false;
        turnLeft = 0;
      }
      return;
    }
    currentTurn = _hostTurn;
    turnStarted = _hostStarted;
    turnLeft = _hostLeft;
  }

  @override
  double talkWait(int seat) => seat == me ? _talkWait : 0;
  @override
  bool owesReply(int seat) => seat == me && _reply;

  /// Adds feed line [index] (lines may arrive twice or out of order).
  void putFeed(int index, Json j) => _put(feed, index, feedFrom(j));
  void putEvent(int index, Json j) => _put(publicLog, index, eventFrom(j));

  static void _put<T>(List<T> list, int index, T value) {
    if (index < list.length) {
      list[index] = value;
    } else if (index == list.length) {
      list.add(value);
    }
    // A gap: the app fetches the missing lines in order.
  }

  /// A living player on this phone (not a spectator).
  bool get playing => me != null && alive.contains(me);
  bool get acked => me != null && gateAcked.contains(me);
  bool get isReady => me != null && readySeats.contains(me);

  @override
  bool get ended => phase == RoomPhase.ended;
  @override
  List<int> get living => alive.toList()..sort();
  @override
  List<int> get livingHumans => [
    for (final s in living)
      if (!seats[s]!.isBot) s,
  ];
  @override
  List<int> get allSeats => [for (var s = 1; s <= 15; s++) s];
  @override
  bool get canAsk => _canAsk && playing;
  @override
  String name(int seat) => seats[seat]!.character.name;

  /// Roles this phone may know: its own, its Mafia teammates, the dead,
  /// and everyone at the end.
  @override
  Role roleOf(int seat) {
    final s = summary;
    if (s != null) return s.seats.firstWhere((x) => x.info.seat == seat).role;
    if (seat == me && myRole != null) return myRole!;
    if (_mates.contains(seat)) return Role.mafia;
    final r = _revealed[seat];
    if (r == null) throw StateError('Hidden role');
    return r;
  }

  @override
  int? get nightVictim => nightVictimIn(publicLog);
  @override
  Event get endEvent => publicLog.lastWhere((e) => e.type == 'GAME_END');

  @override
  List<int> nightOptions(int seat) => seat == me ? _options : const [];
  @override
  Map<int, int> mafiaTeamPicks() => _picks;
  @override
  List<int> mafiaTeammates(int seat) => seat == me ? _mates : const [];
  @override
  bool botsAgreeWith(int pick) => _agree[pick] ?? true;

  @override
  int? lastVoteOf(int seat) => lastVoteIn(publicLog, seat);
  @override
  List<int> askWhyTargets(int speaker) =>
      askWhyTargetsIn(publicLog, living, speaker);
  @override
  List<FeedEntry> challengeable(int speaker) =>
      challengeableIn(feed, round, speaker);
  @override
  List<Fact> reasonsFor(StatementKind kind, int speaker, int? target) =>
      reasonsIn(publicLog, name, kind, speaker, target);

  // Actions: inputs for the host.
  @override
  void startTurn() {}
  @override
  void endTurn() => send('done', const {});
  @override
  void confirmNight(int? target) => send('night', {'t': target});
  @override
  void castVote(int? target) => send('vote', {'t': target});
  @override
  void castPrison(Map<int, bool> approve) => send('prison', {
    'a': [
      for (final e in approve.entries) [e.key, e.value],
    ],
  });
  @override
  void speak(Statement s) => send('say', {'st': statementJson(s)});
  @override
  void askJudge(int requester) => send('ask', const {});

  /// "I am ready to vote" (the discussion ends when every living human is).
  @override
  void endDiscussion() => send('ready', const {});

  /// "Continue" at a waiting moment (the role card, the night falling,
  /// the morning, «مسكتكم», a verdict).
  @override
  void continueGame() => send('ack', const {});
  void ack() => continueGame();

  /// Moves the local timers between two updates from the host.
  @override
  void tick(double seconds) {
    if (ended) return;
    if (gateLeft > 0) gateLeft = (gateLeft - seconds).clamp(0, double.infinity);
    if (holding) return;
    if (nightOpen) {
      nightLeft = (nightLeft - seconds).clamp(0, double.infinity);
    }
    if (turnStarted) {
      turnLeft = (turnLeft - seconds).clamp(0, double.infinity);
    } else if (phase == RoomPhase.discussion) {
      discussionLeft = (discussionLeft - seconds).clamp(0, double.infinity);
      _talkWait = (_talkWait - seconds).clamp(0, double.infinity);
    }
  }
}
