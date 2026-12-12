/// The match controller of a room (Goal G2): humans and bots on one phone.
///
/// Pure Dart, no Flutter, so the online rooms (G4) can run the same logic
/// on the host. Time only moves when [RoomMatch.tick] is called, so tests
/// are exact. Rules: Task 1 rules plus the room rules in PROJECT ("Task 2
/// game rules" and "One-phone match"); decisions in DECISIONS
/// ("December 9 — Goal G2").
library;

import 'dart:math';

import '../data/characters.dart';
import '../data/judge_lines.dart';
import '../data/narrator_lines.dart';
import '../event_labels.dart' show roleLabel;
import '../hard_opening.dart' show teamCoVotes, teamPairs;
import '../judge.dart' show Event;
import '../judges.dart';
import '../match.dart';
import '../cunning.dart' show Cunning;
import 'bot_brain.dart';
import 'facts.dart';
import 'judge_view.dart';
import 'match_view.dart';
import 'statements.dart';
import 'story.dart';

enum RoomPhase {
  roleReveal,
  night,
  morning,
  discussion,
  vote,
  prisonBallot,
  verdict,
  ended,
}

enum TurnKind { roleCard, night, vote, prison }

class HumanPlayer {
  final String realName;
  final int characterId;
  const HumanPlayer(this.realName, this.characterId);
}

class RoomSettings {
  final bool judgeOn;
  final JudgeId judge;
  final StorySetting story;

  /// Seconds for each private turn (night, vote, prison ballot): Task 1
  /// rule 6; a missed choice is an abstention (د-9).
  final double turnSeconds;

  /// The open discussion (د-7; 5 minutes since 12 December).
  final double discussionSeconds;

  /// When the bots start talking, the gap between them, and the delay of
  /// a bot's reply to a human.
  final double botTalkStart, botTalkGap, botReplyDelay;

  /// Online room (Goal G4, DECISIONS "December 12 — Goal G4 questions"):
  /// the night, the vote and the prison ballot go seat by seat through
  /// every living player, human or bot, and a phase waits for its humans
  /// ([RoomMatch.holding]) instead of a "give the phone to" screen.
  final bool online;

  /// Online: how long a bot's turn lasts (Ahmed: «15 ثانيه»).
  final double botTurnSeconds;

  /// Online: the night is one shared time (Ahmed: «دقيقة ونص»).
  final double nightSeconds;

  /// Online vote and prison ballot: a human's turn and a bot's (Ahmed, 12
  /// December: «لو بوت يبقى معاه خمس ثواني لو بشر عادي زيي كدا يبقى 15»,
  /// and the prison ballot «زي التصويت»).
  final double voteSeconds, botVoteSeconds;

  /// Online: the wait after a sentence before the next (Ahmed: «10 ثواني»);
  /// one reply to each accusation is allowed at once.
  final double talkWaitSeconds;

  const RoomSettings({
    this.judgeOn = true,
    this.judge = JudgeId.codefather,
    this.story = StorySetting.short,
    this.turnSeconds = 60,
    // 5 minutes and a bot about every 5 seconds: Ahmed could not follow
    // the bots at 120 seconds and 2.5 seconds (12 December).
    this.discussionSeconds = 300,
    this.botTalkStart = 2,
    this.botTalkGap = 5,
    this.botReplyDelay = 6,
    this.online = false,
    this.botTurnSeconds = 15,
    this.nightSeconds = 90,
    this.voteSeconds = 15,
    this.botVoteSeconds = 5,
    this.talkWaitSeconds = 10,
  });

  RoomSettings copyWith({bool? online}) => RoomSettings(
    judgeOn: judgeOn,
    judge: judge,
    story: story,
    turnSeconds: turnSeconds,
    discussionSeconds: discussionSeconds,
    botTalkStart: botTalkStart,
    botTalkGap: botTalkGap,
    botReplyDelay: botReplyDelay,
    online: online ?? this.online,
    botTurnSeconds: botTurnSeconds,
    nightSeconds: nightSeconds,
    voteSeconds: voteSeconds,
    botVoteSeconds: botVoteSeconds,
    talkWaitSeconds: talkWaitSeconds,
  );

  /// The length of an online turn.
  double secondsFor(TurnKind kind, {required bool bot}) =>
      kind == TurnKind.vote || kind == TurnKind.prison
      ? (bot ? botVoteSeconds : voteSeconds)
      : (bot ? botTurnSeconds : turnSeconds);
}

class SeatInfo {
  final int seat;
  final Character character;

  /// The human behind the character, revealed at the end; null for a bot.
  final String? realName;
  const SeatInfo(this.seat, this.character, this.realName);
  bool get isBot => realName == null;
}

enum FeedKind { narrator, judge, statement, system }

/// One public line of the match as shown on the shared screen.
class FeedEntry {
  final int round;
  final FeedKind kind;
  final String text;
  final int? speaker;
  final String? catchphrase;
  final Statement? statement;

  /// Audio clips for G3, in playing order.
  final List<String> clips;
  const FeedEntry(
    this.round,
    this.kind,
    this.text, {
    this.speaker,
    this.catchphrase,
    this.statement,
    this.clips = const [],
  });
}

class PrivateTurn {
  final int seat;
  final TurnKind kind;

