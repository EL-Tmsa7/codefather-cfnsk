/// Goal J3 (Ahmed, 9 December): a cunning Mafia and a doubting village.
///
/// The Mafia plan: before a move they predict what the village will
/// suspect after it (the same notes every villager bot keeps, so the Mafia
/// "know what each player will do", «المافيا استنجت كل واحد هيعمل ايه»)
/// and score the move by how much suspicion stays on them. They choose
/// among the best moves with chance, so no move is fixed
/// («دايما في حيلة مختلفه بشكل مختلف»). Night: who to kill (killing an
/// exposer confirms him, framing an innocent raises doubt on that one).
/// Day: stay quiet, play a fake Detective (a persona kept from day to day),
/// counter a real accusation, or sacrifice a doomed teammate. Votes: often
/// together on the innocent the village suspects most.
///
/// The village doubts: every innocent bot has its own trust (how sharply
/// it follows its suspicion), an accusation made by a player later proven
/// innocent weighs more, the Detective checks the players it suspects and
/// the Doctor guards a believable Detective.
library;

import 'dart:math';

import 'bot_memory.dart';
import 'hard.dart';
import 'judge.dart';
import 'match.dart';
import 'medium.dart';

class CunningParams {
  /// Weight of a player's danger (a likely Detective or Doctor) in the
  /// night plan, against the suspicion the kill leaves on the Mafia.
  final double threat;

  /// Temperatures of the choice among moves (higher = more variety).
  final double nightTemp, dayTemp;

  /// Cost of a fake claim in the day plan (claims also expose the claimer).
  final double claimCost;

  /// Chance that a Mafia bot turns on a doomed teammate.
  final double busRate;

  /// Chance that a Mafia bot votes with its team on the innocent the
  /// village suspects most, instead of one of its three top innocents.
  final double focusRate;

  /// The village's own play (tuned to help the village, never against the
  /// judge): weight of an accusation by a proven innocent, the Doctor's
  /// chance of guarding a believable Detective, the Detective's chance of
  /// checking its top suspect (else an unchecked player at random), and an
  /// innocent's chance of voting for the village's top suspect (else one of
  /// its own three top suspects).
  final double deadAccuse, doctorGuard, detectiveFocus, villageFocus;

  /// Check after J4 only (never tuned, 0 everywhere else): chance that a
  /// Mafia bot accuses a living teammate in its day speech, as a human
  /// might do to look innocent (T2-F20). Its vote is unchanged.
  final double sellRate;

  /// Goal J5 gym only (off everywhere else): chance that a Mafia bot's day
  /// speech names a random living player (teammates included), as a
  /// careless human might; its vote is unchanged.
  final double carelessRate;

  /// Goal J5 gym only: one Mafia bot plays a fake Detective and makes a
  /// claim every day (its teammates play as usual).
  final bool alwaysClaim;

  /// Goal J5 gym only: a mixed team. Each Mafia member gets one of these
  /// styles for the match (dealt in a shuffled order, so with three styles
  /// each member has its own); the night kill keeps this object's settings.
  /// Null = every member plays this object's settings.
  final List<CunningParams>? members;

  /// Goal J5 (Ahmed, 10 December: the app's bot Mafia change their way of
  /// playing every match): the team plays one of these styles, picked per
  /// match by [forMatch]. Null = always this object's settings.
  final List<CunningParams>? rotation;

  const CunningParams({
    this.threat = .5,
    this.nightTemp = .1,
    this.dayTemp = .1,
    this.claimCost = .1,
    this.busRate = .3,
    this.focusRate = .5,
    this.deadAccuse = 2,
    this.doctorGuard = .8,
    this.detectiveFocus = 1,
    this.villageFocus = 0,
    this.sellRate = 0,
    this.carelessRate = 0,
    this.alwaysClaim = false,
    this.members,
    this.rotation,
  });

