/// Goal J4 (Ahmed, 9 December): improve the three new judges (Scout,
/// Informant, Codefather) against the cunning Mafia of J3. Blind stays the
/// baseline; the Task 1 judges stay frozen.
///
///   dart run bin/j4_experiments.dart ceiling <set> <count>
///   dart run bin/j4_experiments.dart diag <set> <count>
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../lib/cunning.dart';
import '../lib/hard.dart';
import '../lib/hard_opening.dart';
import '../lib/judge.dart';
import '../lib/match.dart';
import '../lib/medium.dart';
import '../lib/playable_levels.dart';
import '../lib/policy_match.dart';
import '../lib/reverse_plan.dart';
import '../lib/task2.dart';
import '../lib/task2_judges.dart';
import '../lib/judges.dart' show scoutWeights, informantJ2Weights;
import 'j2_experiments.dart' as j2;
import 'j3_experiments.dart' as j3;
import 'task2_experiments.dart' show startSet;

const outDir = '../results/j4';

void writeLines(String name, List<String> lines) => save(name, lines);

void save(String name, List<String> rows) {
  Directory(outDir).createSync(recursive: true);
  File('$outDir/$name').writeAsStringSync('${rows.join('\n')}\n');
}

/// Runs [work] on every core over [seeds] and sums the integer vectors.
Future<List<int>> parallel(
  List<int> seeds,
  int width,
  List<int> Function(List<int> part) work,
) async {
  final cores = Platform.numberOfProcessors;
  final chunk = (seeds.length / cores).ceil();
  final parts = await Future.wait([
    for (var i = 0; i < seeds.length; i += chunk)
      Isolate.run(
        () => work(seeds.sublist(i, (i + chunk).clamp(0, seeds.length))),
      ),
  ]);
  final r = List.filled(width, 0);
  for (final p in parts) {
    for (var i = 0; i < width; i++) {
      r[i] += p[i];
    }
  }
  return r;
}

String pct(int x, int n) => n == 0 ? '' : (100 * x / n).toStringAsFixed(2);
String margin(int x, int n) {
  if (n == 0) return '';
  final p = x / n;
  return (196 * sqrt(p * (1 - p) / n)).toStringAsFixed(2);
}

/// J4-1: what the village wins with no judge, the Blind judge, and a judge
/// whose hint always names a real Mafia member (no announcement).
Future<void> ceiling(String set, int count) async {
  final seeds = startSet(set, count);
  final rows = [
    'case,set,matches,village,village_pct,margin95,avg_rounds,hints',
  ];
  for (final kind in ['none', 'blind', 'perfect']) {
    final r = await parallel(seeds, 4, (part) {
      final o = j3.base(true, j3.mafiaParams());
      final r = List.filled(4, 0);
      for (final s in part) {
        var hints = 0;
        final m = switch (kind) {
          'none' => runPolicyMatch(
            s,
            Policy.simpleBaseline,
            task2: o,
            silentJudge: true,
          ),
          'perfect' => playLevel(
            s,
            PlayableLevel.easy,
            task2: o,
            perfectHint: true,
            onAdvice: (_) => hints++,
          ),
          _ => playLevel(
            s,
            PlayableLevel.dumb,
            task2: o,
            onAdvice: (_) => hints++,
          ),
        };
        r[1]++;
        r[2] += m.round;
        r[3] += hints;
        if (m.outcome == Outcome.village) r[0]++;
      }
      return r;
    });
    rows.add(
      [
        kind,
        set,
        r[1],
        r[0],
        pct(r[0], r[1]),
        margin(r[0], r[1]),
        (r[2] / r[1]).toStringAsFixed(2),
        (r[3] / r[1]).toStringAsFixed(2),
      ].join(','),
    );
    print(rows.last);
  }
  save('ceiling_${set}_$count.csv', rows);
}

/// One public signal: a suspicion score for every living seat at a hint.
typedef Signal =
    Map<int, double> Function(
      List<Event> public,
      int round,
      List<int> living,
      bool hardLevel,
      List<double> voteWeights,
    );

/// Accusations (one per player per day, the last) and free-day votes.
List<(int, int)> namings(List<Event> public) => teamPairs(public);

