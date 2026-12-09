/// Goal J2: smarter bots in every level (Task2Options.smartVotes, Ahmed's
/// decision of 9 December), then every judge measured again.
///
///   dart run bin/j2_experiments.dart look <set> <count>   quick comparison
///   dart run bin/j2_experiments.dart hill <set> <count> [minGain]
///   dart run bin/j2_experiments.dart final <set> <count>
///
/// Sets X (tuning) and Y (final) are new and disjoint from every earlier
/// set. Results go to results/j2/.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../lib/judges.dart';
import '../lib/playable_levels.dart';
import '../lib/task2.dart';
import 'j1_experiments.dart' show j1Options, j1Tuned, playCase;
import 'task2_experiments.dart' show startSet;

const outDir = '../results/j2';

/// Codefather with the J1 settings plus a teammate-pair factor, on the
/// smarter bots. v = [openingVoteScale, openingNoise, teammatePair,
/// threshold].
Task2Options codefather(List<double> v, {bool smartMafia = true}) {
  final o = j1Options([v[0], v[1], v[3]], smart: smartMafia);
  return o.copyWith(smartVotes: true, judge: o.judge.withTeammatePair(v[2]));
}

Task2Options smartBase(bool smartMafia) =>
    (smartMafia ? Task2Options.reviewerSmart : const Task2Options()).copyWith(
      smartVotes: true,
    );

Task2Options alt(bool smartMafia, JudgeAlgo a, List<double> w) => Task2Options(
  mafiaFollowInnocent: smartMafia ? 1 : 0,
  teammateAdvice: smartMafia ? TeammateAdvice.sacrifice : TeammateAdvice.random,
  judgeAlgo: a,
  judgeWeights: w,
  smartVotes: true,
);

/// Tuned on set X (hill_codefatherJ2_best.txt), written by `hill`.
List<double> j2Tuned() {
  final f = File('$outDir/hill_codefatherJ2_best.txt');
  if (!f.existsSync()) throw StateError('Run hill first');
  final values = <String, double>{};
  for (final line in f.readAsLinesSync()) {
    final parts = line.split('=');
    if (parts.length == 2) values[parts[0]] = double.parse(parts[1]);
  }
  return [
    values['openingVoteScale']!,
    values['openingNoise']!,
    values['teammatePair']!,
    values['threshold']!,
  ];
}

Map<String, (PlayableLevel, Task2Options)> lookCases() => {
  'codefather_J1_oldbots': (PlayableLevel.hard, j1Options(j1Tuned)),
  'codefather_J1_smartbots': (
    PlayableLevel.hard,
    codefather([j1Tuned[0], j1Tuned[1], 1, j1Tuned[2]]),
  ),
  'codefather_J1_smartbots_pair0.1': (
    PlayableLevel.hard,
    codefather([j1Tuned[0], j1Tuned[1], .1, j1Tuned[2]]),
  ),
  'codefather_J1_smartbots_pair0.02': (
    PlayableLevel.hard,
    codefather([j1Tuned[0], j1Tuned[1], .02, j1Tuned[2]]),
  ),
  'boss_smartbots': (PlayableLevel.hard, smartBase(true)),
  'informant_smartbots': (
    PlayableLevel.medium,
    alt(true, JudgeAlgo.medium2, informantWeights),
  ),
  'blind_smartbots': (PlayableLevel.dumb, smartBase(true)),
};

Map<String, (PlayableLevel, Task2Options)> finalCases(bool smartMafia) {
  final t = j2Tuned();
  return {
    'blind': (PlayableLevel.dumb, smartBase(smartMafia)),
    'rookie': (PlayableLevel.easy, smartBase(smartMafia)),
    'mentor': (PlayableLevel.medium, smartBase(smartMafia)),
    'boss': (PlayableLevel.hard, smartBase(smartMafia)),
    'scout': (
      PlayableLevel.easy,
      alt(smartMafia, JudgeAlgo.easy2, scoutWeights),
    ),
    'informant': (
      PlayableLevel.medium,
      alt(smartMafia, JudgeAlgo.medium2, informantWeights),
    ),
    'codefather_J1_untuned': (
      PlayableLevel.hard,
      codefather([
        j1Tuned[0],
        j1Tuned[1],
        1,
        j1Tuned[2],
      ], smartMafia: smartMafia),
    ),
    'codefather_J2': (
      PlayableLevel.hard,
      codefather(t, smartMafia: smartMafia),
    ),
    'codefather_J2_at95': (
      PlayableLevel.hard,
      codefather([t[0], t[1], t[2], .95], smartMafia: smartMafia),
    ),
  };
}

