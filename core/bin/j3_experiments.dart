/// Goal J3: a cunning Mafia and a doubting village (lib/cunning.dart),
/// then every judge measured again. New sets: T3 (tuning), F3 (final).
///
///   dart run bin/j3_experiments.dart look <set> <count>
///   dart run bin/j3_experiments.dart hill-mafia <set> <count>
///   dart run bin/j3_experiments.dart hill-judge <set> <count>
///   dart run bin/j3_experiments.dart hill-informant <set> <count> <target>
///   dart run bin/j3_experiments.dart gotcha <set> <count> <t1,t2,...>
///   dart run bin/j3_experiments.dart final <set> <count>
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../lib/cunning.dart';
import '../lib/judges.dart';
import '../lib/match.dart' show Outcome;
import '../lib/playable_levels.dart';
import '../lib/task2.dart';
import '../lib/task2_judges.dart' show Medium2Judge;
import 'j1_experiments.dart' show j1Options, j1Tuned;
import 'task2_experiments.dart' show startSet;

const outDir = '../results/j3';

Map<String, double> readBest(String name) {
  final f = File('$outDir/$name');
  final out = <String, double>{};
  if (!f.existsSync()) return out;
  for (final line in f.readAsLinesSync()) {
    final parts = line.split('=');
    if (parts.length == 2) out[parts[0]] = double.parse(parts[1]);
  }
  return out;
}

void writeBest(String name, List<String> names, List<double> v) {
  Directory(outDir).createSync(recursive: true);
  File('$outDir/$name').writeAsStringSync(
    '${[for (var i = 0; i < v.length; i++) '${names[i]}=${v[i]}'].join('\n')}\n',
  );
}

/// The current Mafia and village play (each side's last climb).
CunningParams mafiaParams() {
  var p = const CunningParams();
  final m = readBest('hill_mafia_best.txt');
  if (m.isNotEmpty)
    p = p.withMafia([for (final n in CunningParams.names) m[n]!]);
  final v = readBest('hill_village_best.txt');
  if (v.isNotEmpty) {
    p = p.withVillage([for (final n in CunningParams.villageNames) v[n]!]);
  }
  return p;
}

/// Codefather settings [openingVoteScale, openingNoise, teammatePair,
/// mafiaClaimRate, threshold]; J2's until the judge is tuned in J3.
List<double> judgeParams() {
  final b = readBest('hill_codefatherJ3_best.txt');
  if (b.isEmpty) return [j1Tuned[0], j1Tuned[1], .1, .2, j1Tuned[2], 1];
  return [
    b['openingVoteScale']!,
    b['openingNoise']!,
    b['teammatePair']!,
    b['mafiaClaimRate']!,
    b['threshold']!,
    b['coVoteFactor'] ?? 1,
  ];
}

Task2Options base(bool smartMafia, CunningParams cp) =>
    (smartMafia ? Task2Options.reviewerSmart : const Task2Options()).copyWith(
      smartVotes: true,
      cunning: cp,
    );

Task2Options codefather(
  List<double> v,
  CunningParams cp, {
  bool smartMafia = true,
}) {
  final o = j1Options([v[0], v[1], v[4]], smart: smartMafia);
  return o.copyWith(
    smartVotes: true,
    cunning: cp,
    judge: o.judge
        .withTeammatePair(v[2])
        .withClaimRate(v[3])
        .withCoVote(v.length > 5 ? v[5] : 1),
  );
}

Task2Options alt(
  bool smartMafia,
  JudgeAlgo a,
  List<double> w,
  CunningParams cp,
) => Task2Options(
  mafiaFollowInnocent: smartMafia ? 1 : 0,
  teammateAdvice: smartMafia ? TeammateAdvice.sacrifice : TeammateAdvice.random,
  judgeAlgo: a,
  judgeWeights: w,
  smartVotes: true,
  cunning: cp,
);

