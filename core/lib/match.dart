import 'dart:math';

import 'judge.dart' show Event;

enum Role { mafia, doctor, detective, citizen }

enum Outcome { village, mafia, draw }

/// A zero ballot is an explicit skip or abstention.
int? uniqueLeader(Iterable<int> ballots) {
  final counts = <int, int>{};
  for (final id in ballots) {
    counts.update(id, (n) => n + 1, ifAbsent: () => 1);
  }
  if (counts.isEmpty) return null;
  final best = counts.values.reduce(max);
  final leaders = counts.keys.where((id) => counts[id] == best);
  return leaders.length == 1 && leaders.first != 0 ? leaders.first : null;
}

class Match {
  final Map<int, Role> roles;
  final Set<int> alive;
  final _events = <Event>[];
  final Random random;
  int round = 1, targetless = 0, inactive = 0;
  int? previousProtection;
  bool night = true, nightDeath = false;
  Outcome? outcome;

  /// Task 2 room rules: reveal the role of every dead or expelled player.
  bool revealRoles = false;

  /// Set by the day callback to replace that day's vote with a prison ballot.
  /// Maps each accused seat to its approvals; [prisonEligible] is the
  /// denominator (living seats minus the accused, abstainers included).
  Map<int, int>? prisonApprovals;
  int prisonEligible = 0;

  /// Seats played by humans; every other actor is a bot (export is_bot).
  final Set<int> humans = {};

  /// Identifier written into every exported event row (review item 15).
  String matchId = '';
  Match.withRoles(Map<int, Role> roster, this.random)
    : roles = Map.unmodifiable(roster),
      alive = {...roster.keys} {
    final mafiaCount = roles.values.where((r) => r == Role.mafia).length;
    if (mafiaCount < 1 ||
        2 * mafiaCount >= roles.length ||
        roles.keys.any((p) => p < 1) ||
        [
          Role.doctor,
          Role.detective,
        ].any((r) => roles.values.where((v) => v == r).length != 1)) {
      throw ArgumentError('Invalid starting roster');
    }
    for (final p in roles.keys) {
      log(
        'DEAL',
        target: p,
        result: roles[p]!.name.toUpperCase(),
        visibility: 'SYSTEM',
      );
    }
  }
  factory Match.deal(int n, int mafia, int seed) {
    if (mafia < 1 || n < mafia + 2 || 2 * mafia >= n)
      throw ArgumentError('Invalid counts');
    final rng = Random(seed);
    final deck = [
      ...List.filled(mafia, Role.mafia),
      Role.doctor,
      Role.detective,
      ...List.filled(n - mafia - 2, Role.citizen),
    ]..shuffle(rng);
    return Match.withRoles({for (var i = 0; i < n; i++) i + 1: deck[i]}, rng);
  }
  List<Event> get narrator => List.unmodifiable(_events);
  Iterable<Event> get publicEvents =>
      _events.where((e) => e.visibility == 'ALL');
  List<int> members(Role r) => alive.where((p) => roles[p] == r).toList();
  void log(
    String type, {
    int? actor,
    int? target,
    String? result,
    String? claimedRole,
    String note = '',
    String visibility = 'ALL',
  }) {
    _events.add(
      Event(
        _events.length + 1,
        round,
        night ? 'NIGHT' : 'DAY',
        type,
        actor: actor,
        target: target,
        result: result,
        claimedRole: claimedRole,
        visibility: visibility,
        note: note,
        isBot: actor == null ? null : !humans.contains(actor),
      ),
    );
  }

  /// Rows for the CSV/JSON export, with match_id and the true is_bot value.
  List<Map<String, Object?>> exportRows() => [
    for (final e in _events) e.toJson(matchId: matchId),
  ];

  void _speaker(int actor) {
    if (night || outcome != null || !alive.contains(actor))
      throw StateError('Only living players speak by day');
  }

  /// Public claim of a role (D-122, review item 9). A claim may be a lie.
  void claimRole(int actor, Role role, {String note = ''}) {
    _speaker(actor);
    log(
      'CLAIM_ROLE',
      actor: actor,
      claimedRole: role.name.toUpperCase(),
      note: note,
    );
  }

  /// "I am innocent" (D-122, review item 9).
  void claimInnocent(int actor, {String note = ''}) {
    _speaker(actor);
    log('CLAIM_INNOCENT', actor: actor, note: note);
  }

  /// "I checked X: Mafia / not Mafia". Anyone may claim it, even falsely.
  void claimCheck(
    int actor,
    int target, {
    required bool mafia,
    String note = '',
  }) {
    _speaker(actor);
    if (!alive.contains(target) && !roles.containsKey(target))
      throw ArgumentError('Unknown target');
    log(
      'CLAIM_CHECK',
      actor: actor,
      target: target,
      claimedRole: 'DETECTIVE',
      result: mafia ? 'MAFIA' : 'NOT_MAFIA',
      note: note,
    );
  }