  /// The settings the Mafia play match [seed] with: one style of
  /// [rotation] (a separate random stream, so nothing else changes), or
  /// this object.
  CunningParams forMatch(int seed) {
    final r = rotation;
    if (r == null || r.isEmpty) return this;
    return r[Random(seed ^ 0x7a11).nextInt(r.length)];
  }

  CunningParams _copy({
    List<double>? mafia,
    List<double>? village,
    double? sellRate,
    double? carelessRate,
    bool? alwaysClaim,
    List<CunningParams>? members,
    List<CunningParams>? rotation,
  }) {
    final m = mafia ?? values;
    final v = village ?? villageValues;
    return CunningParams(
      threat: m[0],
      nightTemp: m[1],
      dayTemp: m[2],
      claimCost: m[3],
      busRate: m[4],
      focusRate: m[5],
      deadAccuse: v[0],
      doctorGuard: v[1],
      detectiveFocus: v[2],
      villageFocus: v[3],
      sellRate: sellRate ?? this.sellRate,
      carelessRate: carelessRate ?? this.carelessRate,
      alwaysClaim: alwaysClaim ?? this.alwaysClaim,
      members: members ?? this.members,
      rotation: rotation ?? this.rotation,
    );
  }

  /// The same settings with [sellRate] set.
  CunningParams withSell(double rate) => _copy(sellRate: rate);

  /// J5 gym: the same settings with the given gym behaviours.
  CunningParams withGym({
    double? carelessRate,
    bool? alwaysClaim,
    List<CunningParams>? members,
    List<CunningParams>? rotation,
  }) => _copy(
    carelessRate: carelessRate,
    alwaysClaim: alwaysClaim,
    members: members,
    rotation: rotation,
  );

  static const villageNames = [
    'deadAccuse',
    'doctorGuard',
    'detectiveFocus',
    'villageFocus',
  ];
  List<double> get villageValues => [
    deadAccuse,
    doctorGuard,
    detectiveFocus,
    villageFocus,
  ];

  CunningParams withMafia(List<double> v) => _copy(mafia: v);

  CunningParams withVillage(List<double> v) => _copy(village: v);

  static const names = [
    'threat',
    'nightTemp',
    'dayTemp',
    'claimCost',
    'busRate',
    'focusRate',
  ];
  List<double> get values => [
    threat,
    nightTemp,
    dayTemp,
    claimCost,
    busRate,
    focusRate,
  ];
  factory CunningParams.fromValues(List<double> v) =>
      const CunningParams().withMafia(v);
}

/// A day move of one Mafia bot.
class MafiaMove {
  final String type; // 'ACCUSE' or 'CLAIM_CHECK'
  final int target;
  final bool claimsMafia; // for CLAIM_CHECK
  final String tactic; // quiet, frame, counter, bus (sell: check only)
  const MafiaMove(
    this.type,
    this.target,
    this.tactic, {
    this.claimsMafia = true,
  });
}

class Cunning {
  final CunningParams p;
  final Random rng;
  final MediumJudge _teams = MediumJudge(15, 3);

  /// The Mafia bot playing a fake Detective, kept for the match.
  int? persona;

  /// Players the Detective bot has checked (its private memory).
  final checked = <int>{};

  /// Each innocent bot's trust: the power applied to its suspicion when it
  /// picks among its three top suspects (0.5 doubtful, 1 normal, 2 quick).
  final trust = <int, double>{};

  /// Tactic counts, for the report.
  final tactics = <String, int>{};

  /// J5 gym: each Mafia member's own style ([CunningParams.members]).
  final _memberStyle = <int, CunningParams>{};
  final int _seed;

  Cunning(this.p, int seed) : rng = Random(seed ^ 0x6a33), _seed = seed;

  /// The settings Mafia member [seat] plays its day with.
  CunningParams of(int seat) => _memberStyle[seat] ?? p;