final Map<String, Signal> signals = {
  'random': (pub, r, living, hard, vw) => {for (final s in living) s: 0},
  'village_notes': (pub, r, living, hard, vw) =>
      Cunning(j3.mafiaParams(), 0).village(pub, r, living),
  'codefather_J3': (pub, r, living, hard, vw) {
    final j = j3.judgeParams();
    final feasible = MediumJudge(15, 3).feasible(pub);
    final raw = hardOpeningScores(
      15,
      feasible,
      pub,
      vw,
      voteScale: j[0],
      noise: j[1],
      publishClearsThroughDay: hard ? 3 : null,
      fakeClearShare: .5,
      pairs: teamPairs(pub),
      pairFactor: j[2],
      mafiaClaimRate: j[3],
      coVotes: teamCoVotes(pub),
      coVoteFactor: j[5],
    );
    return {for (final s in living) s: raw[s]};
  },
  'bots_posterior': (pub, r, living, hard, vw) {
    final p = hardPosterior(15, MediumJudge(15, 3).feasible(pub), pub);
    return {for (final s in living) s: p[s]};
  },
  'made_mafia_claim': (pub, r, living, hard, vw) {
    final out = {for (final s in living) s: 0.0};
    for (final e in pub) {
      if (e.type == 'CLAIM_CHECK' && e.result == 'MAFIA') {
        out.update(e.actor!, (v) => v + 1, ifAbsent: () => 0);
      }
    }
    return out;
  },
  'named_by_claim': (pub, r, living, hard, vw) {
    final out = {for (final s in living) s: 0.0};
    for (final e in pub) {
      if (e.type == 'CLAIM_CHECK' && e.result == 'MAFIA') {
        out.update(e.target!, (v) => v + 1, ifAbsent: () => 0);
      }
    }
    return out;
  },
  'named_by_dead_claimant': (pub, r, living, hard, vw) {
    final dead = Cunning.proven(pub);
    final out = {for (final s in living) s: 0.0};
    for (final e in pub) {
      if (e.type == 'CLAIM_CHECK' &&
          e.result == 'MAFIA' &&
          dead.contains(e.actor)) {
        out.update(e.target!, (v) => v + 1, ifAbsent: () => 0);
      }
    }
    return out;
  },
  'counter_claimant': (pub, r, living, hard, vw) {
    final claimants = <int>{};
    final out = {for (final s in living) s: 0.0};
    for (final e in pub) {
      if (e.type != 'CLAIM_CHECK' || e.result != 'MAFIA') continue;
      if (claimants.contains(e.target)) {
        out.update(e.actor!, (v) => v + 1, ifAbsent: () => 0);
      }
      claimants.add(e.actor!);
    }
    return out;
  },
  'cleared_by_claim': (pub, r, living, hard, vw) {
    final out = {for (final s in living) s: 0.0};
    for (final e in pub) {
      if (e.type == 'CLAIM_CHECK' && e.result == 'NOT_MAFIA') {
        out.update(e.target!, (v) => v - 1, ifAbsent: () => 0);
        out.update(e.actor!, (v) => v - 1, ifAbsent: () => 0);
      }
    }
    return out;
  },
  'few_distinct_namers': (pub, r, living, hard, vw) {
    final namers = {for (final s in living) s: <int>{}};
    for (final (a, t) in namings(pub)) {
      namers[t]?.add(a);
    }
    return {for (final s in living) s: -namers[s]!.length.toDouble()};
  },
  'mutual_silence': (pub, r, living, hard, vw) {
    final named = <(int, int)>{};
    for (final (a, t) in namings(pub)) {
      named.add((a, t));
    }
    return {
      for (final s in living)
        s: living
            .where(
              (q) =>
                  q != s && !named.contains((s, q)) && !named.contains((q, s)),
            )
            .length
            .toDouble(),
    };
  },
  'lonely_accusation': (pub, r, living, hard, vw) {
    final out = {for (final s in living) s: 0.0};
    for (final day in dayAccusations(pub).values) {
      day.forEach((a, t) {
        if (!day.entries.any((o) => o.key != a && o.value == t)) {
          out.update(a, (v) => v + 1, ifAbsent: () => 0);
        }
      });
    }
    return out;
  },
  'off_crowd': (pub, r, living, hard, vw) {
    final out = {for (final s in living) s: 0.0};
    for (final day in dayAccusations(pub).values) {
      final n = <int, int>{};
      for (final t in day.values) {
        n.update(t, (v) => v + 1, ifAbsent: () => 1);
      }
      final counts = n.values.toList()..sort((a, b) => b.compareTo(a));
      final edge = counts[min(2, counts.length - 1)];
      day.forEach((a, t) {
        if (n[t]! < edge) out.update(a, (v) => v + 1, ifAbsent: () => 0);
      });
    }
    return out;
  },
  'silent_with_claimed': (pub, r, living, hard, vw) => silentWith(
    pub,
    living,
    signals['named_by_claim']!(pub, r, living, hard, vw),
  ),
  'silent_with_most_named': (pub, r, living, hard, vw) =>
      silentWith(pub, living, {
        for (final e in signals['few_distinct_namers']!(
          pub,
          r,
          living,
          hard,
          vw,
        ).entries)
          e.key: -e.value,
      }),
  'voted_for_victim': (pub, r, living, hard, vw) {
    final victims = {
      for (final e in pub)
        if (e.type == 'DEATH_ANNOUNCE' && e.target != null) e.target!,
    };
    final out = {for (final s in living) s: 0.0};
    for (final e in pub) {
      if (e.type == 'VOTE' && victims.contains(e.target)) {
        out.update(e.actor!, (v) => v + 1, ifAbsent: () => 0);
      }
    }
    return out;
  },
  'named_by_victim': (pub, r, living, hard, vw) {
    final victims = {
      for (final e in pub)
        if (e.type == 'DEATH_ANNOUNCE' && e.target != null) e.target!,
    };
    final out = {for (final s in living) s: 0.0};
    for (final (a, t) in namings(pub)) {
      if (victims.contains(a)) {
        out.update(t, (v) => v + 1, ifAbsent: () => 0);
      }
    }
    return out;
  },
};

/// +1 for every living player who never named, and was never named by,
/// a top player of [score] (ties: all of them); the top players get 0.
Map<int, double> silentWith(
  List<Event> pub,
  List<int> living,
  Map<int, double> score,
) {
  final best = living.map((s) => score[s]!).reduce(max);
  final top = living.where((s) => score[s]! >= best - 1e-12).toSet();
  final named = namings(pub).toSet();
  return {
    for (final s in living)
      s: top.contains(s)
          ? 0
          : top
                .where(
                  (t) => !named.contains((s, t)) && !named.contains((t, s)),
                )
                .length
                .toDouble(),
  };
}

