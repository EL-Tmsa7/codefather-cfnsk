// Task 2 follow-up experiments (P02-01b): three new judges tuned only
// against the smart Mafia (S100). Run from `core`:
//   dart run bin/task2b_experiments.dart <command> [count]
// Start sets: see task2_experiments.dart. New sets for this Goal:
//   U tuning of the new judges   starts(20261209, 2^54, n)
//   D final test of the new ones starts(20261210, 2^55, n)
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../lib/task2.dart';
import '../lib/task2_judges.dart';
import 'task2_experiments.dart'
    show CaseSpec, runAll, runCase, outDir, readParams;

/// One tunable judge: its level, how a vector becomes a case, and its moves.
class Tunable {
  final String name, level;
  final List<String> names;
  final List<double> start;
  final CaseSpec Function(List<double> v, String set, int count) spec;

  /// Moves for parameter i: returns candidate values (bounds applied).
  final List<double> Function(int i, double value) moves;
  const Tunable(
    this.name,
    this.level,
    this.names,
    this.start,
    this.spec,
    this.moves,
  );
}

List<double> additiveMoves(double v, List<double> steps) => [
  for (final d in steps) ...[v + d, v - d],
];

Tunable tunable(String name) {
  switch (name) {
    case 'easy2':
      return Tunable(
        'easy2',
        'easy',
        Easy2Judge.names,
        Easy2Judge.defaults,
        (v, set, n) => CaseSpec(
          set: set,
          count: n,
          level: 'easy',
          vote: 'S100',
          judge: 'easy2',
          algo: JudgeAlgo.easy2,
          weights: v,
        ),
        (i, v) => additiveMoves(v, [1, 4]),
      );
    case 'medium2':
      return Tunable(
        'medium2',
        'medium',
        Medium2Judge.names,
        File('$outDir/hill_medium2_best.txt').existsSync()
            ? readParams('$outDir/hill_medium2_best.txt')
            : Medium2Judge.defaults,
        (v, set, n) => CaseSpec(
          set: set,
          count: n,
          level: 'medium',
          vote: 'S100',
          judge: 'medium2',
          algo: JudgeAlgo.medium2,
          weights: v,
        ),
        (i, v) => additiveMoves(v, i == 5 ? [.25, .5, 2] : [.5, 1, 4]),
      );
    case 'hard2':
      // Smart-aware Bayesian judge: a vote with or against the advice is no
      // evidence (followRatio = dissentRatio = 1, fixes T2-F1); the other
      // eight constants are tuned. Starts from the P02-01 tuned values.
      final start = [...readParams('$outDir/hill_best_params.txt')];
      start[4] = 1;
      start[5] = 1;
      return Tunable(
        'hard2',
        'hard',
        HardParams.names,
        start,
        (v, set, n) => CaseSpec(
          set: set,
          count: n,
          level: 'hard',
          vote: 'S100',
          judge: 'hard2',
          params: v,
        ),
        (i, v) => switch (i) {
          4 || 5 => const <double>[],
          6 => [
            for (final d in [.1, .3]) ...[v + d, v - d],
          ].where((x) => x >= .05 && x <= 1).toList(),
          9 => [
            for (final d in [.02, .06]) ...[v + d, v - d],
          ].where((x) => x >= .5 && x <= .99).toList(),
          _ => [v * 1.5, v / 1.5, v * 4, v / 4],
        },
      );
  }
  throw ArgumentError.value(name);
}