  void deal(Match game) {
    for (final s in game.roles.keys) {
      if (game.roles[s] != Role.mafia) {
        trust[s] = const [.5, 1.0, 2.0][rng.nextInt(3)];
      }
    }
    final styles = p.members;
    if (styles != null && styles.isNotEmpty) {
      // A separate stream, so the other choices stay as without a mix.
      final order = [...styles]..shuffle(Random(_seed ^ 0x5a17));
      final mafia = game.members(Role.mafia).toList()..sort();
      for (var i = 0; i < mafia.length; i++) {
        _memberStyle[mafia[i]] = order[i % order.length];
      }
    }
  }

  static Set<int> proven(Iterable<Event> public) => {
    for (final e in public)
      if (e.target != null &&
          (e.type == 'DEATH_ANNOUNCE' ||
              (e.type == 'ROLE_REVEAL' && e.result != 'MAFIA')))
        e.target!,
  };

  /// What the village believes: the Hard bots' notes, with every
  /// accusation by a proven innocent (his last one each day) weighing
  /// [CunningParams.deadAccuse]. The sum over the living is kept.
  Map<int, double> village(List<Event> public, int round, List<int> living) {
    final memory = botEvidence(public, round, Policy.hard);
    final feasible = _teams.feasible(memory);
    if (feasible.isEmpty || living.isEmpty) {
      return {for (final s in living) s: 0};
    }
    final post = hardPosterior(15, feasible, memory);
    final innocent = proven(public);
    final last = <(int, int), int>{};
    for (final e in public) {
      if (e.actor == null || e.target == null) continue;
      if (!innocent.contains(e.actor)) continue;
      if (e.type == 'ACCUSE' ||
          (e.type == 'CLAIM_CHECK' && e.result == 'MAFIA')) {
        last[(e.round, e.actor!)] = e.target!;
      }
    }
    final hits = <int, int>{};
    for (final t in last.values) {
      hits.update(t, (n) => n + 1, ifAbsent: () => 1);
    }
    final raw = {
      for (final s in living) s: post[s] * pow(p.deadAccuse, hits[s] ?? 0),
    };
    final before = living.fold(0.0, (a, s) => a + post[s]);
    final after = raw.values.fold(0.0, (a, b) => a + b);
    final k = after > 0 ? before / after : 0.0;
    return {for (final s in living) s: min(1.0, raw[s]! * k)};
  }

  static double risk(Map<int, double> notes, Iterable<int> mafia) {
    var sum = 0.0, top = 0.0;
    for (final m in mafia) {
      final v = notes[m] ?? 0;
      sum += v;
      top = max(top, v);
    }
    return sum + top;
  }

  /// Picks among options by their scores (lower is better) with chance.
  T choose<T>(List<(T, double)> options, double temp) {
    final best = options.map((o) => o.$2).reduce(min);
    final w = [for (final o in options) exp(-(o.$2 - best) / max(temp, 1e-6))];
    var r = rng.nextDouble() * w.reduce((a, b) => a + b);
    for (var i = 0; i < options.length; i++) {
      r -= w[i];
      if (r <= 0) return options[i].$1;
    }
    return options.last.$1;
  }

  void _count(String tactic) =>
      tactics.update(tactic, (n) => n + 1, ifAbsent: () => 1);

  /// How dangerous [v] is to the Mafia, from public events and the Mafia's
  /// own knowledge of their team.
  static double threat(List<Event> public, int v, Set<int> mafia) {
    var t = 0.0;
    for (final e in public) {
      if (e.actor != v) continue;
      if (e.type == 'CLAIM_CHECK') {
        t = max(t, e.result == 'MAFIA' && mafia.contains(e.target) ? 1 : .5);
      } else if (e.type == 'CLAIM_ROLE' && e.claimedRole == 'DETECTIVE') {
        t = max(t, .5);
      } else if (e.type == 'CLAIM_PROTECT' ||
          (e.type == 'CLAIM_ROLE' && e.claimedRole == 'DOCTOR')) {
        t = max(t, .4);
      }
    }
    return t;
  }