/// Each day's accusations: the last ACCUSE of every player, by round.
Map<int, Map<int, int>> dayAccusations(List<Event> public) {
  final out = <int, Map<int, int>>{};
  for (final e in public) {
    if (e.type == 'ACCUSE' && e.actor != null && e.target != null) {
      (out[e.round] ??= {})[e.actor!] = e.target!;
    }
  }
  return out;
}

/// J4-1 diagnosis: on every hint day of [level], the share of hints that
/// would name a real Mafia member if this signal alone chose (highest
/// score; ties split evenly, so a flat signal scores like chance).
Future<void> diag(String set, int count, [List<String>? only]) async {
  final seeds = startSet(set, count);
  final names = only ?? signals.keys.toList();
  final rows = [
    'level,signal,hints,expected_correct_x1000,accuracy_pct,first_hint_pct',
  ];
  for (final level in [PlayableLevel.dumb, PlayableLevel.hard]) {
    final width = 2 + 2 * names.length;
    final r = await parallel(seeds, width, (part) {
      final o = level == PlayableLevel.hard
          ? j3.codefather(j3.judgeParams(), j3.mafiaParams())
          : j3.base(true, j3.mafiaParams());
      final r = List.filled(width, 0);
      for (final s in part) {
        playLevel(
          s,
          level,
          task2: o,
          onHintState: (game, living, weights, first) {
            final pub = game.publicEvents.toList();
            final mafia = {
              for (final p in living)
                if (game.roles[p] == Role.mafia) p,
            };
            r[0]++;
            if (first) r[1]++;
            for (var i = 0; i < names.length; i++) {
              final sc = signals[names[i]]!(
                pub,
                game.round,
                living,
                level == PlayableLevel.hard,
                weights,
              );
              final best = living.map((p) => sc[p]!).reduce(max);
              final top = living.where((p) => sc[p]! >= best - 1e-12);
              final hit = (1000 * top.where(mafia.contains).length / top.length)
                  .round();
              r[2 + 2 * i] += hit;
              if (first) r[3 + 2 * i] += hit;
            }
          },
        );
      }
      return r;
    });
    for (var i = 0; i < names.length; i++) {
      rows.add(
        [
          level.name,
          names[i],
          r[0],
          r[2 + 2 * i],
          (r[2 + 2 * i] / r[0] / 10).toStringAsFixed(2),
          (r[3 + 2 * i] / r[1] / 10).toStringAsFixed(2),
        ].join(','),
      );
      print(rows.last);
    }
  }
  save(
    only == null
        ? 'diag_${set}_$count.csv'
        : 'diag_${set}_${count}_${only.join('+')}.csv',
    rows,
  );
}

/// [village wins, matches, hints, correct, first hints, correct,
/// announcements, fully right] of [level] with options [o].
List<int> playStats(List<int> seeds, PlayableLevel level, Task2Options o) {
  final r = List.filled(8, 0);
  for (final s in seeds) {
    final m = playLevel(
      s,
      level,
      task2: o,
      onAdviceDetail: (first, ok) {
        r[2]++;
        if (ok) r[3]++;
        if (first) {
          r[4]++;
          if (ok) r[5]++;
        }
      },
      onAnnouncement: (ok) {
        r[6]++;
        if (ok) r[7]++;
      },
    );
    r[1]++;
    if (m.outcome == Outcome.village) r[0]++;
  }
  return r;
}

const statsHeader =
    'case,set,matches,village,village_pct,margin95,hint_pct,first_hint_pct,'
    'announcements,announce_right_pct,seconds';

Future<String> statsRow(
  String name,
  String set,
  List<int> seeds,
  PlayableLevel level,
  Task2Options Function() make,
) async {
  final w = Stopwatch()..start();
  final r = await parallel(seeds, 8, (part) => playStats(part, level, make()));
  return [
    name,
    set,
    r[1],
    r[0],
    pct(r[0], r[1]),
    margin(r[0], r[1]),
    pct(r[3], r[2]),
    pct(r[5], r[4]),
    r[6],
    pct(r[7], r[6]),
    w.elapsed.inSeconds,
  ].join(',');
}

/// The current Mafia and village (J4 arms race, else J3).
CunningParams mafiaNow() {
  final m = j3.readBest('../j4/hill_mafia_best.txt');
  var p = j3.mafiaParams();
  if (m.isNotEmpty) {
    p = p.withMafia([for (final n in CunningParams.names) m[n]!]);
  }
  return p;
}

/// Codefather J4: the J3 Codefather with reverse planning [r].
Task2Options codefatherJ4(ReverseParams r, {double speech = 0}) => j3
    .codefather(j3.judgeParams(), mafiaNow())
    .copyWith(reverse: r, reverseSpeech: speech, assumedFakeClears: 0);

