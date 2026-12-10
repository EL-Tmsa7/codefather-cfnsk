/// Goal J4 (Ahmed, 9 December): Codefather reads the Mafia's planning in
/// reverse («القاضي يقرا خطة المافيا بالعكس»).
///
/// For every possible Mafia team the judge asks: if these three were the
/// Mafia and played the J3 playbook (lib/cunning.dart), how likely is
/// everything they did in public? The village's notes are public (every
/// bot computes them from public events), so the notes after each possible
/// night death, after each possible fake claim and at each speaker's turn
/// are computed once; only the team part changes from team to team.
///
/// The judge knows the playbook, not the Mafia's settings: [ReverseParams]
/// holds its own guesses, tuned with Hill Climbing. [ReverseParams.stray]
/// is the share of moves it does not explain by the playbook, so a Mafia
/// that plays differently (a human) cannot fool it with one odd move.
///
/// Pieces of the likelihood, each with a switch so it can be measured alone:
///  * night: the night kill, a softmax over the possible victims of the
///    suspicion the kill leaves on the team minus the victim's danger;
///  * day: each member's daily move (a quiet accusation of its vote
///    intention, a fake claim, a counter-claim, a sacrifice of a doomed
///    teammate) and its free-day vote, against the same events as an
///    innocent would make them (one of its own three top suspects, with an
///    unknown trust);
///  * Detective: claims by players outside the team come from one real
///    Detective (the J1 speech model's Detective part).
library;

import 'dart:math';

import 'cunning.dart';
import 'judge.dart';

class ReverseParams {
  /// The judge's guesses of the Mafia's settings (see [CunningParams]).
  final double threat, nightTemp, dayTemp, claimCost, busRate, focusRate;

  /// Share of a day's or night's events not explained by the playbook.
  final double stray;

  /// Power on the team likelihood (calibrates the announcement).
  final double scale;

  /// Detective model: weight of a claim that does not fit the team.
  final double noise;

  /// Weights of the pieces (1 = on, 0 = off).
  final double night, day;

  /// J5: the judge's guess of the chance that a Mafia member accuses a
  /// living teammate in its day speech (its vote unchanged). 0 = the J4
  /// playbook, where a Mafia member never names a teammate.
  final double sellRate;

  const ReverseParams({
    this.threat = .5,
    this.nightTemp = .1,
    this.dayTemp = .1,
    this.claimCost = .1,
    this.busRate = .3,
    this.focusRate = .5,
    this.stray = .05,
    this.scale = 1,
    this.noise = .0015,
    this.night = 1,
    this.day = 1,
    this.sellRate = 0,
  });

  static const names = [
    'threat',
    'nightTemp',
    'dayTemp',
    'claimCost',
    'busRate',
    'focusRate',
    'stray',
    'scale',
    'noise',
    'night',
    'day',
    'sellRate',
  ];

  List<double> get values => [
    threat,
    nightTemp,
    dayTemp,
    claimCost,
    busRate,
    focusRate,
    stray,
    scale,
    noise,
    night,
    day,
    sellRate,
  ];

  /// [v] has 11 values (J4) or 12 (with [sellRate]).
  factory ReverseParams.fromValues(List<double> v) => ReverseParams(
    threat: v[0],
    nightTemp: v[1],
    dayTemp: v[2],
    claimCost: v[3],
    busRate: v[4],
    focusRate: v[5],
    stray: v[6],
    scale: v[7],
    noise: v[8],
    night: v[9],
    day: v[10],
    sellRate: v.length > 11 ? v[11] : 0,
  );

  ReverseParams copyWith({double? night, double? day}) =>
      ReverseParams.fromValues(
        [...values]
          ..[9] = night ?? this.night
          ..[10] = day ?? this.day,
      );