  /// The night plan: who to kill. Each candidate's death is played in the
  /// head: the village's suspicion after it, minus the candidate's danger.
  int nightTarget(Match game) {
    final public = game.publicEvents.toList();
    final mafia = game.members(Role.mafia).toSet();
    final options = nightScores(
      game,
    ).entries.map((e) => (e.key, e.value)).toList();
    final v = choose(options, p.nightTemp);
    final sorted = [...options]..sort((a, b) => a.$2.compareTo(b.$2));
    _count(
      threat(public, v, mafia) >= .5
          ? 'kill_threat'
          : v == sorted.first.$1
          ? 'kill_frame'
          : 'kill_other',
    );
    return v;
  }

  /// The score of every possible victim tonight (lower is better for the
  /// Mafia): the village's suspicion of the Mafia after that death, minus
  /// the victim's danger.
  Map<int, double> nightScores(Match game) {
    final public = game.publicEvents.toList();
    final mafia = game.members(Role.mafia).toSet();
    final living = game.alive.toList()..sort();
    final options = <int, double>{};
    for (final v in living.where((s) => !mafia.contains(s))) {
      final after = [
        ...public,
        Event(0, game.round, 'DAY', 'DEATH_ANNOUNCE', target: v),
        if (game.revealRoles)
          Event(
            0,
            game.round,
            'DAY',
            'ROLE_REVEAL',
            target: v,
            result: 'CITIZEN',
          ),
      ];
      final notes = village(
        after,
        game.round,
        living.where((s) => s != v).toList(),
      );
      options[v] = risk(notes, mafia) - p.threat * threat(public, v, mafia);
    }
    return options;
  }

  /// A teammate the village is about to expel: its top suspect by a clear
  /// margin.
  int? doomedTeammate(Map<int, double> notes, Set<int> mafia) {
    if (notes.length < 2) return null;
    final order = notes.keys.toList()
      ..sort((a, b) => notes[b]!.compareTo(notes[a]!));
    final top = order.first;
    if (!mafia.contains(top)) return null;
    return notes[top]! >= 1.5 * notes[order[1]]! ? top : null;
  }

  /// The day move of a Mafia bot [seat], planned on the current notes.
  MafiaMove mafiaDay(Match game, int seat, int quietTarget) {
    final public = game.publicEvents.toList();
    final mafia = game.members(Role.mafia).toSet();
    final living = game.alive.toList()..sort();
    final q = of(seat);
    if (q.sellRate > 0 && rng.nextDouble() < q.sellRate) {
      final mates = living.where((m) => m != seat && mafia.contains(m));
      if (mates.isNotEmpty) {
        _count('sell');
        final list = mates.toList();
        return MafiaMove('ACCUSE', list[rng.nextInt(list.length)], 'sell');
      }
    }
    if (q.carelessRate > 0 && rng.nextDouble() < q.carelessRate) {
      final others = living.where((m) => m != seat).toList();
      _count('careless');
      return MafiaMove(
        'ACCUSE',
        others[rng.nextInt(others.length)],
        'careless',
      );
    }
    final notes = village(public, game.round, living);
    final doomed = doomedTeammate(notes, mafia);
    if (doomed != null && doomed != seat && rng.nextDouble() < q.busRate) {
      _count('bus');
      return MafiaMove('ACCUSE', doomed, 'bus');
    }
    final base = risk(notes, mafia);
    // J5 gym: the fake Detective of an always-claiming team never stays
    // quiet (the first member to speak takes the persona).
    final mustClaim = q.alwaysClaim && (persona == null || persona == seat);
    final options = <(MafiaMove, double)>[
      if (!mustClaim) (MafiaMove('ACCUSE', quietTarget, 'quiet'), base),
    ];
    final cost =
        q.claimCost * (persona == seat ? .5 : (persona == null ? 1 : 3));
    double after(int target) => risk(
      village(
        [
          ...public,
          Event(
            0,
            game.round,
            'DAY',
            'CLAIM_CHECK',
            actor: seat,
            target: target,
            result: 'MAFIA',
          ),
        ],
        game.round,
        living,
      ),
      mafia,
    );
    final innocents = living.where((s) => !mafia.contains(s)).toList()
      ..sort((a, b) => notes[b]!.compareTo(notes[a]!));
    for (final t in innocents.take(3)) {
      options.add((MafiaMove('CLAIM_CHECK', t, 'frame'), after(t) + cost));
    }
    final accusers = {
      for (final e in public)
        if (e.type == 'CLAIM_CHECK' &&
            e.result == 'MAFIA' &&
            e.round >= game.round - 1 &&
            e.actor != null &&
            !mafia.contains(e.actor) &&
            game.alive.contains(e.actor) &&
            mafia.contains(e.target))
          e.actor!,
    };
    for (final a in accusers) {
      options.add((MafiaMove('CLAIM_CHECK', a, 'counter'), after(a) + cost));
    }
    final move = choose(options, q.dayTemp);
    if (move.type == 'CLAIM_CHECK') persona ??= seat;
    _count(move.tactic);
    return move;
  }