/// J4-2 pieces on [set]: Codefather J3, the quick fix, reverse planning.
Future<void> pieces(String set, int count, List<String> only) async {
  final seeds = startSet(set, count);
  final cp = mafiaNow();
  final knowing = ReverseParams.knowing(cp);
  final cases = <String, Task2Options Function()>{
    'codefather_J3': () => j3.codefather(j3.judgeParams(), cp),
    'J3_fix_clears': () =>
        j3.codefather(j3.judgeParams(), cp).copyWith(assumedFakeClears: 0),
    'J4_guess_all': () => codefatherJ4(const ReverseParams()),
    'J4_know_all': () => codefatherJ4(knowing),
    'J4_know_night': () => codefatherJ4(knowing.copyWith(day: 0)),
    'J4_know_day': () => codefatherJ4(knowing.copyWith(night: 0)),
    'J4_know_detective_only': () =>
        codefatherJ4(knowing.copyWith(night: 0, day: 0)),
    'J4_know_all_plus_speech': () => codefatherJ4(knowing, speech: 1),
  };
  final rows = [statsHeader];
  for (final c in cases.entries) {
    if (only.isNotEmpty && !only.contains(c.key)) continue;
    rows.add(await statsRow(c.key, set, seeds, PlayableLevel.hard, c.value));
    print(rows.last);
  }
  save('pieces_${set}_$count.csv', rows);
}

/// Log-likelihood (x1000, rounded) of the Mafia's public moves (night
/// kills, day moves) of [seeds] under the guesses [v] (threat, nightTemp,
/// dayTemp, claimCost, busRate, focusRate), with the real team known after
/// each match. Half of the matches in the Blind level, half in the Hard
/// level (the Detective publishes clears there).
List<int> styleLogLik(List<int> seeds, List<double> v) {
  final cp = mafiaNow();
  final guess = ReverseParams(
    threat: v[0],
    nightTemp: v[1],
    dayTemp: v[2],
    claimCost: v[3],
    busRate: v[4],
    focusRate: v[5],
    stray: 0,
  );
  var night = 0.0, day = 0.0;
  for (var i = 0; i < seeds.length; i++) {
    final hard = i.isOdd;
    final level = hard ? PlayableLevel.hard : PlayableLevel.dumb;
    final o = hard ? j3.codefather(j3.judgeParams(), cp) : j3.base(true, cp);
    final m = playLevel(seeds[i], level, task2: o);
    final team = [
      for (final s in m.roles.keys)
        if (m.roles[s] == Role.mafia) s,
    ];
    final planner = ReversePlanner(
      guess,
      cp,
      clearsThroughDay: hard ? 3 : null,
    );
    for (final (kind, _, _, pr) in planner.explain(
      m.publicEvents.toList(),
      team,
    )) {
      if (kind == 'night') night += log(pr + 1e-4);
      if (kind == 'mafia') day += log(pr + 1e-4);
    }
  }
  return [(night * 1000).round(), (day * 1000).round()];
}

/// J4-2: the judge learns the Mafia's style (its guesses of their
/// settings) by maximum likelihood on training matches, where the roles
/// are seen after each match. Coordinate search, coarse then fine steps.
Future<void> fit(String set, int count) async {
  final seeds = startSet(set, count);
  const names = [
    'threat',
    'nightTemp',
    'dayTemp',
    'claimCost',
    'busRate',
    'focusRate',
  ];
  var v = <double>[...const ReverseParams().values.take(6)];
  Future<List<int>> ll(List<double> x) =>
      parallel(seeds, 2, (part) => styleLogLik(part, x));
  var cur = await ll(v);
  // Night guesses (0, 1) only move the night part, day guesses the day part.
  double score(List<int> r, int i) => (i < 2 ? r[0] : r[1]) / 1000;
  final rows = ['step,param,value,night_ll,day_ll'];
  rows.add('0,start,,${cur[0] / 1000},${cur[1] / 1000}');
  print(rows.last);
  var step = 0;
  for (final fine in [false, true]) {
    var improved = true;
    while (improved) {
      improved = false;
      for (var i = 0; i < 6; i++) {
        final moves = i >= 4
            ? [
                for (final d in fine ? [.02, -.02] : [.1, -.1]) v[i] + d,
              ]
            : [
                for (final f in fine ? [1.25, .8] : [2.0, .5]) v[i] * f,
              ];
        for (final x in moves) {
          if (x < 0 || (i >= 4 && x > 1)) continue;
          final cand = [...v]..[i] = double.parse(x.toStringAsFixed(4));
          final r = await ll(cand);
          if (score(r, i) > score(cur, i) + .5) {
            v = cand;
            cur = r;
            improved = true;
            rows.add(
              '${++step},${names[i]},${v[i]},${cur[0] / 1000},${cur[1] / 1000}',
            );
            print(rows.last);
          }
        }
      }
    }
  }
  save('fit_style_${set}_$count.csv', rows);
  writeLines('fit_style_best.txt', [
    for (var i = 0; i < 6; i++) '${names[i]}=${v[i]}',
  ]);
  print('real Mafia: ${mafiaNow().values}');
}

/// Steepest Hill Climbing (as in J3): [score] is maximised, a move must
/// gain [minGain]. Writes the path and the best vector to results/j4.
Future<List<double>> climb(
  String name,
  List<String> names,
  List<double> start,
  List<double> Function(int i, double v) moves,
  Future<double> Function(List<double>) score,
  double minGain,
  String set,
  int count, {
  int maxSteps = 12,
}) async {
  var v = [...start];
  var best = await score(v);
  final rows = [
    'step,move,score,${names.join(',')}',
    '0,start,$best,${v.join(',')}',
  ];
  print(rows.last);
  for (var step = 1; step <= maxSteps; step++) {
    String? bestMove;
    List<double>? bestV;
    var bestScore = best;
    for (var i = 0; i < v.length; i++) {
      for (final x in moves(i, v[i])) {
        final cand = [...v]..[i] = x;
        final s = await score(cand);
        print('  try ${names[i]}=$x: $s');
        if (s > bestScore) {
          bestScore = s;
          bestMove = '${names[i]}=$x';
          bestV = cand;
        }
      }
    }
    if (bestV == null || bestScore - best < minGain) {
      rows.add('$step,no neighbour gains $minGain: stop,$best,${v.join(',')}');
      print(rows.last);
      break;
    }
    v = bestV;
    best = bestScore;
    rows.add('$step,$bestMove,$best,${v.join(',')}');
    print(rows.last);
  }
  save('hill_${name}_${set}_$count.csv', rows);
  save('hill_${name}_best.txt', [
    for (var i = 0; i < v.length; i++) '${names[i]}=${v[i]}',
  ]);
  return v;
}