  /// Online only: a bot's turn, which just waits [RoomSettings.botTurnSeconds].
  final bool bot;
  const PrivateTurn(this.seat, this.kind, {this.bot = false});
}

/// What the shared screen shows after a vote or a prison ballot.
class Verdict {
  final bool prison;

  /// Expelled (vote) or jailed (prison) seats.
  final List<int> out;

  /// Vote: who voted for whom (0 = abstained). Prison: unused.
  final Map<int, int> ballots;

  /// Prison: approvals per accused and the denominator.
  final Map<int, int> approvals;
  final int eligible;
  const Verdict({
    required this.prison,
    required this.out,
    this.ballots = const {},
    this.approvals = const {},
    this.eligible = 0,
  });
}

class SeatSummary {
  final SeatInfo info;
  final Role role;
  final bool alive;
  const SeatSummary(this.info, this.role, this.alive);
}

class MatchSummary {
  final Outcome outcome;
  final String reason;
  final List<SeatSummary> seats;
  final List<EndLine> story;
  final List<EndLine> judge;
  const MatchSummary(
    this.outcome,
    this.reason,
    this.seats,
    this.story,
    this.judge,
  );
}

class _BotLine {
  final double at;
  final int seat;
  final bool main;
  final Statement? reply;
  const _BotLine(this.at, this.seat, {this.main = false, this.reply});
}

class RoomMatch implements MatchView {
  @override
  final RoomSettings settings;
  final int seed;
  late final Match game;
  late final Map<int, SeatInfo> seats;
  late final BotBrain _brain;
  late final JudgeAdvisor _hintJudge, _gotchaJudge;
  final OrdinaryVoteModel _votesModel = OrdinaryVoteModel(15);
  final Random _lines;
  final Map<String, List<int>> _bags = {};
  final Map<int, List<String>> _phraseBags = {};
  final feed = <FeedEntry>[];

  /// Index in [feed] where the current phase's announcements start (the
  /// morning news, a verdict, the discussion of the day).
  int phaseFeed = 0;

  RoomPhase phase = RoomPhase.roleReveal;
  final _turns = <PrivateTurn>[];
  bool turnStarted = false;
  double turnLeft = 0;

  /// Online: the phase waits for its humans (the role card, the night
  /// falling, the «مسكتكم» screen) before the first turn; see [release].
  bool holding = false;

  /// Seats whose turn already ended in the current round of turns (online
  /// shows "voted" without the vote).
  final doneTurns = <int>[];

  // Night.
  final _nightPick = <int, int?>{}; // human seat -> confirmed choice
  final _nightDone = <int>{};
  Map<int, double> _danger = const {};
  int? _bestDanger;
  bool _dangerAlive = false;
  int? _leader; // first human Mafia with a confirmed choice
  int? _lastCheck; // the Detective's check of the night that just ended
  bool? detectiveSawMafia;

  /// Online: the night is one shared time ([RoomSettings.nightSeconds]);
  /// [nightWaiting] holds the living humans who have not finished.
  @override
  bool nightOpen = false;
  @override
  double nightLeft = 0;
  final nightWaiting = <int>{};
  final _saw = <int, bool>{};

  /// What the Detective in [seat] saw tonight (online).
  bool? sawOf(int seat) => _saw[seat];

  // Discussion wait (online): when each human last spoke, and how many
  // accusations he may still answer at once.
  final _lastSpoke = <int, double>{};
  final _owed = <int, int>{};

  // Discussion.
  double discussionLeft = 0, _clock = 0;
  final _botQueue = <_BotLine>[];
  bool botsDone = false, askedToday = false;
  int? hintTarget, lastHintRound;
  JudgeAdvice? lastHint;
  final discussionAlive = <int, Set<int>>{};
  final _replied = <(int, int)>{};

  // Votes and prison ballot.
  final _ballots = <int, int>{};
  final _approvals = <int, Map<int, bool>>{};
  List<int> accused = const [];
  final gotchaAccused = <int>[];

  /// The first public fact against each accused of the latest «مسكتكم»
  /// (shown on the accused's card, screen C15); null when there is none.
  final gotchaReasons = <int, String?>{};
  Verdict? verdict;
  MatchSummary? summary;