/// Steepest-ascent Hill Climbing (ج-2) on set U against the smart Mafia.
/// Moves to the best neighbour while it gains at least [minGainPct] points.
Future<List<double>> hillClimb(
  Tunable t,
  int count, {
  double minGainPct = .2,
}) async {
  var current = [...t.start];
  final log = StringBuffer(
    'step,move,village,village_pct,accuracy_pct,${t.names.join(',')}\n',
  );
  final logFile = File('$outDir/hill_${t.name}_U_$count.csv');
  final workers = max(1, Platform.numberOfProcessors - 1);
  Future<(int, double)> score(List<double> v) async {
    final spec = t.spec(v, 'U', count);
    final row = await Isolate.run(() => runCase(spec).$1);
    final c = row.split(',');
    return (int.parse(c[12]), double.tryParse(c[19]) ?? 0);
  }

  Future<List<(int, double)>> scoreAll(List<List<double>> vs) async {
    final out = List<(int, double)?>.filled(vs.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < vs.length) {
        final i = next++;
        out[i] = await score(vs[i]);
      }
    }

    await Future.wait([for (var w = 0; w < workers; w++) worker()]);
    return out.map((x) => x!).toList();
  }

  void record(int step, String move, List<double> v, (int, double) s) {
    log.writeln(
      [
        step,
        move,
        s.$1,
        (100 * s.$1 / count).toStringAsFixed(3),
        s.$2,
        ...v,
      ].join(','),
    );
    logFile.writeAsStringSync(log.toString());
  }

  var best = await score(current);
  record(0, 'start', current, best);
  stderr.writeln('[${t.name}] start ${100 * best.$1 / count}%');
  final minGain = max(1, (count * minGainPct / 100).round());
  for (var step = 1; step <= 30; step++) {
    final neighbours = <(String, List<double>)>[];
    for (var i = 0; i < current.length; i++) {
      for (final m in t.moves(i, current[i])) {
        if (m == current[i]) continue;
        final v = [...current]..[i] = m;
        neighbours.add((
          '${t.names[i]} ${current[i].toStringAsPrecision(4)}->${m.toStringAsPrecision(4)}',
          v,
        ));
      }
    }
    final scores = await scoreAll([for (final n in neighbours) n.$2]);
    var pick = -1;
    for (var j = 0; j < scores.length; j++) {
      if (scores[j].$1 < best.$1 + minGain) continue;
      if (pick == -1 || scores[j].$1 > scores[pick].$1) pick = j;
    }
    if (pick == -1) {
      record(
        step,
        'no neighbour gains ${minGainPct} point: stop',
        current,
        best,
      );
      break;
    }
    current = neighbours[pick].$2;
    best = scores[pick];
    record(step, neighbours[pick].$1, current, best);
    stderr.writeln(
      '[${t.name}] step $step: ${neighbours[pick].$1} -> ${100 * best.$1 / count}%',
    );
  }
  File('$outDir/hill_${t.name}_best.txt').writeAsStringSync(
    '# Hill Climbing on set U ($count starts), smart Mafia S100\n'
    '${[for (var i = 0; i < t.names.length; i++) '${t.names[i]}=${current[i]}'].join('\n')}\n',
  );
  return current;
}