List<double> mult(double v, {double lo = 0, double hi = double.infinity}) => [
  for (final f in [2.0, .5])
    if (v * f >= lo && v * f <= hi)
      double.parse((v * f).toStringAsPrecision(4)),
];

List<double> step(double v, double d, {double lo = 0, double hi = 1}) => [
  for (final x in [v + d, v - d])
    if (x >= lo - 1e-9 && x <= hi + 1e-9)
      double.parse(x.clamp(lo, hi).toStringAsFixed(3)),
];

/// Village win share (%) of [level] with options [make] on [seeds].
Future<double> winPct(
  List<int> seeds,
  PlayableLevel level,
  Task2Options Function() make,
) async {
  final r = await parallel(seeds, 8, (part) => playStats(part, level, make()));
  return 100 * r[0] / r[1];
}

const scoutNames = [...Easy2Judge.names, 'mutualSilence', 'namers'];

/// Scout or Informant with weights [w] in its own level (J3 bots, smart
/// Mafia unless [smartMafia] is false).
Task2Options weak(JudgeAlgo a, List<double> w, {bool smartMafia = true}) => j3
    .alt(smartMafia, a, w, mafiaNow())
    .copyWith(
      // Informant's planner uses the style learned on T3 (scale 1).
      reverse: a == JudgeAlgo.medium2 && w.length > 9
          ? ReverseParams.fromValues([...styleNow(), .05, 1, .0015, 1, 1])
          : null,
    );

List<double> bestOr(String name, List<String> names, List<double> fallback) {
  final b = j3.readBest('../j4/$name');
  if (b.isEmpty) return fallback;
  // A weight added later than the file defaults to the fallback's value.
  return [
    for (var i = 0; i < names.length; i++)
      b[names[i]] ?? (i < fallback.length ? fallback[i] : 0),
  ];
}

List<double> scoutJ4() =>
    bestOr('hill_scoutJ4_best.txt', scoutNames, [...scoutWeights, 0, 0]);

List<double> informantJ4() => bestOr(
  'hill_informantJ4_best.txt',
  Medium2Judge.names,
  [...informantJ2Weights, 0, 0, 0, 0, 0],
);

/// Tunes Scout or Informant toward [target] (% village wins), J3-style.
Future<void> hillWeak(String who, String set, int count, double target) async {
  final seeds = startSet(set, count);
  final scout = who == 'scout';
  final level = scout ? PlayableLevel.easy : PlayableLevel.medium;
  final algo = scout ? JudgeAlgo.easy2 : JudgeAlgo.medium2;
  await coordClimb(
    '${who}J4',
    scout ? scoutNames : Medium2Judge.names,
    scout ? scoutJ4() : informantJ4(),
    (i, v) => [
      for (final d in const [.5, 1.0, 4.0]) ...[v + d, v - d],
    ],
    (x) async =>
        -(await winPct(seeds, level, () => weak(algo, x)) - target).abs(),
    .3,
    set,
    count,
  );
}

const styleNames = [
  'threat',
  'nightTemp',
  'dayTemp',
  'claimCost',
  'busRate',
  'focusRate',
];
const cfNames = ['stray', 'scale', 'noise', 'speech'];

/// The judge's guesses of the Mafia's style (J4-2 fit), else the
/// playbook's defaults.
List<double> styleNow() => bestOr(
  'fit_style_best.txt',
  styleNames,
  const ReverseParams().values.take(6).toList(),
);

/// Codefather J4's own settings [stray, scale, noise, speech weight].
List<double> cfNow() =>
    bestOr('hill_codefatherJ4_best.txt', cfNames, const [.05, 1, .0015, 0]);

ReverseParams cfParams(List<double> style, List<double> t) =>
    ReverseParams.fromValues([...style, t[0], t[1], t[2], 1, 1]);

/// Codefather J4 as tuned so far.
Task2Options codefatherJ4Now({bool smartMafia = true}) {
  final t = cfNow();
  return j3
      .codefather(j3.judgeParams(), mafiaNow(), smartMafia: smartMafia)
      .copyWith(
        reverse: cfParams(styleNow(), t),
        reverseSpeech: t[3],
        assumedFakeClears: 0,
      );
}

Future<void> hillCodefather(String set, int count) async {
  final seeds = startSet(set, count);
  final style = styleNow();
  await climb(
    'codefatherJ4',
    cfNames,
    cfNow(),
    (i, v) => switch (i) {
      0 => mult(v, lo: .0005, hi: .5),
      3 => step(v, .5, lo: 0, hi: 2),
      _ => mult(v),
    },
    (x) => winPct(
      seeds,
      PlayableLevel.hard,
      () => j3
          .codefather(j3.judgeParams(), mafiaNow())
          .copyWith(
            reverse: cfParams(style, x),
            reverseSpeech: x[3],
            assumedFakeClears: 0,
          ),
    ),
    .3,
    set,
    count,
  );
}