  /// The judge's guesses set to the Mafia's real settings (a reference
  /// only: it shows how much knowing the settings would add).
  factory ReverseParams.knowing(CunningParams c, {double stray = .05}) =>
      ReverseParams(
        threat: c.threat,
        nightTemp: c.nightTemp,
        dayTemp: c.dayTemp,
        claimCost: c.claimCost,
        busRate: c.busRate,
        focusRate: c.focusRate,
        stray: stray,
      );

  @override
  String toString() => [
    for (var i = 0; i < names.length; i++) '${names[i]}=${values[i]}',
  ].join(' ');
}

/// Probability that [t] is the pick of `pickTop3` (lib/policy_match.dart)
/// over [pool] with weights [v]: the three highest (ties shuffled), then a
/// choice proportional to the weight (uniform when all are zero).
double pTop3(int t, List<int> pool, Map<int, double> v) {
  if (!pool.contains(t)) return 0;
  final k = min(3, pool.length);
  final vals = [for (final s in pool) v[s]!]..sort((a, b) => b.compareTo(a));
  final bound = vals[k - 1];
  final vt = v[t]!;
  double inTop;
  if (vt > bound) {
    inTop = 1;
  } else if (vt == bound) {
    final above = vals.where((x) => x > bound).length;
    final tied = vals.where((x) => x == bound).length;
    inTop = (k - above) / tied;
  } else {
    return 0;
  }
  var total = 0.0;
  for (var i = 0; i < k; i++) {
    total += vals[i];
  }
  return total > 0 ? inTop * vt / total : inTop / k;
}

/// `amongTop3` of lib/policy_match.dart: a bot keeps its pick while it is
/// not below the third highest suspicion.
bool amongTop3(int want, List<int> pool, Map<int, double> notes) {
  if (!pool.contains(want)) return false;
  final values = [for (final s in pool) notes[s]!]
    ..sort((a, b) => b.compareTo(a));
  return notes[want]! >= values[min(2, values.length - 1)] - 1e-12;
}

/// One night of the public timeline.
class _Night {
  final int round, index; // index of NIGHT_START in the public list
  final List<int> living;
  int? victim;
  _Night(this.round, this.index, this.living);
}

/// One day: speeches and votes.
class _Day {
  final int round;
  final List<int> living;
  final List<int> speeches = []; // indices of ACCUSE / CLAIM_CHECK
  int? firstSpeech, firstVote;
  final Map<int, int?> votes = {};
  _Day(this.round, this.living);
}

/// What a judge needs from a model of the Mafia's play (J4 single style,
/// J5 a mix of styles).
abstract class TeamModel {
  /// Suspicion of every seat (index 1..15), summing to the team size.
  List<double> scores(
    List<Event> pub,
    List<List<int>> teams, {
    List<double>? extraLog,
  });

  /// Informant: call once per hint, then [dayScore] and [fitCounts].
  void load(List<Event> pub);
  double dayScore(List<int> team);
  (int, int, int) fitCounts(List<int> team);
}

class ReversePlanner implements TeamModel {
  final ReverseParams p;
  final Cunning _brain;

  /// The Hard level: the Detective publishes clears through this day.
  final int? clearsThroughDay;

  /// The room rules: the role of a night victim is revealed.
  final bool revealRoles;

  /// The village's notes; J5 shares them between the styles of a mix
  /// (they do not depend on the Mafia's style).
  final Map<String, Map<int, double>> _notes;

  // Probabilities of finished parts, kept for the whole match (a day's
  // speech and vote never change once logged).
  final _nightCache = <int, double>{};
  final _memberCache = <int, double>{};
  final _innocentCache = <int, double>{};

  static int _teamKey(List<int> team) {
    final t = [...team]..sort();
    return t.fold(0, (a, s) => a * 16 + s);
  }

  ReversePlanner(
    this.p,
    CunningParams village, {
    this.clearsThroughDay,
    this.revealRoles = false,
    Map<String, Map<int, double>>? sharedNotes,
  }) : _brain = Cunning(village, 0),
       _notes = sharedNotes ?? {};