  RoomMatch(
    List<HumanPlayer> humans, {
    this.settings = const RoomSettings(),
    this.seed = 1,
  }) : _lines = Random(seed ^ 0x6c696e) {
    if (humans.isEmpty || humans.length > 15) {
      throw ArgumentError('1 to 15 humans');
    }
    final picked = humans.map((h) => h.characterId).toSet();
    if (picked.length != humans.length ||
        picked.any((c) => c < 1 || c > characters.length)) {
      throw ArgumentError('Each human needs a different character');
    }
    if (settings.judge.baseline) {
      throw ArgumentError('The baseline judge is not in the game');
    }
    final rng = Random(seed ^ 0x5ea7);
    game = Match.deal(15, 3, seed);
    game.revealRoles = true;
    game.matchId = 'one-phone-$seed';
    final seatOrder = [for (var s = 1; s <= 15; s++) s]..shuffle(rng);
    final free = [
      for (final c in characters)
        if (!picked.contains(c.id)) c,
    ]..shuffle(rng);
    final map = <int, SeatInfo>{};
    for (var i = 0; i < humans.length; i++) {
      final seat = seatOrder[i];
      map[seat] = SeatInfo(
        seat,
        characterById(humans[i].characterId),
        humans[i].realName,
      );
      game.humans.add(seat);
    }
    var next = 0;
    for (var s = 1; s <= 15; s++) {
      map[s] ??= SeatInfo(s, free[next++], null);
    }
    seats = Map.unmodifiable(map);
    _brain = BotBrain(seed)..deal(game);
    _hintJudge = JudgeAdvisor(
      settings.judge,
      seed: seed,
      clearsThroughDay: BotBrain.clearsThroughDay,
      fakeClearShare: BotBrain.fakeClearShare,
      smartBots: true,
    );
    _gotchaJudge = JudgeAdvisor(
      settings.judge,
      seed: seed ^ 1,
      clearsThroughDay: BotBrain.clearsThroughDay,
      fakeClearShare: BotBrain.fakeClearShare,
      smartBots: true,
    );
    _narrate('welcome');
    if (settings.online) {
      holding = true; // everyone sees his own card at the same time
    } else {
      for (final s in humanSeats) {
        _turns.add(PrivateTurn(s, TurnKind.roleCard));
      }
    }
  }

  // ------------------------------------------------------------ helpers

  @override
  String name(int seat) => seats[seat]!.character.name;
  @override
  int get round => game.round;
  @override
  Set<int> get alive => game.alive;
  @override
  List<int> get allSeats => [for (var s = 1; s <= 15; s++) s];
  @override
  List<Event> get publicLog => game.publicEvents.toList();
  @override
  int? get previousProtection => game.previousProtection;
  @override
  int get targetless => game.targetless;
  @override
  int? get nightVictim => nightVictimIn(game.publicEvents);
  @override
  Event get endEvent => game.narrator.lastWhere((e) => e.type == 'GAME_END');
  List<int> get humanSeats => [
    for (var s = 1; s <= 15; s++)
      if (!seats[s]!.isBot) s,
  ];
  List<int> get livingHumans => humanSeats.where(game.alive.contains).toList();
  List<int> get living => game.alive.toList()..sort();
  Role roleOf(int seat) => game.roles[seat]!;
  bool get ended => game.outcome != null;

  /// The log as the judges and the bots read it (one main sentence per
  /// player per day).
  List<Event> get view => judgeView(game.narrator, discussionAlive);

  PrivateTurn? get currentTurn => _turns.isEmpty ? null : _turns.first;

  T _pickLine<T>(String key, List<T> list) {
    final bag = _bags[key] ??= [];
    if (bag.isEmpty) {
      bag.addAll(List.generate(list.length, (i) => i)..shuffle(_lines));
    }
    return list[bag.removeLast()];
  }

  NarratorLine _narrate(String section, {int? nameSeat, String? extra}) {
    final line = _pickLine(section, narratorLines[section]!);
    final named = line.takesName && nameSeat != null;
    feed.add(
      FeedEntry(
        game.round,
        FeedKind.narrator,
        named ? '${line.text} ${name(nameSeat)}' : line.text,
        clips: [line.audio, if (named) seats[nameSeat]!.character.nameClip],
      ),
    );
    if (extra != null) feed.add(FeedEntry(game.round, FeedKind.system, extra));
    return line;
  }

  void _judgeSays(String group, {String? extra}) {
    final line = _pickLine('judge_$group', judgeLines[group]!);
    feed.add(
      FeedEntry(
        game.round,
        FeedKind.judge,
        extra == null ? line.text : '${line.text} $extra',
        clips: [line.audio],
      ),
    );
  }

  String _catchphrase(int seat) {
    final c = seats[seat]!.character;
    final bag = _phraseBags[seat] ??= [];
    if (bag.isEmpty) bag.addAll([...c.catchphrases]..shuffle(_lines));
    return bag.removeLast();
  }

  void _requireTurn(TurnKind kind) {
    final t = currentTurn;
    if (t == null || t.kind != kind || !turnStarted || t.bot) {
      throw StateError('Not a started ${kind.name} turn');
    }
  }

  // ------------------------------------------------------- private turns

  /// "I am X": the private turn starts and its timer runs.
  void startTurn() {
    if (currentTurn == null || turnStarted || settings.online) {
      throw StateError('No turn');
    }
    turnStarted = true;
    turnLeft = settings.turnSeconds;
  }

  /// Ends the current private turn; a missing choice is an abstention.
  void endTurn() {
    final t = currentTurn;
    if (t == null || !turnStarted) throw StateError('No started turn');
    if (t.kind == TurnKind.night) _nightDone.add(t.seat);
    _turns.removeAt(0);
    doneTurns.add(t.seat);
    turnStarted = false;
    detectiveSawMafia = null;
    if (_turns.isEmpty) {
      _afterTurns(t.kind);
    } else if (settings.online) {
      _startOnlineTurn();
    }
  }

  /// Online: the next turn starts by itself (no phone is passed).
  void _startOnlineTurn() {
    final t = currentTurn!;
    turnStarted = true;
    turnLeft = settings.secondsFor(t.kind, bot: t.bot);
  }