/// J4-5 cases: the seven judges, the J3 versions of the three new ones as
/// "before" rows, all on the same starts.
Map<String, (PlayableLevel, Task2Options Function())> finalCases(
  bool smartMafia,
) => {
  'blind': (PlayableLevel.dumb, () => j3.base(smartMafia, mafiaNow())),
  'rookie': (PlayableLevel.easy, () => j3.base(smartMafia, mafiaNow())),
  'mentor': (PlayableLevel.medium, () => j3.base(smartMafia, mafiaNow())),
  'boss': (PlayableLevel.hard, () => j3.base(smartMafia, mafiaNow())),
  'scout_J3': (
    PlayableLevel.easy,
    () => weak(JudgeAlgo.easy2, scoutWeights, smartMafia: smartMafia),
  ),
  'informant_J3': (
    PlayableLevel.medium,
    () => weak(JudgeAlgo.medium2, informantJ2Weights, smartMafia: smartMafia),
  ),
  'codefather_J3': (
    PlayableLevel.hard,
    () => j3.codefather(j3.judgeParams(), mafiaNow(), smartMafia: smartMafia),
  ),
  'scout_J4': (
    PlayableLevel.easy,
    () => weak(JudgeAlgo.easy2, scoutJ4(), smartMafia: smartMafia),
  ),
  'informant_J4': (
    PlayableLevel.medium,
    () => weak(JudgeAlgo.medium2, informantJ4(), smartMafia: smartMafia),
  ),
  'codefather_J4': (
    PlayableLevel.hard,
    () => codefatherJ4Now(smartMafia: smartMafia),
  ),
};

/// Robustness: a Mafia that does not plan (the J2 bots), against
/// Codefather J2 (tuned for them) and Codefather J4 (tuned for J3).
Map<String, (PlayableLevel, Task2Options Function())> robustCases() => {
  'codefather_J2_on_J2_bots': (
    PlayableLevel.hard,
    () => j2.codefather(j2.j2Tuned()),
  ),
  'codefather_J4_on_J2_bots': (
    PlayableLevel.hard,
    () {
      final t = cfNow();
      return j2
          .codefather(j2.j2Tuned())
          .copyWith(
            reverse: cfParams(styleNow(), t),
            reverseSpeech: t[3],
            assumedFakeClears: 0,
          );
    },
  ),
};

Future<void> finalTable(String set, int count, List<String> only) async {
  final seeds = startSet(set, count);
  final rows = ['mafia,$statsHeader'];
  Future<void> add(
    String mafia,
    String name,
    PlayableLevel l,
    Task2Options Function() o,
  ) async {
    if (only.isNotEmpty && !only.contains(name)) return;
    rows.add('$mafia,${await statsRow(name, set, seeds, l, o)}');
    print(rows.last);
    save('final_${set}_$count.csv', rows);
  }

  for (final smart in [true, false]) {
    for (final c in finalCases(smart).entries) {
      await add(smart ? 'S100' : 'R', c.key, c.value.$1, c.value.$2);
    }
  }
  for (final c in robustCases().entries) {
    await add('S100_J2bots', c.key, c.value.$1, c.value.$2);
  }
}

/// «مسكتكم» under the room rules with Codefather J4: how often, wrong
/// accusations, jailed, village wins (as J3's table).
Future<void> gotcha(String set, int count, List<double> thresholds) async {
  final seeds = startSet(set, count);
  final rows = [
    'threshold,matches,village_pct,gotcha_pct,wrong_matches,accused,'
        'jailed,jailed_mafia',
  ];
  for (final th in thresholds) {
    final r = await parallel(seeds, 7, (part) {
      final o = codefatherJ4Now().copyWith(
        newRules: NewRules(gotchaThreshold: th),
      );
      final r = List.filled(7, 0);
      for (final s in part) {
        final m = playLevel(
          s,
          PlayableLevel.hard,
          task2: o,
          onGotcha: (round, accused, mafia) {
            r[2]++;
            if (mafia.any((x) => !x)) r[3]++;
          },
          onPrison: (accused, jailed, jailedMafia) {
            r[4] += accused;
            r[5] += jailed;
            r[6] += jailedMafia;
          },
        );
        r[0]++;
        if (m.outcome == Outcome.village) r[1]++;
      }
      return r;
    });
    rows.add(
      [
        th,
        r[0],
        pct(r[1], r[0]),
        pct(r[2], r[0]),
        r[3],
        r[4],
        r[5],
        r[6],
      ].join(','),
    );
    print(rows.last);
    save('gotcha_${set}_$count.csv', rows);
  }
}