  static const _relevant = {
    'CLAIM_CHECK',
    'DEATH_ANNOUNCE',
    'ROLE_REVEAL',
    'JAIL',
    'ELIMINATE',
    'NIGHT_START',
    'VOTE',
    'ASK_CODEFATHER',
  };

  late List<Event> _pub;
  late List<int> _rc; // relevant events before each index
  late List<int> _claims; // indices of CLAIM_CHECK events
  late List<_Night> _nights;
  late List<_Day> _days;
  late Set<int> _guided;

  void _timeline(List<Event> pub) {
    _pub = pub;
    final countAccuse = _brain.p.deadAccuse != 1;
    _rc = List.filled(pub.length + 1, 0);
    for (var i = 0; i < pub.length; i++) {
      final t = pub[i].type;
      _rc[i + 1] =
          _rc[i] +
          (_relevant.contains(t) || (countAccuse && t == 'ACCUSE') ? 1 : 0);
    }
    _nights = [];
    _days = [];
    _claims = [
      for (var i = 0; i < pub.length; i++)
        if (pub[i].type == 'CLAIM_CHECK' && pub[i].actor != null) i,
    ];
    final living = {for (var s = 1; s <= 15; s++) s};
    _Day? day;
    for (var i = 0; i < pub.length; i++) {
      final e = pub[i];
      switch (e.type) {
        case 'NIGHT_START':
          _nights.add(_Night(e.round, i, living.toList()..sort()));
        case 'DEATH_ANNOUNCE':
          if (_nights.isNotEmpty && _nights.last.round == e.round) {
            _nights.last.victim = e.target;
          }
          living.remove(e.target);
        case 'ELIMINATE' || 'JAIL':
          living.remove(e.target);
        case 'ACCUSE' || 'CLAIM_CHECK':
          if (e.phase != 'DAY' || e.actor == null) break;
          if (day == null || day.round != e.round) {
            day = _Day(e.round, living.toList()..sort());
            day.firstSpeech = i;
            _days.add(day);
          }
          day.speeches.add(i);
        case 'VOTE':
          if (day != null && day.round == e.round && e.actor != null) {
            day.firstVote ??= i;
            day.votes[e.actor!] = e.target;
          }
      }
    }
    _guided = _guidedDays(pub);
  }

  static Set<int> _guidedDays(List<Event> public) {
    final hints = <int>{};
    int? announced;
    for (final e in public) {
      if (e.type == 'ASK_CODEFATHER') hints.add(e.round);
      if (e.type == 'CODEFATHER_ANNOUNCE' || e.type == 'PRISON_BALLOT') {
        announced = announced == null || e.round < announced
            ? e.round
            : announced;
      }
    }
    final last = public.isEmpty ? 0 : public.map((e) => e.round).reduce(max);
    return {
      ...hints,
      if (announced != null)
        for (var r = announced; r <= last; r++) r,
    };
  }

  /// The village's notes on the public events before [index] of round
  /// [round], plus [extra] hypothetical events, over [living].
  Map<int, double> _notesAt(
    String key,
    int index,
    int round,
    List<int> living, [
    List<Event> extra = const [],
  ]) => _notes.putIfAbsent(
    key,
    () => _brain.village([..._pub.sublist(0, index), ...extra], round, living),
  );

  Map<int, double> _dayNotes(_Day d, int index) =>
      _notesAt('P|${d.round}|${_rc[index]}', index, d.round, d.living);

  Map<int, double> _nightNotes(_Night n, int u) => _notesAt(
    'N|${n.round}|$u',
    n.index,
    n.round,
    n.living.where((s) => s != u).toList(),
    [
      Event(0, n.round, 'DAY', 'DEATH_ANNOUNCE', target: u),
      if (revealRoles)
        Event(0, n.round, 'DAY', 'ROLE_REVEAL', target: u, result: 'CITIZEN'),
    ],
  );