  /// Online: the humans have seen the held moment (or its time ran out).
  void release() {
    if (!holding) throw StateError('Nothing is held');
    holding = false;
    if (phase == RoomPhase.roleReveal) {
      _startNight();
    } else if (phase == RoomPhase.night) {
      _openNight();
    } else if (currentTurn != null) {
      _startOnlineTurn();
    } else {
      final kind = phase == RoomPhase.night ? TurnKind.night : TurnKind.prison;
      _afterTurns(kind);
    }
  }

  void _afterTurns(TurnKind kind) {
    switch (kind) {
      case TurnKind.roleCard:
        _startNight();
      case TurnKind.night:
        _resolveNight();
      case TurnKind.vote:
        _resolveVote();
      case TurnKind.prison:
        _resolvePrison();
    }
  }

  /// The seats that take a turn: the living humans on one phone; online,
  /// every living player in seat order, bots included (G4).
  List<int> _turnSeats(Iterable<int> living) => settings.online
      ? ([...living]..sort())
      : living.where((s) => !seats[s]!.isBot).toList();

  void _queue(TurnKind kind, Iterable<int> seatsInOrder) {
    _turns
      ..clear()
      ..addAll(
        seatsInOrder.map(
          (s) => PrivateTurn(s, kind, bot: settings.online && seats[s]!.isBot),
        ),
      );
    doneTurns.clear();
    turnStarted = false;
    if (settings.online) {
      // The night falling and the «مسكتكم» screen wait for the humans.
      if (kind == TurnKind.night || kind == TurnKind.prison) {
        holding = true;
        return;
      }
      if (_turns.isNotEmpty) {
        _startOnlineTurn();
        return;
      }
    }
    if (_turns.isEmpty) _afterTurns(kind);
  }

  // --------------------------------------------------------------- night

  void _startNight() {
    phase = RoomPhase.night;
    _nightPick.clear();
    _nightDone.clear();
    _leader = null;
    detectiveSawMafia = null;
    _narrate('night');
    final humanMafia = livingHumans.where((s) => roleOf(s) == Role.mafia);
    if (humanMafia.isNotEmpty) {
      _danger = _brain.nightScores(game);
      _bestDanger = _danger.isEmpty ? null : _brain.choosePlan(_danger);
      final mafia = game.members(Role.mafia).toSet();
      final public = game.publicEvents.toList();
      _dangerAlive = game.alive.any(
        (v) => !mafia.contains(v) && Cunning.threat(public, v, mafia) >= .5,
      );
    } else {
      _danger = const {};
      _bestDanger = null;
    }
    if (settings.online) {
      _turns.clear();
      doneTurns.clear();
      turnStarted = false;
      holding = true; // the night falling waits for the humans
      return;
    }
    _queue(TurnKind.night, _turnSeats(living));
  }

  /// Online: everyone with a night role chooses at the same time.
  void _openNight() {
    nightOpen = true;
    nightLeft = settings.nightSeconds;
    nightWaiting
      ..clear()
      ..addAll(livingHumans);
    _saw.clear();
    if (nightWaiting.isEmpty) _closeNight();
  }

  void _closeNight() {
    nightOpen = false;
    nightWaiting.clear();
    _nightDone.addAll(livingHumans);
    _resolveNight();
  }

  /// Online: [seat]'s night choice (Mafia: 0 = no kill).
  void confirmNightFor(int seat, int? target) {
    if (!nightOpen || !nightWaiting.contains(seat)) {
      throw StateError('Not choosing tonight');
    }
    _confirm(seat, target);
  }

  /// Online: [seat] has finished his night (a Citizen too).
  void endNightFor(int seat) {
    if (!nightOpen || !nightWaiting.remove(seat)) {
      throw StateError('Not choosing tonight');
    }
    if (nightWaiting.isEmpty) _closeNight();
  }

  /// Seats a night choice may name for the current turn's role.
  List<int> nightOptions(int seat) {
    final mafia = game.members(Role.mafia);
    return switch (roleOf(seat)) {
      Role.mafia => living.where((p) => !mafia.contains(p)).toList(),
      Role.doctor =>
        living.where((p) => p != seat && p != game.previousProtection).toList(),
      Role.detective => living.where((p) => p != seat).toList(),
      Role.citizen => const [],
    };
  }

  /// Confirms the current human's night choice (Mafia: 0 = no kill).
  /// A Detective sees the answer at once ([detectiveSawMafia]).
  void confirmNight(int? target) {
    _requireTurn(TurnKind.night);
    _confirm(currentTurn!.seat, target);
  }

  void _confirm(int seat, int? target) {
    final role = roleOf(seat);
    if (role == Role.citizen) return;
    if (_nightPick.containsKey(seat)) throw StateError('Already chosen');
    final legal =
        target == null ||
        (role == Role.mafia && target == 0) ||
        nightOptions(seat).contains(target);
    if (!legal) throw ArgumentError('Illegal night choice');
    _nightPick[seat] = target;
    if (role == Role.mafia && target != null && _leader == null) {
      _leader = seat;
    }
    if (role == Role.detective && target != null) {
      detectiveSawMafia = roleOf(target) == Role.mafia;
      _saw[seat] = detectiveSawMafia!;
    }
  }