  /// Room statements without judge weight (A06, FU-04): TRUST, CHALLENGE,
  /// WILL_VOTE, ASK_WHY_VOTE, CLAIM_PROTECT (claimedRole DOCTOR), PASS,
  /// and ACCUSE ("I suspect X"). [note] keeps the readable reason.
  static const statementTypes = {
    'ACCUSE',
    'TRUST',
    'CHALLENGE',
    'WILL_VOTE',
    'ASK_WHY_VOTE',
    'CLAIM_PROTECT',
    'PASS',
  };

  void statement(
    int actor,
    String type, {
    int? target,
    String? claimedRole,
    String note = '',
  }) {
    _speaker(actor);
    if (!statementTypes.contains(type)) throw ArgumentError.value(type);
    if (type != 'PASS' && target == null) throw ArgumentError('Target needed');
    if (target != null && (target == actor || !roles.containsKey(target)))
      throw ArgumentError('Illegal target');
    if (target != null &&
        type != 'CHALLENGE' &&
        type != 'CLAIM_PROTECT' &&
        !alive.contains(target))
      throw ArgumentError('Target not alive');
    log(
      type,
      actor: actor,
      target: target,
      claimedRole: claimedRole,
      note: note,
    );
  }

  /// A player asks the judge; the event keeps the requester and the
  /// suspicion percentage of the named player (D-122, review item 13).
  void logAdvice(int requester, int target, double suspicion) {
    _speaker(requester);
    log(
      'ASK_CODEFATHER',
      actor: requester,
      target: target,
      result: '${(100 * suspicion).toStringAsFixed(1)}%',
    );
  }

  void _ballotKeys(Map<int, int> votes, Iterable<int> voters) {
    if (votes.length != voters.length || !voters.every(votes.containsKey))
      throw ArgumentError('One ballot per eligible voter required');
  }

  void resolveNight(Map<int, int> mafiaVotes, int? protect, int? check) {
    if (!night || outcome != null) throw StateError('Night is closed');
    final mafia = members(Role.mafia),
        doctor = members(Role.doctor).firstOrNull,
        detective = members(Role.detective).firstOrNull;
    _ballotKeys(mafiaVotes, mafia);
    if (mafiaVotes.values.any(
      (p) => p != 0 && (!alive.contains(p) || mafia.contains(p)),
    ))
      throw ArgumentError('Illegal Mafia target');
    // A null choice by a living Doctor or Detective is an abstention (a
    // human who missed the 60 seconds, د-9); the simulator never passes it.
    if (doctor == null
        ? protect != null
        : protect != null &&
              (!alive.contains(protect) ||
                  protect == doctor ||
                  protect == previousProtection))
      throw ArgumentError('Illegal protection');
    if (detective == null
        ? check != null
        : check != null && (!alive.contains(check) || check == detective))
      throw ArgumentError('Illegal check');
    log('NIGHT_START');
    if (targetless == 2) log('MAFIA_WARNING', visibility: 'MAFIA');
    for (final v in mafiaVotes.entries) {
      log(
        'MAFIA_KILL_CHOICE',
        actor: v.key,
        target: v.value == 0 ? null : v.value,
        visibility: 'MAFIA',
      );
    }
    if (doctor != null)
      log(
        'DOCTOR_PROTECT',
        actor: doctor,
        target: protect,
        visibility: 'DOCTOR',
      );
    previousProtection = protect;
    if (detective != null && check != null) {
      log(
        'DETECTIVE_CHECK',
        actor: detective,
        target: check,
        visibility: 'DETECTIVE',
      );
      log(
        'DETECTIVE_RESULT',
        actor: detective,
        target: check,
        result: mafia.contains(check) ? 'MAFIA' : 'NOT_MAFIA',
        visibility: 'DETECTIVE',
      );
    }
    final target = uniqueLeader(mafiaVotes.values);
    targetless = target == null ? targetless + 1 : 0;
    nightDeath = target != null && target != protect;
    night = false;
    if (nightDeath) alive.remove(target);
    log('DAY_START');
    log(
      nightDeath ? 'DEATH_ANNOUNCE' : 'NO_DEATH_ANNOUNCE',
      target: nightDeath ? target : null,
    );
    if (nightDeath && revealRoles) _reveal(target!);
    if (targetless >= 3) {
      _finish(Outcome.village, 'THREE_TARGETLESS_NIGHTS');
    } else {
      _checkVictory();
    }
  }

