/// Goal J1: compare every judge on the same situations (fair comparison).
///
///   dart run bin/j1_experiments.dart compare <set> <count>
///
/// Each start is played three times against the smart Mafia (S100, Task 1
/// rules): in the Easy level driven by Scout, in the Medium level driven by
/// Informant and in the Hard level driven by Codefather. At every hint the
/// public situation is frozen and all six playable judges (plus the
/// baseline) are asked; a hint is correct when the named seat is Mafia.
/// Results go to results/j1/compare_<set>_<count>.csv.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../lib/hard.dart';
import '../lib/hard_opening.dart';
import '../lib/judge.dart';
import '../lib/medium.dart';
import '../lib/judges.dart';
import '../lib/match.dart';
import '../lib/playable_levels.dart';
import '../lib/task2.dart';
import 'task2_experiments.dart' show startSet;

const outDir = '../results/j1';

/// A frozen hint situation.
class Situation {
  final String level; // driver level
  final int hintIndex; // 1 = first hint of the match
  final List<Event> events;
  final List<int> living;
  final List<double> weights;
  final Set<int> mafia;
  bool? driverCorrect; // the simulator judge's own hint in that match
  Situation(
    this.level,
    this.hintIndex,
    this.events,
    this.living,
    this.weights,
    this.mafia,
  );
}

const drivers = {
  'easy': JudgeId.scout,
  'medium': JudgeId.informant,
  'hard': JudgeId.codefather,
};

List<Situation> collect(List<int> seeds) {
  final out = <Situation>[];
  for (final seed in seeds) {
    for (final entry in drivers.entries) {
      var hint = 0;
      playJudge(
        seed,
        entry.value,
        smartMafia: true,
        onHintState: (game, living, weights, first) {
          hint++;
          out.add(
            Situation(
              entry.key,
              hint,
              game.publicEvents.toList(),
              [...living],
              weights,
              game.roles.keys.where((p) => game.roles[p] == Role.mafia).toSet(),
            ),
          );
        },
        onAdviceDetail: (first, correct) {
          final last = out.lastOrNull;
          if (last != null && last.driverCorrect == null) {
            last.driverCorrect = correct;
          }
        },
      );
    }
  }
  return out;
}

final _teams = MediumJudge(15, 3);

int _best(List<int> order, List<double> p) =>
    order.reduce((a, b) => p[b] > p[a] ? b : a);

/// The opening speech model with the Codefather constants, as the
/// simulator's Hard level uses it on the first hint.
List<double> opening(Situation s, List<List<int>> feasible) =>
    hardOpeningScores(
      15,
      feasible,
      s.events,
      s.weights,
      voteScale: codefatherParams.openingVoteScale,
      noise: codefatherParams.openingNoise,
      publishClearsThroughDay: s.level == 'hard' ? 3 : null,
      fakeClearShare: s.level == 'hard' ? .5 : 0,
    );

/// Candidate judges under study (not in the app).
final candidates = <String, int Function(Situation)>{
  'openAll': (s) => _best(s.living, opening(s, _teams.feasible(s.events))),
  'openFirst': (s) {
    final f = _teams.feasible(s.events);
    return _best(
      s.living,
      s.hintIndex == 1
          ? opening(s, f)
          : hardPosterior(
              15,
              f,
              s.events,
              params: codefatherParams,
              ordinaryVoteWeights: s.weights,
            ),
    );
  },
};

/// Per (level, bucket, judge): [hints, correct].
Map<String, List<int>> score(List<Situation> all) {
  final tally = <String, List<int>>{};
  for (final s in all) {
    final bucket = s.hintIndex >= 3 ? '3+' : '${s.hintIndex}';
    final results = <String, int>{
      if (s.driverCorrect != null) 'simDriver': s.driverCorrect! ? 1 : 0,
    };
    for (final id in JudgeId.values) {
      final a = JudgeAdvisor(
        id,
        seed: s.hintIndex,
      ).advise(s.events, s.living, ordinaryWeights: s.weights);
      results[id.name] = s.mafia.contains(a.target) ? 1 : 0;
    }
    for (final c in candidates.entries) {
      results[c.key] = s.mafia.contains(c.value(s)) ? 1 : 0;
    }
    for (final MapEntry(key: name, value: ok) in results.entries) {
      for (final key in [
        '${s.level},$bucket,$name',
        '${s.level},all,$name',
        'all,$bucket,$name',
        'all,all,$name',
      ]) {
        final t = tally.putIfAbsent(key, () => [0, 0]);
        t[0]++;
        t[1] += ok;
      }
    }
  }
  return tally;
}

