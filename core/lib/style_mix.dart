/// Goal J5-2 (Ahmed, 10 December): the judge does not assume one Mafia
/// style («ونحسنه على انواع مختلفه من المكر»).
///
/// J4's Codefather read the match with one playbook, so one move the
/// playbook forbids (a Mafia member accusing a teammate) ruled the real
/// team out and made it 99.99% sure of innocents. Here the judge
/// keeps several styles at once, each one a [ReverseParams] learned from
/// training matches of one gym style, and trusts each by how well it
/// explains the match so far: the likelihood of a team is the mix
/// P(match | team) = Σ_k prior_k · P(match | team, style k). Inside every
/// style a share of moves stays unexplained ([ReverseParams.stray]), so an
/// odd move lowers a team and never erases it.
///
/// Two readings are mixed by [MixOptions.memberMix]: the whole team plays
/// one style, or each member has its own (a mixed team).
///
/// The village's notes do not depend on the Mafia's style, so all styles
/// share them; only the cheap team parts are computed per style.
library;

import 'dart:math';

import 'cunning.dart';
import 'judge.dart';
import 'reverse_plan.dart';

class MixOptions {
  /// The styles the judge keeps at once.
  final List<ReverseParams> styles;

  /// Prior trust in each style (empty = equal).
  final List<double> prior;

  /// Share of the reading "each member plays its own style" (0 = the whole
  /// team plays one style).
  final double memberMix;

  /// Power on the mixed likelihood (as [ReverseParams.scale] in J4).
  final double scale;

  /// J5-4 «مسكتكم» confirmations, all of which must hold:
  /// (b) under every style alone the named players are still the most
  /// likely ones (and each has at least [styleFloor]);
  /// (c) the old J3 model, which does not know the playbook, also puts them
  /// at its top.
  final bool styleCheck, oldModelCheck;
  final double styleFloor;

  const MixOptions({
    required this.styles,
    this.prior = const [],
    this.memberMix = 0,
    this.scale = 1,
    this.styleCheck = false,
    this.oldModelCheck = false,
    this.styleFloor = 0,
  });

  MixOptions copyWith({
    List<ReverseParams>? styles,
    List<double>? prior,
    double? memberMix,
    double? scale,
    bool? styleCheck,
    bool? oldModelCheck,
    double? styleFloor,
  }) => MixOptions(
    styles: styles ?? this.styles,
    prior: prior ?? this.prior,
    memberMix: memberMix ?? this.memberMix,
    scale: scale ?? this.scale,
    styleCheck: styleCheck ?? this.styleCheck,
    oldModelCheck: oldModelCheck ?? this.oldModelCheck,
    styleFloor: styleFloor ?? this.styleFloor,
  );

  @override
  String toString() =>
      'styles=${styles.length} prior=$prior memberMix=$memberMix '
      'scale=$scale styleCheck=$styleCheck oldModelCheck=$oldModelCheck '
      'styleFloor=$styleFloor';
}

double logSumExp(Iterable<double> xs) {
  var top = double.negativeInfinity;
  for (final x in xs) {
    if (x > top) top = x;
  }
  if (!top.isFinite) return top;
  var sum = 0.0;
  for (final x in xs) {
    sum += exp(x - top);
  }
  return top + log(sum);
}