  /// Whether the bot teammates would follow [pick] (0 = no kill) tonight.
  bool botsAgreeWith(int pick) {
    final best = _bestDanger;
    if (best == null) return true;
    return BotBrain.agrees(
      pick,
      best,
      _danger,
      targetless: game.targetless,
      dangerAlive: _dangerAlive,
    );
  }

  /// The Mafia team's current picks as a human Mafia sees them: humans who
  /// already chose, and the bots' planned ballots (0 = no kill).
  Map<int, int> mafiaTeamPicks() {
    final out = <int, int>{};
    for (final m in game.members(Role.mafia)..sort()) {
      if (!seats[m]!.isBot) {
        if (_nightPick[m] != null) out[m] = _nightPick[m]!;
      } else if (_bestDanger != null) {
        out[m] = _botMafiaBallot();
      }
    }
    return out;
  }

  int _botMafiaBallot() {
    final best = _bestDanger!;
    final leader = _leader;
    if (leader == null) return best;
    final pick = _nightPick[leader]!;
    return botsAgreeWith(pick) ? pick : best;
  }

  /// Teammates a Mafia player sees (A05, د-2).
  List<int> mafiaTeammates(int seat) => roleOf(seat) != Role.mafia
      ? const []
      : [
          for (var s = 1; s <= 15; s++)
            if (s != seat && roleOf(s) == Role.mafia) s,
        ];

  void _resolveNight() {
    final mafia = game.members(Role.mafia)..sort();
    final ballots = <int, int>{};
    final anyHuman = mafia.any((m) => !seats[m]!.isBot);
    final allBotsTarget = anyHuman ? null : _brain.mafiaTarget(game);
    for (final m in mafia) {
      if (!seats[m]!.isBot) {
        ballots[m] = _nightPick[m] ?? 0;
      } else if (anyHuman) {
        ballots[m] = _bestDanger == null ? 0 : _botMafiaBallot();
      } else {
        ballots[m] = allBotsTarget!;
      }
    }
    int? choice(Role role, int? Function(int seat) bot) {
      final seat = game.members(role).firstOrNull;
      if (seat == null) return null;
      return seats[seat]!.isBot ? bot(seat) : _nightPick[seat];
    }

    final protect = choice(Role.doctor, (s) => _brain.doctorChoice(game, s));
    final check = choice(
      Role.detective,
      (s) => _brain.detectiveChoice(game, s),
    );
    _lastCheck = check;
    phaseFeed = feed.length;
    game.resolveNight(ballots, protect, check);
    final death = game.narrator.lastWhere(
      (e) => e.type == 'DEATH_ANNOUNCE' || e.type == 'NO_DEATH_ANNOUNCE',
    );
    if (death.type == 'DEATH_ANNOUNCE') {
      final role = roleOf(death.target!).name;
      _narrate('death_$role', nameSeat: death.target);
    } else {
      _narrate('no_death');
    }
    phase = RoomPhase.morning;
    if (ended) _finish();
  }

  // ---------------------------------------------------------- discussion

  /// From the morning (after a tap) or from a verdict to the next step.
  void continueGame() {
    switch (phase) {
      case RoomPhase.morning:
        _startDiscussion();
      case RoomPhase.verdict:
        _startNight();
      default:
        throw StateError('Nothing to continue');
    }
  }

  void _startDiscussion() {
    phase = RoomPhase.discussion;
    phaseFeed = feed.length;
    discussionLeft = settings.discussionSeconds;
    discussionAlive[game.round] = {...game.alive};
    askedToday = false;
    humansReady = false;
    hintTarget = null;
    lastHint = null;
    _replied.clear();
    _lastSpoke.clear();
    _owed.clear();
    _botQueue.clear();
    final bots = living.where((s) => seats[s]!.isBot).toList();
    _brain.planDay(
      game,
      bots,
      _brain.scores(game.publicEvents.toList(), game.round, living),
    );
    for (var i = 0; i < bots.length; i++) {
      _botQueue.add(
        _BotLine(
          _clock + settings.botTalkStart + i * settings.botTalkGap,
          bots[i],
          main: true,
        ),
      );
    }
    botsDone = bots.isEmpty;
  }

  /// The hint is open from day 3; after use two full days pass (Task 1
  /// rule 8). An unused hint stays (Ahmed, 9 December).
  bool get hintAvailable =>
      settings.judgeOn &&
      game.round >= 3 &&
      (lastHintRound == null || game.round - lastHintRound! >= 3);

  bool get canAsk =>
      phase == RoomPhase.discussion &&
      hintAvailable &&
      botsDone &&
      !askedToday &&
      livingHumans.isNotEmpty;

  void _botMain(int seat) {
    if (!game.alive.contains(seat) || phase != RoomPhase.discussion) return;
    final notes = _brain.scores(game.publicEvents.toList(), game.round, living);
    final s = _brain.mainStatement(
      game,
      seat,
      roleOf(seat) == Role.detective ? _lastCheck : null,
      notes,
    );
    _say(s);
  }

  /// A living human says a sentence from the closed list.
  void speak(Statement s) {
    if (phase != RoomPhase.discussion) throw StateError('Not discussing');
    final seat = s.speaker;
    if (seats[seat]!.isBot || !game.alive.contains(seat)) {
      throw ArgumentError('Only a living human speaks here');
    }
    final owes = owesReply(seat);
    if (talkWait(seat) > 0 && !owes) throw StateError('Wait before speaking');
    if (owes) _owed[seat] = _owed[seat]! - 1;
    if (settings.online) _lastSpoke[seat] = _clock;
    _say(s);
  }