Future<Map<String, List<int>>> parallelScore(List<int> seeds) async {
  final cores = Platform.numberOfProcessors;
  final chunk = (seeds.length / cores).ceil();
  final parts = await Future.wait([
    for (var i = 0; i < seeds.length; i += chunk)
      Isolate.run(
        () => score(
          collect(seeds.sublist(i, (i + chunk).clamp(0, seeds.length))),
        ),
      ),
  ]);
  final total = <String, List<int>>{};
  for (final p in parts) {
    p.forEach((k, v) {
      final t = total.putIfAbsent(k, () => [0, 0]);
      t[0] += v[0];
      t[1] += v[1];
    });
  }
  return total;
}

/// Tuned on set V (hill_codefatherJ1_best.txt).
const j1Tuned = [0.0743256, 0.0015, 0.74];

/// Final cases: all seven judges as in the app levels, plus J1 Codefather.
Map<String, (PlayableLevel, Task2Options)> finalCases(bool smart) {
  final base = smart ? Task2Options.reviewerSmart : const Task2Options();
  Task2Options alt(JudgeAlgo a, List<double> w) => Task2Options(
    mafiaFollowInnocent: base.mafiaFollowInnocent,
    teammateAdvice: base.teammateAdvice,
    judgeAlgo: a,
    judgeWeights: w,
  );
  return {
    'blind': (PlayableLevel.dumb, base),
    'rookie': (PlayableLevel.easy, base),
    'mentor': (PlayableLevel.medium, base),
    'boss': (PlayableLevel.hard, base),
    'scout': (PlayableLevel.easy, alt(JudgeAlgo.easy2, scoutWeights)),
    'informant': (
      PlayableLevel.medium,
      alt(JudgeAlgo.medium2, informantWeights),
    ),
    'codefather_T2RUN02': (
      PlayableLevel.hard,
      base.copyWith(judge: codefatherParams),
    ),
    'codefather_J1': (PlayableLevel.hard, j1Options(j1Tuned, smart: smart)),
    'codefather_J1_at95': (
      PlayableLevel.hard,
      j1Options([j1Tuned[0], j1Tuned[1], .95], smart: smart),
    ),
  };
}

/// Win-rate cases: name -> (level, options).
Map<String, (PlayableLevel, Task2Options)> winCases(bool smart) {
  final base = smart ? Task2Options.reviewerSmart : const Task2Options();
  final cf = base.copyWith(judge: codefatherParams);
  return {
    'codefather_T2RUN02': (PlayableLevel.hard, cf),
    'codefather_J1': (PlayableLevel.hard, cf.copyWith(openingEveryHint: true)),
    'codefather_J1_ann74': (
      PlayableLevel.hard,
      cf.copyWith(openingEveryHint: true, openingAnnouncement: true),
    ),
    'codefather_J1_ann95': (
      PlayableLevel.hard,
      Task2Options(
        mafiaFollowInnocent: base.mafiaFollowInnocent,
        teammateAdvice: base.teammateAdvice,
        judge: HardParams.fromValues([...codefatherParams.values]..[9] = .95),
        openingEveryHint: true,
        openingAnnouncement: true,
      ),
    ),
    'boss_T1': (PlayableLevel.hard, base),
    'boss_J1': (PlayableLevel.hard, base.copyWith(openingEveryHint: true)),
  };
}

/// [village wins, matches, hints, correct hints, announcements, correct ann.]
List<int> playCase(List<int> seeds, PlayableLevel level, Task2Options o) {
  final r = List.filled(6, 0);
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
    );
    r[1]++;
    if (m.outcome == Outcome.village) r[0]++;
  }
  return r;
}

Future<void> wins(String set, int count, {bool finalTest = false}) async {
  final seeds = startSet(set, count);
  final cores = Platform.numberOfProcessors;
  final chunk = (seeds.length / cores).ceil();
  final rows = [
    'case,mafia,set,matches,village,village_pct,margin95,hints,hint_correct,accuracy_pct,announcements,announce_correct',
  ];
  for (final smart in [true, false]) {
    for (final c in (finalTest ? finalCases(smart) : winCases(smart)).entries) {
      final (level, o) = c.value;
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
      final pct = r[0] / r[1];
      final margin = 196 * sqrt(pct * (1 - pct) / r[1]);
      final row =
          '${c.key},${smart ? 'S100' : 'R'},$set,${r[1]},${r[0]},${(100 * pct).toStringAsFixed(2)},${margin.toStringAsFixed(2)},${r[2]},${r[3]},${(100 * r[3] / r[2]).toStringAsFixed(2)},${r[4]},${r[5]}';
      rows.add(row);
      print(row);
    }
  }
  Directory(outDir).createSync(recursive: true);
  File(
    '$outDir/${finalTest ? 'final' : 'wins'}_${set}_$count.csv',
  ).writeAsStringSync('${rows.join('\n')}\n');
}