  Map<int, double> _claimNotes(_Day d, int index, int m, int t) => _notesAt(
    'C|${d.round}|${_rc[index]}|$m|$t',
    index,
    d.round,
    d.living,
    [
      Event(
        0,
        d.round,
        'DAY',
        'CLAIM_CHECK',
        actor: m,
        target: t,
        result: 'MAFIA',
      ),
    ],
  );

  static double _risk(Map<int, double> notes, Iterable<int> mafia) =>
      Cunning.risk(notes, mafia);

  double _softmaxShare(List<double> scores, int pick, double temp) {
    final best = scores.reduce(min);
    final t = max(temp, 1e-6);
    var total = 0.0;
    for (final s in scores) {
      total += exp(-(s - best) / t);
    }
    return exp(-(scores[pick] - best) / t) / total;
  }

  final _threatBase = <String, (double, List<int>)>{};

  /// [Cunning.threat] of [u] before night [n] for the living members
  /// [alive]: 1 if [u] claimed one of them is Mafia, else its base danger
  /// (any check claim .5, a Detective role claim .5, a Doctor claim .4).
  double _threat(_Night n, int u, List<int> alive) {
    final (base, named) = _threatBase.putIfAbsent('${n.index}|$u', () {
      var t = 0.0;
      final named = <int>[];
      for (var i = 0; i < n.index; i++) {
        final e = _pub[i];
        if (e.actor != u) continue;
        if (e.type == 'CLAIM_CHECK') {
          t = max(t, .5);
          if (e.result == 'MAFIA' && e.target != null) named.add(e.target!);
        } else if (e.type == 'CLAIM_ROLE' && e.claimedRole == 'DETECTIVE') {
          t = max(t, .5);
        } else if (e.type == 'CLAIM_PROTECT' ||
            (e.type == 'CLAIM_ROLE' && e.claimedRole == 'DOCTOR')) {
          t = max(t, .4);
        }
      }
      return (t, named);
    });
    return named.any(alive.contains) ? 1 : base;
  }

  /// Log-likelihood of the night kills for team [team].
  double _nightLog(List<int> team) {
    var out = 0.0;
    for (final n in _nights) {
      final v = n.victim;
      if (v == null) continue;
      final alive = team.where(n.living.contains).toList();
      if (alive.isEmpty) continue;
      final options = n.living.where((s) => !team.contains(s)).toList();
      final pick = options.indexOf(v);
      if (pick < 0) return double.negativeInfinity;
      final share = _nightCache.putIfAbsent(_teamKey(team) * 32 + n.round, () {
        final scores = [
          for (final u in options)
            _risk(_nightNotes(n, u), alive) - p.threat * _threat(n, u, alive),
        ];
        return _softmaxShare(scores, pick, p.nightTemp);
      });
      out += log((1 - p.stray) * share + p.stray / options.length);
    }
    return out;
  }

  /// The day start's notes (vote intentions are drawn from them).
  Map<int, double> _startNotes(_Day d) => _dayNotes(d, d.firstSpeech!);

  /// Probability of a Mafia member's intention [t] under [team].
  double _intention(_Day d, List<int> team, int t) {
    final notes = _startNotes(d);
    final innocents = d.living.where((s) => !team.contains(s)).toList();
    if (innocents.isEmpty) return 0;
    final top = innocents.reduce((a, b) => notes[b]! > notes[a]! ? b : a);
    return p.focusRate * (t == top ? 1 : 0) +
        (1 - p.focusRate) * pTop3(t, innocents, notes);
  }