  /// Seconds [seat] still waits before his next sentence (online).
  @override
  double talkWait(int seat) {
    final last = _lastSpoke[seat];
    if (!settings.online || last == null) return 0;
    final left = last + settings.talkWaitSeconds - _clock;
    return left > 0 ? left : 0;
  }

  /// [seat] was accused, challenged or asked about his vote and has not
  /// answered yet: one sentence at once, even during his wait.
  @override
  bool owesReply(int seat) => (_owed[seat] ?? 0) > 0;

  void _say(Statement s) {
    var st = s;
    if (st.kind == StatementKind.askWhyVote && st.target != null) {
      st = st.withVote(lastVoteOf(st.target!));
    }
    final note = st.reason ?? '';
    final a = st.speaker, t = st.target;
    switch (st.kind) {
      case StatementKind.suspect:
        game.statement(a, 'ACCUSE', target: t, note: note);
      case StatementKind.innocent:
        game.claimInnocent(a, note: note);
      case StatementKind.claimDetective:
        game.claimRole(a, Role.detective, note: note);
      case StatementKind.checkedMafia:
        game.claimCheck(a, t!, mafia: true, note: note);
      case StatementKind.checkedNotMafia:
        game.claimCheck(a, t!, mafia: false, note: note);
      case StatementKind.trust:
        game.statement(a, 'TRUST', target: t, note: note);
      case StatementKind.challenge:
        game.statement(a, 'CHALLENGE', target: t, note: st.quoted ?? '');
      case StatementKind.willVote:
        game.statement(a, 'WILL_VOTE', target: t, note: note);
      case StatementKind.askWhyVote:
        game.statement(a, 'ASK_WHY_VOTE', target: t, note: note);
      case StatementKind.claimProtect:
        game.statement(
          a,
          'CLAIM_PROTECT',
          target: t,
          claimedRole: 'DOCTOR',
          note: note,
        );
      case StatementKind.pass:
        game.statement(a, 'PASS');
    }
    feed.add(
      FeedEntry(
        game.round,
        FeedKind.statement,
        st.text(name),
        speaker: a,
        catchphrase: _catchphrase(a),
        statement: st,
      ),
    );
    // A human who is accused, challenged or questioned may answer at once
    // (online wait, Ahmed: «أيوة يرد على طول»).
    if (t != null &&
        t != a &&
        !seats[t]!.isBot &&
        const {
          StatementKind.suspect,
          StatementKind.checkedMafia,
          StatementKind.challenge,
          StatementKind.askWhyVote,
        }.contains(st.kind)) {
      _owed[t] = ((_owed[t] ?? 0) + 1).clamp(0, 3);
    }
    // A bot that is accused, challenged or questioned replies once per day
    // to each speaker, with a reason in its favour (FU-04).
    if (t != null &&
        seats[t]!.isBot &&
        game.alive.contains(t) &&
        const {
          StatementKind.suspect,
          StatementKind.checkedMafia,
          StatementKind.challenge,
          StatementKind.askWhyVote,
        }.contains(st.kind) &&
        _replied.add((t, a))) {
      final facts = factsAbout(game.narrator, t, name, against: false);
      _botQueue.add(
        _BotLine(
          _clock + settings.botReplyDelay,
          t,
          reply: Statement(
            t,
            StatementKind.innocent,
            reason: facts.isEmpty ? null : facts.first.text,
          ),
        ),
      );
    }
  }

  /// The latest public ballot of [seat] (null = abstained or never voted).
  @override
  int? lastVoteOf(int seat) => lastVoteIn(game.publicEvents, seat);

  /// Living players who have voted at least once (for "why did you vote").
  @override
  List<int> askWhyTargets(int speaker) =>
      askWhyTargetsIn(game.publicEvents, living, speaker);

  /// Today's sentences by other players that [speaker] may challenge.
  @override
  List<FeedEntry> challengeable(int speaker) =>
      challengeableIn(feed, game.round, speaker);

  /// Ready-made reasons for a sentence (FU-04).
  @override
  List<Fact> reasonsFor(StatementKind kind, int speaker, int? target) =>
      reasonsIn(game.narrator, name, kind, speaker, target);

  /// A living human asks the judge (Task 1 rule 8, D-122): everyone sees
  /// the named player and the percentage.
  JudgeAdvice askJudge(int requester) {
    if (!canAsk) throw StateError('The judge cannot be asked now');
    if (seats[requester]!.isBot || !game.alive.contains(requester)) {
      throw ArgumentError('Only a living human asks');
    }
    final advice = _hintJudge.advise(
      view,
      living,
      ordinaryWeights: _votesModel.weights,
      pairs: teamPairs(game.publicEvents),
      coVotes: teamCoVotes(game.publicEvents),
    );
    final target = advice.target!;
    game.logAdvice(requester, target, advice.targetSuspicion);
    lastHintRound = game.round;
    hintTarget = target;
    askedToday = true;
    lastHint = advice;
    final pct = '${(100 * advice.targetSuspicion).toStringAsFixed(1)}%';
    final ladder = judgeLines['hint']!.sublist(0, 6);
    final step = (advice.targetSuspicion * 6).floor().clamp(0, 5);
    final line = ladder[step];
    feed.add(
      FeedEntry(
        game.round,
        FeedKind.judge,
        '${line.text} ${name(target)} ($pct)',
        clips: [line.audio],
      ),
    );
    return advice;
  }