Future<void> main(List<String> args) async {
  final command = args.first;
  final count = args.length > 1 ? int.parse(args[1]) : 5000;

  if (command == 'ceilings') {
    // Upper bound per level: every hint names a real Mafia member.
    final specs = [
      for (final level in ['easy', 'medium', 'hard'])
        for (final vote in ['R', 'S100'])
          for (final judge in ['default', 'perfect-hint'])
            CaseSpec(
              set: 'T',
              count: count,
              level: level,
              vote: vote,
              judge: judge,
            ),
    ];
    for (final r in await runAll('ceilings_T_$count', specs)) {
      final c = r.$1.split(',');
      print('${c[2]} ${c[3]} ${c[9]}: ${c[15]}% acc ${c[19]}');
    }
  }
  if (command == 'probe') {
    // probe <count> <level> <vote> [name=value ...] : Hard params overrides.
    final level = args[2], vote = args[3];
    final values = [...const HardParams().values];
    final tuned = readParams('$outDir/hill_best_params.txt');
    double? gotcha;
    for (final kv in args.skip(4)) {
      if (kv.startsWith('gotcha=')) {
        gotcha = double.parse(kv.substring(7));
        continue;
      }
      if (kv == 'tuned') {
        values.setAll(0, tuned);
        continue;
      }
      final [k, v] = kv.split('=');
      values[HardParams.names.indexOf(k)] = double.parse(v);
    }
    final specs = [
      for (final ign in [0.0, .5])
        CaseSpec(
          set: 'T',
          count: count,
          level: level,
          vote: vote,
          ignore: ign,
          judge: 'probe',
          params: values,
          gotcha: gotcha,
        ),
    ];
    for (final r in await runAll('probe', specs)) {
      final c = r.$1.split(',');
      print(
        'ign ${c[5]}: village ${c[15]}% acc ${c[19]} '
        'first ${c[21]}/${c[20]} later ${c[23]}/${c[22]} ann ${c[25]}/${c[26]}',
      );
    }
  }
  if (command == 'algos') {
    // How far each judge algorithm goes inside each level's bots.
    final specs = [
      for (final level in ['easy', 'medium'])
        for (final algo in JudgeAlgo.values)
          if (algo != JudgeAlgo.easyRules || level == 'medium')
            for (final (pname, params) in [
              ('default', const <double>[]),
              (
                'neutral',
                [...(const HardParams()).values]
                  ..[4] = 1
                  ..[5] = 1,
              ),
            ])
              if (algo == JudgeAlgo.bayes || pname == 'default')
                CaseSpec(
                  set: 'T',
                  count: count,
                  level: level,
                  vote: 'S100',
                  judge: pname,
                  params: params,
                  algo: algo,
                ),
    ];
    for (final r in await runAll('algos_T_$count', specs)) {
      final c = r.$1.split(',');
      print('${c[2]} ${c[0].split('_').last} ${c[9]}: ${c[15]}% acc ${c[19]}');
    }
  }
  if (command == 'hill') {
    // hill <count> <easy2|medium2|hard2>
    await hillClimb(
      tunable(args[2]),
      count,
      minGainPct: args.length > 3 ? double.parse(args[3]) : .2,
    );
  }
  if (command == 'final2') {
    // Final test of P02-01b on unseen set D: baseline, the three frozen
    // Task 1 judges and the three new judges, against random and smart
    // Mafia, under the Task 1 rules and the room rules (Gotcha 95%).
    // Robustness: smart Mafia with innocents ignoring the advice half the time.
    final easy2 = readParams('$outDir/hill_easy2_best.txt');
    final medium2 = readParams('$outDir/hill_medium2_best.txt');
    final hard2 = readParams('$outDir/hill_hard2_best.txt');
    final hard2at95 = [...hard2]..[9] = .95;
    CaseSpec judge(String j, String vote, double? gotcha, double ignore) =>
        switch (j) {
          'dumb' || 'easy' || 'medium' || 'hard' => CaseSpec(
            set: 'D',
            count: count,
            level: j,
            vote: vote,
            gotcha: gotcha,
            ignore: ignore,
          ),
          'easy2' => CaseSpec(
            set: 'D',
            count: count,
            level: 'easy',
            vote: vote,
            gotcha: gotcha,
            ignore: ignore,
            judge: 'easy2',
            algo: JudgeAlgo.easy2,
            weights: easy2,
          ),
          'medium2' => CaseSpec(
            set: 'D',
            count: count,
            level: 'medium',
            vote: vote,
            gotcha: gotcha,
            ignore: ignore,
            judge: 'medium2',
            algo: JudgeAlgo.medium2,
            weights: medium2,
          ),
          'hard2' || 'hard2at95' => CaseSpec(
            set: 'D',
            count: count,
            level: 'hard',
            vote: vote,
            gotcha: gotcha,
            ignore: ignore,
            judge: j,
            params: j == 'hard2' ? hard2 : hard2at95,
          ),
          _ => throw ArgumentError(j),
        };
    const judges = [
      'dumb',
      'easy',
      'medium',
      'hard',
      'easy2',
      'medium2',
      'hard2',
      'hard2at95',
    ];
    final specs = [
      for (final gotcha in [null, .95])
        for (final vote in ['R', 'S100'])
          for (final j in judges)
            if (gotcha == null || j != 'hard2at95') judge(j, vote, gotcha, 0),
      for (final j in judges) judge(j, 'S100', null, .5),
    ];
    for (final r in await runAll('final2_D_$count', specs)) {
      final c = r.$1.split(',');
      print('${c[0]}: ${c[15]}%');
    }
  }
  print('results in $outDir');
}