/// Check after J4 (Ahmed, 10 December): the two judges of the game under
/// the room rules against Mafia they never trained on. Codefather J4 at
/// the app's 99.99%; Informant J4 hints only. [matches, village wins,
/// «مسكتكم» matches, wrong matches, accused, jailed, jailed Mafia].
Map<String, (Task2Options Function(), Task2Options Function())> checkCases() {
  const room = NewRules(gotchaThreshold: .9999);
  final t = cfNow();
  final cfReverse = cfParams(styleNow(), t);
  final infReverse = ReverseParams.fromValues([
    ...styleNow(),
    .05,
    1,
    .0015,
    1,
    1,
  ]);
  CunningParams fromFile(String f) {
    final m = j3.readBest('../j4/$f');
    return j3.mafiaParams().withMafia([
      for (final n in CunningParams.names) m[n]!,
    ]);
  }

  (Task2Options Function(), Task2Options Function()) cunning(
    CunningParams Function() cp, {
    bool smart = true,
  }) => (
    () => j3
        .codefather(j3.judgeParams(), cp(), smartMafia: smart)
        .copyWith(
          reverse: cfReverse,
          reverseSpeech: t[3],
          assumedFakeClears: 0,
          newRules: room,
        ),
    () => j3
        .alt(smart, JudgeAlgo.medium2, informantJ4(), cp())
        .copyWith(reverse: infReverse, newRules: room),
  );

  final j3m = mafiaNow;
  return {
    'cunning_trained': cunning(j3m),
    'cunning_no_sacrifice': cunning(() => fromFile('hill_mafia_r1_best.txt')),
    'cunning_noisy_x10': cunning(() {
      final v = j3m().values;
      return j3m().withMafia([v[0], v[1] * 10, v[2] * 10, v[3], v[4], v[5]]);
    }),
    'cunning_sells_mate_20': cunning(() => j3m().withSell(.2)),
    'cunning_sells_mate_50': cunning(() => j3m().withSell(.5)),
    'normal_votes': cunning(j3m, smart: false),
    'j2_bots_no_plan': (
      () => j2
          .codefather(j2.j2Tuned())
          .copyWith(
            reverse: cfReverse,
            reverseSpeech: t[3],
            assumedFakeClears: 0,
            newRules: room,
          ),
      () => j2
          .alt(true, JudgeAlgo.medium2, informantJ4())
          .copyWith(reverse: infReverse, newRules: room),
    ),
  };
}

Future<void> check(String set, int count, List<String> only) async {
  final seeds = startSet(set, count);
  final rows = [
    'mafia,judge,matches,village_pct,gotcha_pct,wrong_matches,accused,'
        'jailed,jailed_innocent,tactics',
  ];
  for (final c in checkCases().entries) {
    if (only.isNotEmpty && !only.contains(c.key)) continue;
    for (final (judge, level, make) in [
      ('codefather_J4', PlayableLevel.hard, c.value.$1),
      ('informant_J4', PlayableLevel.medium, c.value.$2),
    ]) {
      final r = await parallel(seeds, 9, (part) {
        final o = make();
        final r = List.filled(9, 0);
        for (final s in part) {
          final m = playLevel(
            s,
            level,
            task2: o,
            onGotcha: (round, accused, mafia) {
              r[2]++;
              if (mafia.any((x) => !x)) r[3]++;
            },
            onPrison: (accused, jailed, jailedMafia) {
              r[4] += accused;
              r[5] += jailed;
              r[6] += jailedMafia;
            },
            onTactics: (t) {
              r[7] += t['sell'] ?? 0;
              r[8] += t['bus'] ?? 0;
            },
          );
          r[0]++;
          if (m.outcome == Outcome.village) r[1]++;
        }
        return r;
      });
      rows.add(
        [
          c.key,
          judge,
          r[0],
          pct(r[1], r[0]),
          pct(r[2], r[0]),
          r[3],
          r[4],
          r[5],
          r[5] - r[6],
          'sell=${r[7]} bus=${r[8]}',
        ].join(','),
      );
      print(rows.last);
      save('check_${set}_$count.csv', rows);
    }
  }
}

/// J4-4: the Mafia climb against Codefather J4 (minimise village wins);
/// the judge keeps its learned style (it does not see the change).
/// Writes hill_mafia_<round>_best.txt; it becomes the current Mafia only
/// when copied to hill_mafia_best.txt (so runs in parallel stay on one
/// Mafia).
Future<void> hillMafia(String set, int count, String round) async {
  final seeds = startSet(set, count);
  final cp0 = mafiaNow();
  await climb(
    'mafia_$round',
    CunningParams.names,
    cp0.values,
    (i, v) => i >= 4 ? step(v, .2) : mult(v),
    (x) async => -await winPct(
      seeds,
      PlayableLevel.hard,
      () => codefatherJ4Now().copyWith(cunning: cp0.withMafia(x)),
    ),
    .3,
    set,
    count,
  );
}

/// The guard of J4-4: Blind with the current Mafia.
/// [mafiaFile] (in results/j4) measures a Mafia before it is adopted.
Future<void> blind(String set, int count, [String? mafiaFile]) async {
  final seeds = startSet(set, count);
  CunningParams mafia() {
    if (mafiaFile == null) return mafiaNow();
    final m = j3.readBest('../j4/$mafiaFile');
    return j3.mafiaParams().withMafia([
      for (final n in CunningParams.names) m[n]!,
    ]);
  }

  final w = await winPct(
    seeds,
    PlayableLevel.dumb,
    () => j3.base(true, mafia()),
  );
  final line = 'blind,$set,$count,${w.toStringAsFixed(2)},${mafia().values}';
  print(line);
  final f = File('$outDir/blind_guard.csv');
  if (!f.existsSync())
    f.writeAsStringSync('case,set,matches,village_pct,mafia\n');
  f.writeAsStringSync('$line\n', mode: FileMode.append);
}