  /// Everyone is ready, or the 120 seconds ended. Remaining bot sentences
  /// are said first so each bot keeps its one main sentence.
  // Ready to vote (Ahmed, 12 December): the discussion ends when every
  // living human and every bot is ready, or when its time runs out. A bot
  // is ready once it has said its sentence and its replies.

  /// One phone: "we are all ready", pressed again to take it back.
  bool humansReady = false;

  /// A bot is ready when nothing of its own is still to be said.
  bool botReady(int seat) => !_botQueue.any((b) => b.seat == seat);

  /// Every bot has finished talking.
  bool get botsQuiet => _botQueue.isEmpty;

  int get readyBots => [
    for (final s in living)
      if (seats[s]!.isBot && botReady(s)) s,
  ].length;

  @override
  int get readyCount => readyBots + (humansReady ? livingHumans.length : 0);
  @override
  int get readyTotal => living.length;
  @override
  bool get readyPressed => humansReady;

  /// One phone: the humans are ready (or take it back); the discussion ends
  /// as soon as the bots are ready too.
  @override
  void toggleReady() {
    if (phase != RoomPhase.discussion) throw StateError('Not discussing');
    humansReady = !humansReady;
    if (humansReady && botsQuiet && !settings.online) endDiscussion();
  }

  /// Ends the discussion now (its time ran out, or everyone is ready).
  void endDiscussion() {
    if (phase != RoomPhase.discussion) throw StateError('Not discussing');
    for (final b in [..._botQueue]..sort((a, b) => a.at.compareTo(b.at))) {
      if (b.main) _botMain(b.seat);
    }
    _botQueue.clear();
    botsDone = true;
    // «مسكتكم» check every day after the hint window (Task 1 rule 8),
    // after the answer when someone asked (review item 14).
    if (settings.judgeOn && _gotchaJudge.threshold != null) {
      final advice = _gotchaJudge.advise(
        view,
        living,
        ordinaryWeights: _votesModel.weights,
        pairs: teamPairs(game.publicEvents),
        coVotes: teamCoVotes(game.publicEvents),
      );
      if (advice.announced.isNotEmpty) {
        _gotcha(advice.announced);
        return;
      }
    }
    _queue(TurnKind.vote, _startVoteSeats());
  }

  List<int> _startVoteSeats() {
    phase = RoomPhase.vote;
    _ballots.clear();
    return _turnSeats(living);
  }

  void _gotcha(List<int> suspects) {
    phaseFeed = feed.length;
    accused = [...suspects]..sort();
    gotchaAccused.addAll(accused);
    game.log('CODEFATHER_ANNOUNCE', note: 'Gotcha: ${accused.join(", ")}.');
    _narrate('gotcha');
    _judgeSays('pre_claim');
    _judgeSays('claim');
    _judgeSays('after');
    gotchaReasons.clear();
    for (final a in accused) {
      final facts = factsAbout(game.narrator, a, name, against: true);
      gotchaReasons[a] = facts.isEmpty ? null : facts.first.text;
      feed.add(
        FeedEntry(
          game.round,
          FeedKind.system,
          facts.isEmpty
              ? 'متهم: ${name(a)}'
              : 'متهم: ${name(a)}. والسبب: ${facts.first.text}',
        ),
      );
    }
    feed.add(
      FeedEntry(game.round, FeedKind.system, 'القاضي بيخمّن وممكن يغلط.'),
    );
    phase = RoomPhase.prisonBallot;
    _approvals.clear();
    _queue(
      TurnKind.prison,
      _turnSeats(living.where((s) => !accused.contains(s))),
    );
  }

  // ---------------------------------------------------------------- vote

  /// The current human's ballot (null = abstain); ends the turn.
  void castVote(int? target) {
    _requireTurn(TurnKind.vote);
    final seat = currentTurn!.seat;
    if (target != null && (target == seat || !game.alive.contains(target))) {
      throw ArgumentError('Illegal vote');
    }
    _ballots[seat] = target ?? 0;
    endTurn();
  }

  void _resolveVote() {
    final bots = living.where((s) => seats[s]!.isBot).toList();
    final ballots = <int, int>{
      for (final h in livingHumans) h: _ballots[h] ?? 0,
    };
    final notes = _brain.botVotes(
      game,
      game.publicEvents.toList(),
      bots,
      hintTarget,
      ballots,
    );
    final round = game.round;
    phaseFeed = feed.length;
    game.resolveDay(ballots);
    if (notes != null) {
      _votesModel.addDay(
        game.narrator.where((e) => e.type == 'VOTE' && e.round == round),
        notes,
      );
    }
    final out = game.narrator.lastWhere(
      (e) =>
          e.type == 'ELIMINATE' || e.type == 'VOTE_TIE' || e.type == 'NO_VOTES',
    );
    verdict = Verdict(
      prison: false,
      out: out.target == null ? const [] : [out.target!],
      ballots: Map.unmodifiable(ballots),
    );
    if (out.target != null) {
      _narrate('expel_${roleOf(out.target!).name}', nameSeat: out.target);
    } else {
      _narrate('no_expel');
    }
    phase = RoomPhase.verdict;
    if (ended) _finish();
  }