  /// Probability that member [m] of [team] made its speech event at
  /// [index] (and, on a free day, its [vote]). J5: with [ReverseParams.
  /// sellRate] the member accuses a living teammate instead (its vote is
  /// still its intention), else it plays the playbook.
  double _mafiaDay(_Day d, List<int> team, int m, int index, int? vote) {
    final play = _mafiaPlaybook(d, team, m, index, vote);
    if (p.sellRate == 0) return play;
    final mates = [
      for (final x in team)
        if (x != m && d.living.contains(x)) x,
    ];
    if (mates.isEmpty) return play;
    final e = _pub[index];
    var sell = 0.0;
    if (e.type == 'ACCUSE' && e.target != null && mates.contains(e.target)) {
      final free = vote != null && !_guided.contains(d.round);
      sell =
          p.sellRate /
          mates.length *
          (free ? _intention(d, team, vote) : 1);
    }
    return sell + (1 - p.sellRate) * play;
  }

  double _mafiaPlaybook(_Day d, List<int> team, int m, int index, int? vote) {
    final e = _pub[index];
    final notes = _dayNotes(d, index);
    final alive = team.where(d.living.contains).toList();
    // A teammate the village is about to expel (Cunning.doomedTeammate).
    final order = [...d.living]..sort((a, b) => notes[b]!.compareTo(notes[a]!));
    int? doomed;
    if (order.length >= 2 &&
        alive.contains(order[0]) &&
        notes[order[0]]! >= 1.5 * notes[order[1]]!) {
      doomed = order[0];
    }
    final pb = doomed != null && doomed != m ? p.busRate : 0.0;
    // The move options and their scores (lower is better).
    final base = _risk(notes, alive);
    var persona = -1; // the team's first claimant before this move
    for (final i in _claims) {
      if (i >= index) break;
      final c = _pub[i];
      if (team.contains(c.actor)) {
        persona = c.actor!;
        break;
      }
    }
    final cost =
        p.claimCost * (persona == m ? .5 : (persona == -1 ? 1.0 : 3.0));
    final targets = <int>[];
    final scores = <double>[base];
    final innocents = d.living.where((s) => !team.contains(s)).toList()
      ..sort((a, b) => notes[b]!.compareTo(notes[a]!));
    for (final t in innocents.take(3)) {
      targets.add(t);
      scores.add(_risk(_claimNotes(d, index, m, t), alive) + cost);
    }
    final accusers = <int>{};
    for (final i in _claims) {
      if (i >= index) break;
      final c = _pub[i];
      if (c.result == 'MAFIA' &&
          c.round >= d.round - 1 &&
          c.actor != null &&
          !team.contains(c.actor) &&
          d.living.contains(c.actor) &&
          alive.contains(c.target)) {
        accusers.add(c.actor!);
      }
    }
    for (final a in accusers) {
      targets.add(a);
      scores.add(_risk(_claimNotes(d, index, m, a), alive) + cost);
    }
    final best = scores.reduce(min);
    final temp = max(p.dayTemp, 1e-6);
    final w = [for (final s in scores) exp(-(s - best) / temp)];
    final total = w.reduce((a, b) => a + b);
    final free = vote != null && !_guided.contains(d.round);
    if (e.type == 'ACCUSE' && e.target == null) {
      // A speech without a named target (a room player who said something
      // else): only the vote is seen.
      if (!free) return pb + (1 - pb) * (w[0] / total);
      return pb * (vote == doomed ? 1 : 0) +
          (1 - pb) * (w[0] / total) * _intention(d, team, vote);
    }
    if (e.type == 'ACCUSE') {
      final t = e.target!;
      if (free && vote != t) return 0;
      final bus = doomed != null && t == doomed ? pb : 0.0;
      return bus + (1 - pb) * (w[0] / total) * _intention(d, team, t);
    }
    if (e.type == 'CLAIM_CHECK' && e.result == 'MAFIA') {
      var share = 0.0;
      for (var i = 0; i < targets.length; i++) {
        if (targets[i] == e.target) share += w[i + 1];
      }
      return (1 - pb) * share / total * (free ? _intention(d, team, vote) : 1);
    }
    return 0; // the Mafia never publish a clear
  }