  void resolveDay(Map<int, int> votes) {
    if (night || outcome != null) throw StateError('Day is closed');
    _ballotKeys(votes, alive);
    for (final v in votes.entries) {
      if (v.value != 0 && (v.value == v.key || !alive.contains(v.value)))
        throw ArgumentError('Illegal vote');
    }
    // Publish choices only after all ballots have closed.
    for (final v in votes.entries) {
      log('VOTE', actor: v.key, target: v.value == 0 ? null : v.value);
    }
    final target = uniqueLeader(votes.values.where((p) => p != 0));
    if (target != null) alive.remove(target);
    log(
      target != null
          ? 'ELIMINATE'
          : votes.values.every((p) => p == 0)
          ? 'NO_VOTES'
          : 'VOTE_TIE',
      target: target,
    );
    if (target != null && revealRoles) _reveal(target);
    inactive = nightDeath || target != null ? 0 : inactive + 1;
    _checkVictory();
    if (outcome == null && inactive >= 15)
      _finish(Outcome.draw, 'FIFTEEN_INACTIVE_ROUNDS');
    if (outcome == null) {
      round++;
      night = true;
    }
  }

  void _reveal(int seat) =>
      log('ROLE_REVEAL', target: seat, result: roles[seat]!.name.toUpperCase());

  /// Jail every accused seat with approvals >= 55% of eligible seats (V06).
  /// Victory is checked after all jailed players have left (د-10).
  void resolvePrisonBallot(Map<int, int> approvals, int eligible) {
    if (night || outcome != null) throw StateError('Day is closed');
    final jailed = [
      for (final entry in approvals.entries)
        if (100 * entry.value >= 55 * eligible) entry.key,
    ]..sort();
    log('PRISON_BALLOT', note: 'eligible=$eligible approvals=$approvals');
    for (final seat in jailed) {
      if (!alive.remove(seat)) throw ArgumentError('Jailed seat not alive');
      log('JAIL', target: seat);
      _reveal(seat);
    }
    if (jailed.isEmpty) log('NO_JAIL');
    inactive = nightDeath || jailed.isNotEmpty ? 0 : inactive + 1;
    _checkVictory();
    if (outcome == null && inactive >= 15)
      _finish(Outcome.draw, 'FIFTEEN_INACTIVE_ROUNDS');
    if (outcome == null) {
      round++;
      night = true;
    }
  }

  void _checkVictory() {
    final m = members(Role.mafia).length;
    if (m == 0) {
      _finish(Outcome.village, 'LAST_MAFIA_OUT');
    } else if (m >= alive.length - m) {
      _finish(Outcome.mafia, 'PARITY');
    }
  }

  void _finish(Outcome winner, String reason) {
    outcome = winner;
    log('GAME_END', note: reason);
  }

  int pick(List<int> options) => options[random.nextInt(options.length)];

  /// [nightPlan] (Goal J3) may replace the random night choices: it returns
  /// the Mafia ballots, the protection and the check. Null keeps them.
  void play({
    void Function(Match, Map<int, int>, int?, int?)? experimentDay,
    (Map<int, int>, int?, int?)? Function(Match)? nightPlan,
  }) {
    while (outcome == null) {
      final mafia = members(Role.mafia);
      final others = alive.where((p) => !mafia.contains(p)).toList();
      final target = pick(others);
      final doctor = members(Role.doctor).firstOrNull,
          detective = members(Role.detective).firstOrNull;
      final protection = doctor == null
          ? null
          : pick(
              alive
                  .where((p) => p != doctor && p != previousProtection)
                  .toList(),
            );
      final check = detective == null
          ? null
          : pick(alive.where((p) => p != detective).toList());
      var ballotsAtNight = {
        for (final p in mafia) p: random.nextInt(8) == 0 ? 0 : target,
      };
      var protect = protection, checked = check;
      final plan = nightPlan?.call(this);
      if (plan != null) (ballotsAtNight, protect, checked) = plan;
      resolveNight(ballotsAtNight, protect, checked);
      if (outcome != null) break;
      final ballots = <int, int>{};
      for (final p in alive.toList()..sort()) {
        final candidates = alive.where((q) => q != p).toList();
        final accused = pick(candidates);
        if (experimentDay == null) log('ACCUSE', actor: p, target: accused);
        ballots[p] = random.nextInt(7) == 0 ? 0 : accused;
      }
      experimentDay?.call(this, ballots, detective, checked);
      final prison = prisonApprovals;
      if (prison != null) {
        prisonApprovals = null;
        resolvePrisonBallot(prison, prisonEligible);
      } else {
        resolveDay(ballots);
      }
    }
  }
}