  // ------------------------------------------------------- prison ballot

  /// The current human's approvals, one per accused (missing = no).
  void castPrison(Map<int, bool> approve) {
    _requireTurn(TurnKind.prison);
    if (approve.keys.any((a) => !accused.contains(a))) {
      throw ArgumentError('Not accused');
    }
    _approvals[currentTurn!.seat] = Map.of(approve);
    endTurn();
  }

  void _resolvePrison() {
    final voters = living.where((s) => !accused.contains(s)).toList();
    final notes = _brain.scores(game.publicEvents.toList(), game.round, living);
    final approvals = {for (final a in accused) a: 0};
    for (final v in voters) {
      final choice = seats[v]!.isBot
          ? _brain.prisonVotes(game, v, accused, notes)
          : _approvals[v];
      if (choice == null) continue; // abstained: still in the denominator
      for (final a in accused) {
        final yes = choice[a] ?? false;
        game.log(
          'PRISON_VOTE',
          actor: v,
          target: a,
          result: yes ? 'YES' : 'NO',
        );
        if (yes) approvals[a] = approvals[a]! + 1;
      }
    }
    phaseFeed = feed.length;
    game.resolvePrisonBallot(approvals, voters.length);
    final jailed = [
      for (final e in game.narrator)
        if (e.type == 'JAIL' && e.round == game.round - (ended ? 0 : 1))
          e.target!,
    ];
    verdict = Verdict(
      prison: true,
      out: jailed,
      approvals: Map.unmodifiable(approvals),
      eligible: voters.length,
    );
    if (jailed.isEmpty) {
      _narrate('no_jail');
    } else {
      final line = _pickLine(
        'jail',
        narratorLines['jail']!
            .where((l) => l.code != 'jail_role_intro')
            .toList(),
      );
      final intro = narratorLines['jail']!.firstWhere(
        (l) => l.code == 'jail_role_intro',
      );
      final names = jailed
          .map((s) => '${name(s)} (${roleLabel(roleOf(s).name.toUpperCase())})')
          .join('، ');
      feed.add(
        FeedEntry(
          game.round,
          FeedKind.narrator,
          '${line.text} $names',
          clips: [
            line.audio,
            for (final s in jailed) ...[
              seats[s]!.character.nameClip,
              intro.audio,
              'assets/sounds/narrator/roles/role_${roleOf(s).name}.mp3',
            ],
          ],
        ),
      );
    }
    accused = const [];
    phase = RoomPhase.verdict;
    if (ended) _finish();
  }

  // ---------------------------------------------------------------- time

  /// Moves time forward: private turn timers, the discussion and the bots'
  /// sentences.
  void tick(double seconds) {
    if (ended || holding) return;
    if (nightOpen) {
      nightLeft -= seconds;
      if (nightLeft <= 0) _closeNight();
      return;
    }
    if (turnStarted) {
      turnLeft -= seconds;
      if (turnLeft <= 0) {
        final t = currentTurn!;
        if (t.bot) {
          endTurn(); // the bot decided; its choice is resolved with the rest
          return;
        }
        switch (t.kind) {
          case TurnKind.vote:
            castVote(null);
          case TurnKind.prison:
            _approvals.remove(t.seat);
            endTurn();
          default:
            endTurn();
        }
      }
      return;
    }
    if (phase != RoomPhase.discussion) return;
    _clock += seconds;
    discussionLeft -= seconds;
    _botQueue.sort((a, b) => a.at.compareTo(b.at));
    while (_botQueue.isNotEmpty && _botQueue.first.at <= _clock) {
      final b = _botQueue.removeAt(0);
      if (b.main) {
        _botMain(b.seat);
      } else if (game.alive.contains(b.seat)) {
        _say(b.reply!);
      }
    }
    if (!botsDone && !_botQueue.any((b) => b.main)) botsDone = true;
    if (discussionLeft <= 0 ||
        (botsDone && livingHumans.isEmpty) ||
        (humansReady && botsQuiet && !settings.online)) {
      endDiscussion();
    }
  }

  // ----------------------------------------------------------------- end

  void _finish() {
    phase = RoomPhase.ended;
    _turns.clear();
    turnStarted = false;
    final end = game.narrator.lastWhere((e) => e.type == 'GAME_END');
    _narrate(switch (game.outcome!) {
      Outcome.village => 'win_village',
      Outcome.mafia => 'win_mafia',
      Outcome.draw => 'draw',
    });
    summary = MatchSummary(
      game.outcome!,
      end.note,
      [
        for (var s = 1; s <= 15; s++)
          SeatSummary(seats[s]!, roleOf(s), game.alive.contains(s)),
      ],
      narratorStory(game, settings.story, name, gotchaAccused),
      judgeEndLines(
        game,
        gotchaAccused,
        name,
        (s) => seats[s]!.character.female,
        _lines,
      ),
    );
  }
}