/// Codefather J4 at other scales (finer than the climb's x2 moves), with
/// the full statistics.
Future<void> scales(String set, int count, List<double> list) async {
  final seeds = startSet(set, count);
  final rows = [statsHeader];
  for (final sc in list) {
    final t = [...cfNow()]..[1] = sc;
    rows.add(
      await statsRow(
        'codefather_J4_scale$sc',
        set,
        seeds,
        PlayableLevel.hard,
        () => j3
            .codefather(j3.judgeParams(), mafiaNow())
            .copyWith(
              reverse: cfParams(styleNow(), t),
              reverseSpeech: t[3],
              assumedFakeClears: 0,
            ),
      ),
    );
    print(rows.last);
  }
  save('scales_${set}_$count.csv', rows);
}

/// Codefather J4 at other announcement thresholds (2 = never announces:
/// the best a hint-only judge could do with the same model).
Future<void> thresholds(String set, int count, List<double> list) async {
  final seeds = startSet(set, count);
  final rows = [statsHeader];
  for (final th in list) {
    final j = [...j3.judgeParams()]..[4] = th;
    final t = cfNow();
    rows.add(
      await statsRow(
        'codefather_J4_threshold$th',
        set,
        seeds,
        PlayableLevel.hard,
        () => j3
            .codefather(j, mafiaNow())
            .copyWith(
              reverse: cfParams(styleNow(), t),
              reverseSpeech: t[3],
              assumedFakeClears: 0,
            ),
      ),
    );
    print(rows.last);
  }
  save('thresholds_${set}_$count.csv', rows);
}

/// Coordinate climbing: weight by weight, take the best move of that
/// weight at once if it gains [minGain]; sweep until a sweep changes
/// nothing (faster than [climb] when there are many weights).
Future<List<double>> coordClimb(
  String name,
  List<String> names,
  List<double> start,
  List<double> Function(int i, double v) moves,
  Future<double> Function(List<double>) score,
  double minGain,
  String set,
  int count, {
  int maxSweeps = 6,
}) async {
  var v = [...start];
  var best = await score(v);
  final rows = [
    'sweep,move,score,${names.join(',')}',
    '0,start,$best,${v.join(',')}',
  ];
  print(rows.last);
  for (var sweep = 1; sweep <= maxSweeps; sweep++) {
    var changed = false;
    for (var i = 0; i < v.length; i++) {
      List<double>? bestV;
      var bestScore = best;
      for (final x in moves(i, v[i])) {
        final cand = [...v]..[i] = x;
        final sc = await score(cand);
        print('  try ${names[i]}=$x: $sc');
        if (sc > bestScore) {
          bestScore = sc;
          bestV = cand;
        }
      }
      if (bestV != null && bestScore - best >= minGain) {
        v = bestV;
        best = bestScore;
        changed = true;
        rows.add('$sweep,${names[i]}=${v[i]},$best,${v.join(',')}');
        print(rows.last);
        save('hill_${name}_${set}_$count.csv', rows);
        save('hill_${name}_best.txt', [
          for (var k = 0; k < v.length; k++) '${names[k]}=${v[k]}',
        ]);
      }
    }
    if (!changed) break;
  }
  rows.add('end,,$best,${v.join(',')}');
  save('hill_${name}_${set}_$count.csv', rows);
  save('hill_${name}_best.txt', [
    for (var k = 0; k < v.length; k++) '${names[k]}=${v[k]}',
  ]);
  return v;
}

/// Informant with its tuned weights plus the playbook day score at each
/// weight in [list].
Future<void> playbookProbe(String set, int count, List<double> list) async {
  final seeds = startSet(set, count);
  final rows = [statsHeader];
  for (final x in list) {
    final w = [...informantJ4()];
    while (w.length < 13) {
      w.add(0);
    }
    w[12] = x;
    rows.add(
      await statsRow(
        'informant_playbookDay$x',
        set,
        seeds,
        PlayableLevel.medium,
        () => weak(JudgeAlgo.medium2, w),
      ),
    );
    print(rows.last);
  }
  save('playbook_informant_${set}_$count.csv', rows);
}

Future<void> main(List<String> args) async {
  if (args.length < 3) {
    stderr.writeln('usage: ceiling|diag <set> <count>');
    exit(64);
  }
  final set = args[1], count = int.parse(args[2]);
  switch (args[0]) {
    case 'ceiling':
      return ceiling(set, count);
    case 'diag':
      return diag(set, count, args.length > 3 ? args[3].split(',') : null);
    case 'hill-scout' || 'hill-informant':
      return hillWeak(args[0].substring(5), set, count, double.parse(args[3]));
    case 'hill-codefather':
      return hillCodefather(set, count);
    case 'final':
      return finalTable(set, count, args.skip(3).toList());
    case 'check':
      return check(set, count, args.skip(3).toList());
    case 'gotcha':
      return gotcha(set, count, [
        for (final x in args[3].split(',')) double.parse(x),
      ]);
    case 'hill-mafia':
      return hillMafia(set, count, args[3]);
    case 'blind':
      return blind(set, count, args.length > 3 ? args[3] : null);
    case 'scales':
      return scales(set, count, [
        for (final x in args[3].split(',')) double.parse(x),
      ]);
    case 'thresholds':
      return thresholds(set, count, [
        for (final x in args[3].split(',')) double.parse(x),
      ]);
    case 'playbook':
      return playbookProbe(set, count, [
        for (final x in args[3].split(',')) double.parse(x),
      ]);
    case 'fit':
      return fit(set, count);
    case 'pieces':
      return pieces(set, count, args.skip(3).toList());
  }
}