  /// Probability that innocent [s] with trust [g] made its speech at
  /// [index] and its free-day [vote] (a Detective's claim counts as 1 here:
  /// the Detective part scores it).
  double _innocentDay(_Day d, int s, double g, int index, int? vote) {
    final e = _pub[index];
    final pool = d.living.where((q) => q != s).toList();
    final start = _startNotes(d);
    final powered = {for (final q in pool) q: pow(start[q]!, g).toDouble()};
    final free = vote != null && !_guided.contains(d.round);
    double keep(int want) {
      final at = _dayNotes(d, d.firstVote!);
      if (amongTop3(want, pool, at)) return want == vote ? 1 : 0;
      final pv = {for (final q in pool) q: pow(at[q]!, g).toDouble()};
      return pTop3(vote!, pool, pv);
    }

    if (e.type == 'ACCUSE' && e.target != null) {
      final t = e.target!;
      final say = pTop3(t, pool, powered);
      return free ? say * keep(t) : say;
    }
    if (!free) return 1;
    var sum = 0.0;
    for (final i in pool) {
      final pi = pTop3(i, pool, powered);
      if (pi > 0) sum += pi * keep(i);
    }
    return sum;
  }

  /// The J1 speech model's Detective part: claims by players outside the
  /// team come from one Detective (hard_opening.dart, with the cunning
  /// Mafia: they never publish a clear).
  double _detectiveLog(List<int> team) {
    final nightsWithDeath = {
      for (final n in _nights)
        if (n.victim != null) n.round,
    };
    final like = List.filled(16, 1.0);
    for (final d in _days) {
      final speakers = {for (final i in d.speeches) _pub[i].actor!};
      final checkChoices =
          speakers.length - (nightsWithDeath.contains(d.round) ? 0 : 1);
      final livingMafia = team.where(speakers.contains).length;
      final clears = clearsThroughDay != null && d.round <= clearsThroughDay!;
      for (final i in d.speeches) {
        final e = _pub[i];
        final actor = e.actor!;
        if (team.contains(actor)) continue;
        final isClaim =
            e.type == 'CLAIM_CHECK' &&
            (e.result == 'MAFIA' || (clears && e.result == 'NOT_MAFIA'));
        if (!isClaim) {
          like[actor] *= clears ? p.noise : 1 - livingMafia / checkChoices;
          continue;
        }
        final fits = e.result == 'MAFIA'
            ? team.contains(e.target)
            : !team.contains(e.target);
        for (var det = 1; det <= 15; det++) {
          like[det] *= det == actor && fits ? 1 / checkChoices : p.noise;
        }
      }
    }
    var sum = 0.0;
    for (var det = 1; det <= 15; det++) {
      if (!team.contains(det)) sum += like[det];
    }
    return log(max(sum, 1e-300));
  }

  /// Uniform share of a day's events, for [ReverseParams.stray].
  double _uniform(_Day d, int s, int index, int? vote) {
    final n = max(1, d.living.length - 1);
    final free = vote != null && !_guided.contains(d.round);
    return free ? 1 / (n * n) : 1 / n;
  }

  /// Log of P(innocent's days) for every seat, averaged over its trust.
  Map<int, double> _innocentLogs() {
    final out = <int, double>{};
    for (var s = 1; s <= 15; s++) {
      final perTrust = <double>[];
      for (final g in const [.5, 1.0, 2.0]) {
        var l = 0.0;
        for (final d in _days) {
          for (final i in d.speeches) {
            if (_pub[i].actor != s) continue;
            final vote = d.firstVote == null ? null : d.votes[s];
            final key =
                ((s * 4 + (g * 2).round()) * 32 + d.round) * 2 +
                (vote == null ? 0 : 1);
            final pr = _innocentCache.putIfAbsent(
              key,
              () => _innocentDay(d, s, g, i, vote),
            );
            l += log(
              (1 - p.stray) * pr + p.stray * _uniform(d, s, i, vote),
            );
          }
        }
        perTrust.add(l);
      }
      final top = perTrust.reduce(max);
      out[s] =
          top + log(perTrust.map((x) => exp(x - top)).reduce((a, b) => a + b) / 3);
    }
    return out;
  }