Task2Options j1Options(List<double> v, {bool smart = true}) => Task2Options(
  mafiaFollowInnocent: smart ? 1 : 0,
  teammateAdvice: smart ? TeammateAdvice.sacrifice : TeammateAdvice.random,
  judge: HardParams.fromValues(
    [...codefatherParams.values]
      ..[7] = v[0]
      ..[8] = v[1]
      ..[9] = v[2],
  ),
  openingEveryHint: true,
  openingAnnouncement: true,
);

Future<double> evaluate(List<int> seeds, List<double> v) async {
  final cores = Platform.numberOfProcessors;
  final chunk = (seeds.length / cores).ceil();
  final parts = await Future.wait([
    for (var i = 0; i < seeds.length; i += chunk)
      Isolate.run(
        () => playCase(
          seeds.sublist(i, (i + chunk).clamp(0, seeds.length)),
          PlayableLevel.hard,
          j1Options(v),
        ),
      ),
  ]);
  final wins = parts.fold(0, (a, p) => a + p[0]);
  return 100 * wins / seeds.length;
}

/// Steepest-ascent Hill Climbing on openingVoteScale, openingNoise and the
/// announcement threshold of the J1 Codefather; objective = village wins
/// against the smart Mafia on the tuning set; a move must gain [minGain].
Future<void> hill(String set, int count, double minGain) async {
  final seeds = startSet(set, count);
  var v = [
    codefatherParams.openingVoteScale,
    codefatherParams.openingNoise,
    codefatherParams.threshold,
  ];
  const names = ['openingVoteScale', 'openingNoise', 'threshold'];
  var best = await evaluate(seeds, v);
  final rows = [
    'step,move,village_pct,${names.join(',')}',
    '0,start,$best,${v.join(',')}',
  ];
  print(rows.last);
  for (var step = 1; step <= 12; step++) {
    final moves = <String, List<double>>{};
    for (final f in [2.0, .5]) {
      moves['${names[0]} x$f'] = [v[0] * f, v[1], v[2]];
      moves['${names[1]} x$f'] = [v[0], v[1] * f, v[2]];
    }
    for (final d in [.05, -.05]) {
      final t = double.parse((v[2] + d).toStringAsFixed(2));
      if (t >= .5 && t <= .99)
        moves['${names[2]} ${d > 0 ? '+' : ''}$d'] = [v[0], v[1], t];
    }
    String? bestMove;
    var bestScore = best;
    for (final m in moves.entries) {
      final score = await evaluate(seeds, m.value);
      if (score > bestScore) {
        bestScore = score;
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
    '$outDir/hill_codefatherJ1_${set}_$count.csv',
  ).writeAsStringSync('${rows.join('\n')}\n');
  File('$outDir/hill_codefatherJ1_best.txt').writeAsStringSync(
    '${[for (var i = 0; i < 3; i++) '${names[i]}=${v[i]}'].join('\n')}\n',
  );
}

Future<void> main(List<String> args) async {
  if (args.length >= 3 && args[0] == 'hill') {
    return hill(
      args[1],
      int.parse(args[2]),
      args.length > 3 ? double.parse(args[3]) : .2,
    );
  }
  if (args.length == 3 && args[0] == 'final') {
    return wins(args[1], int.parse(args[2]), finalTest: true);
  }
  if (args.length == 3 && args[0] == 'wins') {
    return wins(args[1], int.parse(args[2]));
  }
  if (args.length < 3 || args[0] != 'compare') {
    stderr.writeln('usage: compare|wins <set> <count>');
    exit(64);
  }
  final set = args[1], count = int.parse(args[2]);
  final watch = Stopwatch()..start();
  final tally = await parallelScore(startSet(set, count));
  Directory(outDir).createSync(recursive: true);
  final rows = ['level,hint,judge,hints,correct,accuracy_pct'];
  final keys = tally.keys.toList()..sort();
  for (final k in keys) {
    final t = tally[k]!;
    rows.add('$k,${t[0]},${t[1]},${(100 * t[1] / t[0]).toStringAsFixed(2)}');
  }
  final file = '$outDir/compare_${set}_$count.csv';
  File(file).writeAsStringSync('${rows.join('\n')}\n');
  print('wrote $file in ${watch.elapsed.inSeconds}s');
  for (final level in ['easy', 'medium', 'hard', 'all']) {
    for (final b in ['1', '2', '3+', 'all']) {
      final line = [
        for (final name in [
          ...JudgeId.values.map((j) => j.name),
          'simDriver',
          ...candidates.keys,
        ])
          if (tally['$level,$b,$name'] != null)
            '$name ${(100 * tally['$level,$b,$name']![1] / tally['$level,$b,$name']![0]).toStringAsFixed(1)}',
      ];
      print(
        '$level hint $b (n=${tally['$level,$b,blind']![0]}): ${line.join('  ')}',
      );
    }
  }
}