List<double> informantWeights3() {
  final b = readBest('hill_informantJ3_best.txt');
  if (b.isEmpty) return informantJ2Weights;
  return [for (final n in Medium2Judge.names) b[n]!];
}

/// [village wins, matches, hints, correct, announcements, correct] and
/// tactic counts.
(List<int>, Map<String, int>) playCase(
  List<int> seeds,
  PlayableLevel level,
  Task2Options o,
) {
  final r = List.filled(6, 0);
  final tactics = <String, int>{};
  for (final seed in seeds) {
    final m = playLevel(
      seed,
      level,
      task2: o,
      onAdvice: (ok) {
        r[2]++;
        if (ok) r[3]++;
      },
      onAnnouncement: (ok) {
        r[4]++;
        if (ok) r[5]++;
      },
      onTactics: (t) => t.forEach(
        (k, v) => tactics.update(k, (n) => n + v, ifAbsent: () => v),
      ),
    );
    r[1]++;
    if (m.outcome == Outcome.village) r[0]++;
  }
  return (r, tactics);
}

Future<(List<int>, Map<String, int>)> run(
  List<int> seeds,
  PlayableLevel level,
  Task2Options o,
) async {
  final cores = Platform.numberOfProcessors;
  final chunk = (seeds.length / cores).ceil();
  final parts = await Future.wait([
    for (var i = 0; i < seeds.length; i += chunk)
      Isolate.run(
        () => playCase(
          seeds.sublist(i, (i + chunk).clamp(0, seeds.length)),
          level,
          o,
        ),
      ),
  ]);
  final r = List.filled(6, 0);
  final t = <String, int>{};
  for (final (p, tactics) in parts) {
    for (var i = 0; i < 6; i++) {
      r[i] += p[i];
    }
    tactics.forEach((k, v) => t.update(k, (n) => n + v, ifAbsent: () => v));
  }
  return (r, t);
}

String row(String name, String mafia, String set, List<int> r) {
  final pct = r[0] / r[1];
  final margin = 196 * sqrt(pct * (1 - pct) / r[1]);
  return [
    name,
    mafia,
    set,
    r[1],
    r[0],
    (100 * pct).toStringAsFixed(2),
    margin.toStringAsFixed(2),
    r[2],
    r[3],
    r[2] == 0 ? '' : (100 * r[3] / r[2]).toStringAsFixed(2),
    r[4],
    r[5],
  ].join(',');
}

const header =
    'case,mafia,set,matches,village,village_pct,margin95,hints,hint_correct,'
    'accuracy_pct,announcements,announce_correct';

Map<String, (PlayableLevel, Task2Options)> cases(bool smartMafia) {
  final cp = mafiaParams();
  final j = judgeParams();
  return {
    'blind': (PlayableLevel.dumb, base(smartMafia, cp)),
    'rookie': (PlayableLevel.easy, base(smartMafia, cp)),
    'mentor': (PlayableLevel.medium, base(smartMafia, cp)),
    'boss': (PlayableLevel.hard, base(smartMafia, cp)),
    'scout': (
      PlayableLevel.easy,
      alt(smartMafia, JudgeAlgo.easy2, scoutWeights, cp),
    ),
    'informant_J2': (
      PlayableLevel.medium,
      alt(smartMafia, JudgeAlgo.medium2, informantJ2Weights, cp),
    ),
    'codefather_J2': (
      PlayableLevel.hard,
      codefather(
        [j1Tuned[0], j1Tuned[1], .1, .2, j1Tuned[2]],
        cp,
        smartMafia: smartMafia,
      ),
    ),
    'codefather_J3': (
      PlayableLevel.hard,
      codefather(j, cp, smartMafia: smartMafia),
    ),
  };
}