  /// Log of P(member's days | team), each day mixed with [stray].
  double _memberLog(List<int> team, int m) {
    var l = 0.0;
    for (final d in _days) {
      for (final i in d.speeches) {
        if (_pub[i].actor != m) continue;
        final vote = d.firstVote == null ? null : d.votes[m];
        final key =
            ((_teamKey(team) * 16 + m) * 32 + d.round) * 2 +
            (vote == null ? 0 : 1);
        final pr = _memberCache.putIfAbsent(
          key,
          () => _mafiaDay(d, team, m, i, vote),
        );
        l += log((1 - p.stray) * pr + p.stray * _uniform(d, m, i, vote));
      }
    }
    return l;
  }

  // J5: the parts of [teamLogWeights], for a mix of styles (StyleMix).

  /// Reads the public events; call before the parts below.
  void prepare(List<Event> pub) {
    _timeline(pub);
    _loadedInnocent = null;
  }

  /// Log-likelihood of the night kills for [team] (this style).
  double nightPart(List<int> team) => _nightLog(team);

  /// Log-likelihood of member [m]'s days as Mafia of [team] (this style).
  double memberPart(List<int> team, int m) => _memberLog(team, m);

  /// Log-likelihood of every seat's days as an innocent.
  Map<int, double> innocentPart() => _loadedInnocent ??= _innocentLogs();

  /// The Detective part (style-free).
  double detectivePart(List<int> team) => _detectiveLog(team);

  /// Informant's coarse use of the same model (J4): call [load] once per
  /// hint, then [fitCounts] per team.
  @override
  void load(List<Event> pub) {
    _timeline(pub);
    _loadedInnocent = null;
  }

  Map<int, double>? _loadedInnocent;

  /// For [team] after [load]: the log-likelihood ratio of its members'
  /// day moves (accusations, claims, votes) under the playbook against the
  /// same moves made by innocents (the day part of [teamLogWeights]).
  @override
  double dayScore(List<int> team) {
    final innocent = _loadedInnocent ??= _innocentLogs();
    return team.fold(0.0, (a, m) => a + _memberLog(team, m) - innocent[m]!);
  }

  /// For [team]: nights whose victim was the team's best kill by the
  /// playbook (ties count), and the members' accusations that a Mafia
  /// member of this team could make (one of the three top innocents or the
  /// village's top innocent) and those it could not.
  @override
  (int, int, int) fitCounts(List<int> team) {
    var best = 0, fit = 0, misfit = 0;
    for (final n in _nights) {
      final v = n.victim;
      final alive = team.where(n.living.contains).toList();
      if (v == null || alive.isEmpty) continue;
      final options = n.living.where((s) => !team.contains(s)).toList();
      if (!options.contains(v)) continue;
      final score = {
        for (final u in options)
          u: _risk(_nightNotes(n, u), alive) - p.threat * _threat(n, u, alive),
      };
      final low = score.values.reduce(min);
      if (score[v]! <= low + 1e-9) best++;
    }
    for (final d in _days) {
      for (final i in d.speeches) {
        final e = _pub[i];
        if (e.type != 'ACCUSE' || e.target == null) continue;
        if (!team.contains(e.actor)) continue;
        if (_intention(d, team, e.target!) > 0) {
          fit++;
        } else {
          misfit++;
        }
      }
    }
    return (best, fit, misfit);
  }