  /// A Mafia bot's vote target for a day without a hint (also what it
  /// says when quiet): together on the village's top innocent, or one of
  /// its three top innocents.
  int mafiaVote(
    Match game,
    int seat,
    Map<int, double> notes,
    int Function(List<int>, Map<int, double>) pickTop3,
  ) {
    final mafia = game.members(Role.mafia).toSet();
    final innocents = (game.alive.toList()..sort())
        .where((s) => !mafia.contains(s))
        .toList();
    if (rng.nextDouble() < of(seat).focusRate) {
      return innocents.reduce((a, b) => notes[b]! > notes[a]! ? b : a);
    }
    return pickTop3(innocents, notes);
  }

  /// One of an innocent's three top suspects, sharpened by its trust.
  int innocentPick(
    int seat,
    List<int> pool,
    Map<int, double> notes,
    int Function(List<int>, Map<int, double>) pickTop3,
  ) {
    if (rng.nextDouble() < p.villageFocus) {
      return pool.reduce((a, b) => notes[b]! > notes[a]! ? b : a);
    }
    final g = trust[seat] ?? 1;
    return pickTop3(pool, {
      for (final s in pool) s: pow(notes[s]!, g).toDouble(),
    });
  }

  /// The Detective bot checks the living player it suspects most and has
  /// not checked yet.
  int? detectiveCheck(Match game, int detective) {
    final living = game.alive.toList()..sort();
    final options = living
        .where((s) => s != detective && !checked.contains(s))
        .toList();
    if (options.isEmpty) {
      final any = living.where((s) => s != detective).toList();
      return any.isEmpty ? null : any[rng.nextInt(any.length)];
    }
    final notes = village(game.publicEvents.toList(), game.round, living);
    options.shuffle(rng);
    final t = rng.nextDouble() < p.detectiveFocus
        ? options.reduce((a, b) => notes[b]! > notes[a]! ? b : a)
        : options.first;
    checked.add(t);
    return t;
  }

  /// The Doctor bot guards the most believable Detective claimant, else
  /// protects at random (never itself or the same player twice running).
  int? doctorProtect(Match game, int doctor) {
    final legal = (game.alive.toList()..sort())
        .where((s) => s != doctor && s != game.previousProtection)
        .toList();
    if (legal.isEmpty) return null;
    final public = game.publicEvents.toList();
    final innocent = proven(public);
    final claims = <int, int>{};
    final liars = <int>{};
    for (final e in public) {
      if (e.actor == null) continue;
      if (e.type == 'CLAIM_CHECK') {
        claims.update(e.actor!, (n) => n + 1, ifAbsent: () => 1);
        if (e.result == 'MAFIA' && innocent.contains(e.target)) {
          liars.add(e.actor!);
        }
      }
    }
    final believable = legal
        .where((s) => claims.containsKey(s) && !liars.contains(s))
        .toList();
    if (believable.isNotEmpty && rng.nextDouble() < p.doctorGuard) {
      return believable.reduce((a, b) => claims[b]! > claims[a]! ? b : a);
    }
    return legal[rng.nextInt(legal.length)];
  }
}