Future<List<int>> run(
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
  for (final p in parts) {
    for (var i = 0; i < 6; i++) {
      r[i] += p[i];
    }
  }
  return r;
}

String row(String name, String mafia, String set, List<int> r) {
  final pct = r[0] / r[1];
  final margin = 196 * sqrt(pct * (1 - pct) / r[1]);
  final accuracy = r[2] == 0 ? '' : (100 * r[3] / r[2]).toStringAsFixed(2);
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
    accuracy,
    r[4],
    r[5],
  ].join(',');
}

const header =
    'case,mafia,set,matches,village,village_pct,margin95,hints,hint_correct,'
    'accuracy_pct,announcements,announce_correct';

Future<void> table(
  String kind,
  String set,
  int count,
  Map<String, (PlayableLevel, Task2Options)> Function(bool) cases, {
  List<bool> mafiaTypes = const [true, false],
}) async {
  final seeds = startSet(set, count);
  final rows = [header];
  final watch = Stopwatch()..start();
  for (final smartMafia in mafiaTypes) {
    for (final c in cases(smartMafia).entries) {
      final r = await run(seeds, c.value.$1, c.value.$2);
      rows.add(row(c.key, smartMafia ? 'S100' : 'R', set, r));
      print('${rows.last}   (${watch.elapsed.inSeconds}s)');
    }
  }
  Directory(outDir).createSync(recursive: true);
  File(
    '$outDir/${kind}_${set}_$count.csv',
  ).writeAsStringSync('${rows.join('\n')}\n');
}

/// Steepest-ascent Hill Climbing for Codefather on the smarter bots:
/// openingVoteScale, openingNoise and teammatePair (x2 / x0.5 moves,
/// teammatePair at most 1); the threshold stays at Ahmed's 74%.
/// Objective = village wins against the smart Mafia on the tuning set.
Future<void> hill(String set, int count, double minGain) async {
  final seeds = startSet(set, count);
  const names = [
    'openingVoteScale',
    'openingNoise',
    'teammatePair',
    'threshold',
  ];
  var v = [j1Tuned[0], j1Tuned[1], .1, j1Tuned[2]];
  Future<double> score(List<double> x) async {
    final r = await run(seeds, PlayableLevel.hard, codefather(x));
    return 100 * r[0] / r[1];
  }

  var best = await score(v);
  final rows = [
    'step,move,village_pct,${names.join(',')}',
    '0,start,$best,${v.join(',')}',
  ];
  print(rows.last);
  for (var step = 1; step <= 12; step++) {
    final moves = <String, List<double>>{};
    for (var i = 0; i < 3; i++) {
      for (final f in [2.0, .5]) {
        final x = [...v]..[i] = v[i] * f;
        if (i == 2 && x[2] > 1) continue;
        moves['${names[i]} x$f'] = x;
      }
    }
    String? bestMove;
    var bestScore = best;
    for (final m in moves.entries) {
      final s = await score(m.value);
      print('  try ${m.key}: $s');
      if (s > bestScore) {
        bestScore = s;
        bestMove = m.key;
      }
    }
    if (bestMove == null || bestScore - best < minGain) {
      rows.add(
        '$step,no neighbour gains $minGain point: stop,$best,${v.join(',')}',
      );
      print(rows.last);
      break;
    }
    v = moves[bestMove]!;
    best = bestScore;
    rows.add('$step,$bestMove,$best,${v.join(',')}');
    print(rows.last);
  }
  Directory(outDir).createSync(recursive: true);
  File(
    '$outDir/hill_codefatherJ2_${set}_$count.csv',
  ).writeAsStringSync('${rows.join('\n')}\n');
  File('$outDir/hill_codefatherJ2_best.txt').writeAsStringSync(
    '${[for (var i = 0; i < 4; i++) '${names[i]}=${v[i]}'].join('\n')}\n',
  );
}

Future<void> main(List<String> args) async {
  if (args.length < 3) {
    stderr.writeln('usage: look|hill|final <set> <count> [minGain]');
    exit(64);
  }
  final set = args[1], count = int.parse(args[2]);
  switch (args[0]) {
    case 'look':
      return table(
        'look',
        set,
        count,
        (_) => lookCases(),
        mafiaTypes: const [true],
      );
    case 'hill':
      return hill(set, count, args.length > 3 ? double.parse(args[3]) : .2);
    case 'final':
      return table('final', set, count, finalCases);
  }
}