/// Suspicion of every seat (index 1..15) from team log-weights.
List<double> marginals(List<List<int>> teams, List<double> logs) {
  final out = List.filled(16, 0.0);
  if (teams.isEmpty) return out;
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

class StyleMix implements TeamModel {
  final MixOptions o;
  final List<ReversePlanner> parts;
  final List<double> _logPrior;

  /// Suspicion of every seat under each style alone, from the last
  /// [scores] call (for the J5-4 check (b)).
  List<List<double>> componentScores = const [];

  StyleMix(
    this.o,
    CunningParams village, {
    int? clearsThroughDay,
    bool revealRoles = false,
  }) : parts = _parts(o, village, clearsThroughDay, revealRoles),
       _logPrior = _prior(o);

  static List<ReversePlanner> _parts(
    MixOptions o,
    CunningParams village,
    int? clearsThroughDay,
    bool revealRoles,
  ) {
    final notes = <String, Map<int, double>>{};
    return [
      for (final s in o.styles)
        ReversePlanner(
          s,
          village,
          clearsThroughDay: clearsThroughDay,
          revealRoles: revealRoles,
          sharedNotes: notes,
        ),
    ];
  }

  static List<double> _prior(MixOptions o) {
    final k = o.styles.length;
    final raw = o.prior.length == k ? o.prior : List.filled(k, 1.0);
    final total = raw.fold(0.0, (a, b) => a + b);
    return [
      for (final x in raw) x > 0 ? log(x / total) : double.negativeInfinity,
    ];
  }

  Map<int, double> _innocent = const {};

  void _prepare(List<Event> pub) {
    for (final q in parts) {
      q.prepare(pub);
    }
    _innocent = parts.first.innocentPart();
  }

  /// Each style's day log-likelihood ratio per member of [team] (the
  /// member's days as Mafia against the same days as an innocent).
  List<List<double>> _llr(List<int> team) => [
    for (final q in parts)
      [
        for (final m in team)
          q.p.day == 0
              ? 0.0
              : q.p.day * (q.memberPart(team, m) - _innocent[m]!),
      ],
  ];

  /// The mixed log-likelihood of [team] from each style's [night] part
  /// and day [llr], with the two readings of [MixOptions.memberMix].
  double _mix(List<double> night, List<List<double>> llr) {
    final k = parts.length;
    double sum(List<double> xs) => xs.fold(0.0, (a, b) => a + b);
    final whole = logSumExp([
      for (var i = 0; i < k; i++) _logPrior[i] + night[i] + sum(llr[i]),
    ]);
    final rho = o.memberMix;
    if (rho <= 0) return whole;
    var each = logSumExp([for (var i = 0; i < k; i++) _logPrior[i] + night[i]]);
    final members = llr.first.length;
    for (var j = 0; j < members; j++) {
      each += logSumExp([for (var i = 0; i < k; i++) _logPrior[i] + llr[i][j]]);
    }
    if (rho >= 1) return each;
    return logSumExp([log(1 - rho) + whole, log(rho) + each]);
  }

  /// Mixed log-weight of every team, and each style's own log-weight.
  (List<double>, List<List<double>>) teamLogs(
    List<Event> pub,
    List<List<int>> teams,
  ) {
    _prepare(pub);
    final mixed = <double>[];
    final per = [for (final _ in parts) <double>[]];
    for (final team in teams) {
      final det = parts.first.detectivePart(team);
      final night = [
        for (final q in parts)
          q.p.night == 0 ? 0.0 : q.p.night * q.nightPart(team),
      ];
      final llr = _llr(team);
      mixed.add(o.scale * (det + _mix(night, llr)));
      for (var i = 0; i < parts.length; i++) {
        per[i].add(
          o.scale * (det + night[i] + llr[i].fold(0.0, (a, b) => a + b)),
        );
      }
    }
    return (mixed, per);
  }

  @override
  List<double> scores(
    List<Event> pub,
    List<List<int>> teams, {
    List<double>? extraLog,
  }) {
    if (teams.isEmpty) {
      componentScores = [for (final _ in parts) List.filled(16, 0.0)];
      return List.filled(16, 0.0);
    }
    final (mixed, per) = teamLogs(pub, teams);
    if (extraLog != null) {
      for (var i = 0; i < mixed.length; i++) {
        mixed[i] += extraLog[i];
      }
    }
    componentScores = [for (final logs in per) marginals(teams, logs)];
    return marginals(teams, mixed);
  }

  @override
  void load(List<Event> pub) => _prepare(pub);

  /// Informant: the day part only, mixed over the styles.
  @override
  double dayScore(List<int> team) =>
      _mix(List.filled(parts.length, 0.0), _llr(team));

  @override
  (int, int, int) fitCounts(List<int> team) => parts.first.fitCounts(team);
}

/// J5-4 (b): [named] are the [named.length] most suspected living players
/// in [suspicion] (strictly above every other living player), each with at
/// least [floor].
bool topAre(
  List<int> named,
  List<int> living,
  List<double> suspicion, {
  double floor = 0,
}) {
  var low = double.infinity;
  for (final id in named) {
    low = min(low, suspicion[id]);
  }
  if (low < floor) return false;
  for (final id in living) {
    if (!named.contains(id) && suspicion[id] >= low) return false;
  }
  return true;
}