Future<void> table(
  String kind,
  String set,
  int count,
  Map<String, (PlayableLevel, Task2Options)> Function(bool) make, {
  List<bool> mafiaTypes = const [true, false],
}) async {
  final seeds = startSet(set, count);
  final rows = [header];
  final watch = Stopwatch()..start();
  for (final smartMafia in mafiaTypes) {
    for (final c in make(smartMafia).entries) {
      final (r, tactics) = await run(seeds, c.value.$1, c.value.$2);
      rows.add(row(c.key, smartMafia ? 'S100' : 'R', set, r));
      print('${rows.last}   (${watch.elapsed.inSeconds}s) $tactics');
    }
  }
  Directory(outDir).createSync(recursive: true);
  File(
    '$outDir/${kind}_${set}_$count.csv',
  ).writeAsStringSync('${rows.join('\n')}\n');
}

/// Steepest Hill Climbing. [score] is maximised; a move must gain
/// [minGain]. Writes the path and the best vector.
Future<List<double>> climb(
  String name,
  List<String> names,
  List<double> start,
  List<double> Function(int i, double v) moves,
  Future<double> Function(List<double>) score,
  double minGain,
  String set,
  int count,
) async {
  var v = [...start];
  var best = await score(v);
  final rows = [
    'step,move,score,${names.join(',')}',
    '0,start,$best,${v.join(',')}',
  ];
  print(rows.last);
  for (var step = 1; step <= 12; step++) {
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
  Directory(outDir).createSync(recursive: true);
  File(
    '$outDir/hill_${name}_${set}_$count.csv',
  ).writeAsStringSync('${rows.join('\n')}\n');
  writeBest('hill_${name}_best.txt', names, v);
  return v;
}

List<double> mult(double v, {double lo = 0, double hi = double.infinity}) => [
  for (final f in [2.0, .5])
    if (v * f >= lo && v * f <= hi) v * f,
];

List<double> step(double v, double d, {double lo = 0, double hi = 1}) => [
  for (final x in [v + d, v - d])
    if (x >= lo - 1e-9 && x <= hi + 1e-9)
      double.parse(x.clamp(lo, hi).toStringAsFixed(3)),
];

Future<void> main(List<String> args) async {
  if (args.length < 3) {
    stderr.writeln(
      'usage: look|hill-mafia|hill-judge|hill-informant|'
      'gotcha|final <set> <count> [x]',
    );
    exit(64);
  }
  final set = args[1], count = int.parse(args[2]);
  final seeds = startSet(set, count);
  switch (args[0]) {
    case 'look':
      return table('look', set, count, (s) {
        final all = cases(s);
        return {
          for (final k in ['blind', 'scout', 'informant_J2', 'codefather_J2'])
            k: all[k]!,
        };
      }, mafiaTypes: const [true]);
    case 'hill-village':
      // The village plays to win too: maximise its wins (its own play only).
      final j = judgeParams();
      final cp = mafiaParams();
      await climb(
        'village',
        CunningParams.villageNames,
        cp.villageValues,
        // villageFocus (index 3) stays 0: Ahmed chose in J2 that innocents
        // pick one of their own three top suspects, not a herd vote.
        (i, v) => switch (i) {
          0 => mult(v, lo: 1, hi: 8),
          3 => const <double>[],
          _ => step(v, .2),
        },
        (x) async {
          final (r, _) = await run(
            seeds,
            PlayableLevel.hard,
            codefather(j, cp.withVillage(x)),
          );
          return 100 * r[0] / r[1];
        },
        .3,
        set,
        count,
      );
    case 'hill-mafia':
      // The Mafia play to win: minimise village wins against Codefather.
      final j = judgeParams();
      final cp0 = mafiaParams();
      await climb(
        'mafia',
        CunningParams.names,
        cp0.values,
        (i, v) => i >= 4 ? step(v, .2) : mult(v),
        (x) async {
          final (r, _) = await run(
            seeds,
            PlayableLevel.hard,
            codefather(j, cp0.withMafia(x)),
          );
          return -100 * r[0] / r[1];
        },
        .3,
        set,
        count,
      );
    case 'hill-judge':
      final cp = mafiaParams();
      const names = [
        'openingVoteScale',
        'openingNoise',
        'teammatePair',
        'mafiaClaimRate',
        'threshold',
        'coVoteFactor',
      ];
      // Start the co-vote evidence at 2 the first time (the quick look).
      final start = judgeParams();
      if (start[5] == 1) start[5] = 2;
      await climb(
        'codefatherJ3',
        names,
        start,
        (i, v) => switch (i) {
          2 => mult(v, hi: 1),
          3 => step(v, .1, lo: .05, hi: .95),
          4 => const <double>[], // Ahmed's 74% stays
          5 => mult(v, lo: 1, hi: 64),
          _ => mult(v),
        },
        (x) async {
          final (r, _) = await run(
            seeds,
            PlayableLevel.hard,
            codefather(x, cp),
          );
          return 100 * r[0] / r[1];
        },
        .3,
        set,
        count,
      );
    case 'hill-informant':
      final cp = mafiaParams();
      final target = double.parse(args[3]);
      await climb(
        'informantJ3',
        Medium2Judge.names,
        informantJ2Weights,
        (i, v) => [
          for (final d in i == 5 ? [.25, .5, 2.0] : [.5, 1.0, 4.0]) ...[
            v + d,
            v - d,
          ],
        ],
        (x) async {
          final (r, _) = await run(
            seeds,
            PlayableLevel.medium,
            alt(true, JudgeAlgo.medium2, x, cp),
          );
          return -(100 * r[0] / r[1] - target).abs();
        },
        .3,
        set,
        count,
      );
    case 'covote':
      // Quick look (not a result): Codefather J3 plus the co-vote evidence.
      final cp = mafiaParams();
      final j = judgeParams();
      return table('covote', set, count, (smart) {
        final o = codefather(j, cp, smartMafia: smart);
        return {
          for (final f in [1.0, 1.5, 2.0, 3.0, 5.0])
            'codefather_J3_covote$f': (
              PlayableLevel.hard,
              o.copyWith(judge: o.judge.withCoVote(f)),
            ),
        };
      }, mafiaTypes: const [true]);
    case 'final':
      return table('final', set, count, cases);
    case 'gotcha':
      // «مسكتكم» under the room rules with the cunning Mafia and Codefather
      // J3: how often, wrong accusations, jailed, village wins.
      final cp = mafiaParams();
      final j = judgeParams();
      final rows = [
        'threshold,matches,village_pct,gotcha_pct,wrong_matches,accused,'
            'jailed,jailed_mafia',
      ];
      for (final th in [for (final x in args[3].split(',')) double.parse(x)]) {
        final o = codefather([
          j[0],
          j[1],
          j[2],
          j[3],
          th,
          j[5],
        ], cp).copyWith(newRules: NewRules(gotchaThreshold: th));
        final cores = Platform.numberOfProcessors;
        final chunk = (seeds.length / cores).ceil();
        final parts = await Future.wait([
          for (var i = 0; i < seeds.length; i += chunk)
            Isolate.run(() {
              final r = List.filled(7, 0);
              for (final seed in seeds.sublist(
                i,
                (i + chunk).clamp(0, seeds.length),
              )) {
                final m = playLevel(
                  seed,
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
            }),
        ]);
        final r = List.filled(7, 0);
        for (final p in parts) {
          for (var i = 0; i < 7; i++) {
            r[i] += p[i];
          }
        }
        rows.add(
          [
            th,
            r[0],
            (100 * r[1] / r[0]).toStringAsFixed(2),
            (100 * r[2] / r[0]).toStringAsFixed(2),
            r[3],
            r[4],
            r[5],
            r[6],
          ].join(','),
        );
        print(rows.last);
      }
      Directory(outDir).createSync(recursive: true);
      File(
        '$outDir/gotcha_${set}_$count.csv',
      ).writeAsStringSync('${rows.join('\n')}\n');
  }
}