  /// For tests and examples: the probability the playbook gives to every
  /// public move of [team] (night kills, each member's day) and of every
  /// other player as an innocent (its best trust), without [stray].
  List<(String, int, int, double)> explain(List<Event> pub, List<int> team) {
    _timeline(pub);
    final out = <(String, int, int, double)>[];
    for (final n in _nights) {
      final v = n.victim;
      final alive = team.where(n.living.contains).toList();
      if (v == null || alive.isEmpty) continue;
      final options = n.living.where((s) => !team.contains(s)).toList();
      final scores = [
        for (final u in options)
          _risk(_nightNotes(n, u), alive) - p.threat * _threat(n, u, alive),
      ];
      out.add((
        'night',
        n.round,
        v,
        _softmaxShare(scores, options.indexOf(v), p.nightTemp),
      ));
    }
    for (final d in _days) {
      for (final i in d.speeches) {
        final s = _pub[i].actor!;
        final vote = d.firstVote == null ? null : d.votes[s];
        if (team.contains(s)) {
          out.add(('mafia', d.round, s, _mafiaDay(d, team, s, i, vote)));
        } else {
          out.add((
            'innocent',
            d.round,
            s,
            [
              for (final g in const [.5, 1.0, 2.0])
                _innocentDay(d, s, g, i, vote),
            ].reduce(max),
          ));
        }
      }
    }
    return out;
  }

  /// J5 style fit: for the real [team], every night kill and every member
  /// day as (kind, probability under this style without stray, the uniform
  /// share that [ReverseParams.stray] mixes in).
  List<(String, double, double)> explainMafia(
    List<Event> pub,
    List<int> team,
  ) {
    _timeline(pub);
    final out = <(String, double, double)>[];
    for (final n in _nights) {
      final v = n.victim;
      final alive = team.where(n.living.contains).toList();
      if (v == null || alive.isEmpty) continue;
      final options = n.living.where((s) => !team.contains(s)).toList();
      final pick = options.indexOf(v);
      if (pick < 0) continue;
      final scores = [
        for (final u in options)
          _risk(_nightNotes(n, u), alive) - p.threat * _threat(n, u, alive),
      ];
      out.add((
        'night',
        _softmaxShare(scores, pick, p.nightTemp),
        1 / options.length,
      ));
    }
    for (final d in _days) {
      for (final i in d.speeches) {
        final s = _pub[i].actor!;
        if (!team.contains(s)) continue;
        final vote = d.firstVote == null ? null : d.votes[s];
        out.add((
          'mafia',
          _mafiaDay(d, team, s, i, vote),
          _uniform(d, s, i, vote),
        ));
      }
    }
    return out;
  }

  /// Log-weight of every team in [teams] given the public events [pub].
  List<double> teamLogWeights(List<Event> pub, List<List<int>> teams) {
    _timeline(pub);
    final innocent = p.day == 0 ? const <int, double>{} : _innocentLogs();
    return [
      for (final team in teams)
        p.scale *
            ((p.night == 0 ? 0 : p.night * _nightLog(team)) +
                (p.day == 0
                    ? 0
                    : p.day *
                          team.fold(
                            0.0,
                            (a, m) => a + _memberLog(team, m) - innocent[m]!,
                          )) +
                _detectiveLog(team)),
    ];
  }

  /// Suspicion of every seat (index 1..15), summing to the team size, from
  /// [teamLogWeights] plus optional [extraLog] per team.
  @override
  List<double> scores(
    List<Event> pub,
    List<List<int>> teams, {
    List<double>? extraLog,
  }) {
    final out = List.filled(16, 0.0);
    if (teams.isEmpty) return out;
    final logs = teamLogWeights(pub, teams);
    if (extraLog != null) {
      for (var i = 0; i < logs.length; i++) {
        logs[i] += extraLog[i];
      }
    }
    final peak = logs.reduce(max);
    if (!peak.isFinite) return out;
    var total = 0.0;
    for (var i = 0; i < teams.length; i++) {
      final w = exp(logs[i] - peak);
      total += w;
      for (final id in teams[i]) {
        out[id] += w;
      }
    }
    return [for (final x in out) x / total];
  }
}
