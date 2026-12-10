// Task 2 judge experiments (P02-01). Run from `core`:
//   dart run bin/task2_experiments.dart <command> [count]
// Commands: reproduce, grid, ablation, baselines, hill, final, newrules,
// sweep, all. Results go to ../results/task2/.
//
// Start sets (each disjoint from every Task 1 sample and from each other):
//   A smart-Mafia experiment   starts(20261205, 2^50, n)
//   T Hill Climbing tuning     starts(20261206, 2^51, n)
//   B final test               starts(20261207, 2^52, n)
//   C threshold table          starts(20261208, 2^53, n)
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../lib/easy.dart';
import '../lib/judge.dart';
import '../lib/match.dart';
import '../lib/playable_levels.dart';
import '../lib/task2.dart';
import 'evaluate_followup.dart' show starts;

const outDir = '../results/task2';

List<int> startSet(String name, int count) {
  final (seed, offset) = switch (name) {
    'A' => (20261205, 1 << 50),
    'T' => (20261206, 1 << 51),
    'B' => (20261207, 1 << 52),
    'U' => (20261209, 1 << 54),
    'D' => (20261210, 1 << 55),
    'V' => (20261211, 1 << 56), // J1 tuning situations
    'W' => (20261212, 1 << 57), // J1 final test
    'X' => (20261213, 1 << 58), // J2 tuning (smarter bots)
    'Y' => (20261214, 1 << 59), // J2 final test
    'T3' => (20261215, 1 << 60), // J3 tuning
    'F3' => (20261216, 1 << 61), // J3 final test
    'F4' => (20261217, 1 << 62), // J4 final test
    'F5' => (20261218, 3 << 61), // J5 final test
    'C' => (20261208, 1 << 53),
    'R42' => (-1, 0),
    _ => throw ArgumentError.value(name),
  };
  if (seed == -1) {
    // The Task 1 3,000 starts of simulate.dart.
    final random = Random(42), seeds = <int>{};
    while (seeds.length < count) {
      seeds.add(random.nextInt(1 << 30));
    }
    return seeds.toList();
  }
  return starts(seed, offset, count).toList();
}

/// Mafia vote styles of A01. R = Task 1 random Mafia vote.
const mafiaVotes = {
  'R': (0.0, TeammateAdvice.random),
  'S100': (1.0, TeammateAdvice.sacrifice),
  'P100': (1.0, TeammateAdvice.protect),
  'S50': (.5, TeammateAdvice.sacrifice),
  'P50': (.5, TeammateAdvice.protect),
};
const speeches = {
  'N': MafiaSpeech.normal,
  'F': MafiaSpeech.fakeDetective,
  'S': MafiaSpeech.silent,
};
const evidences = {
  'B': HardEvidence.both,
  'SO': HardEvidence.speechOnly,
  'VO': HardEvidence.votesOnly,
};
const baselinePolicies = {
  'none': null,
  'random': Policy.random,
  'followsClaim': Policy.followsClaim,
  'coordinated': Policy.coordinated,
};

class CaseSpec {
  final String set, level, vote, speech, evidence, baseline, judge;
  final int count;
  final double ignore, wrong;
  final double? gotcha; // null = Task 1 rules
  final List<double> params;
  final JudgeAlgo? algo; // P02-01b: judge algorithm inside another level
  final List<int> easy; // P02-01b: rule points for JudgeAlgo.easyRules
  final List<double> weights; // P02-01b: new Easy / new Medium weights
  const CaseSpec({
    required this.set,
    required this.count,
    required this.level,
    this.vote = 'R',
    this.speech = 'N',
    this.ignore = 0,
    this.wrong = 0,
    this.evidence = 'B',
    this.baseline = 'none',
    this.judge = 'default',
    this.params = const [],
    this.gotcha,
    this.algo,
    this.easy = const [],
    this.weights = const [],
  });

  String get id => [
    set,
    level,
    vote,
    speech,
    'ign${ignore}',
    'wrong${wrong}',
    evidence,
    baseline,
    judge,
    gotcha == null ? 'task1' : 'new${gotcha}',
    if (algo != null) algo!.name,
    if (easy.isNotEmpty) 'pts${easy.join('-')}',
  ].join('_');

  Task2Options get options {
    final (follow, teammate) = mafiaVotes[vote]!;
    return Task2Options(
      mafiaFollowInnocent: follow,
      teammateAdvice: teammate,
      mafiaSpeech: speeches[speech]!,
      innocentIgnore: ignore,
      innocentWrongVote: wrong,
      hardEvidence: evidences[evidence]!,
      judge: params.isEmpty
          ? const HardParams()
          : HardParams.fromValues(params),
      newRules: gotcha == null ? null : NewRules(gotchaThreshold: gotcha!),
      judgeAlgo: algo,
      easy: easy.isEmpty
          ? const EasyRules(0, 2, 8)
          : EasyRules(easy[0], easy[1], easy[2]),
      judgeWeights: weights,
    );
  }
}

const header =
    'case,set,level,mafia_vote,mafia_speech,innocent_ignore,innocent_wrong,'
    'evidence,baseline,judge,rules,matches,village,mafia,draw,village_pct,'
    'rounds,hints,hint_correct,accuracy_pct,first_hints,first_correct,'
    'later_hints,later_correct,bot_correct,announcements,announce_correct,'
    'gotcha_rounds,false_accusation_matches,accused,jailed,jailed_mafia';

/// Runs one case; returns the CSV row and the village-win bits.
(String, List<bool>) runCase(CaseSpec spec) {
  final seeds = startSet(spec.set, spec.count);
  final level = PlayableLevel.values.byName(spec.level);
  final options = spec.options;
  final wins = <bool>[];
  final outcome = List.filled(3, 0);
  var rounds = 0, hints = 0, correct = 0, firstHints = 0, firstCorrect = 0;
  var laterHints = 0, laterCorrect = 0, botCorrect = 0;
  var announcements = 0, announceCorrect = 0, gotchaRounds = 0;
  var falseMatches = 0, accusedTotal = 0, jailedTotal = 0, jailedMafia = 0;
  for (final seed in seeds) {
    final game = playLevel(
      seed,
      level,
      comparisonBaseline: baselinePolicies[spec.baseline],
      perfectHint: spec.judge == 'perfect-hint',
      task2: options,
      onAdviceDetail: (first, ok) {
        hints++;
        if (ok) correct++;
        if (first) {
          firstHints++;
          if (ok) firstCorrect++;
        } else {
          laterHints++;
          if (ok) laterCorrect++;
        }
      },
      onPairedAdvice: (judgeOk, botOk) {
        if (botOk) botCorrect++;
      },
      onAnnouncement: (allMafia) {
        announcements++;
        if (allMafia) announceCorrect++;
      },
      onGotcha: (round, accused, mafia) {
        gotchaRounds += round;
        if (mafia.contains(false)) falseMatches++;
      },
      onPrison: (accused, jailed, jailedM) {
        accusedTotal += accused;
        jailedTotal += jailed;
        jailedMafia += jailedM;
      },
    );
    outcome[game.outcome!.index]++;
    wins.add(game.outcome == Outcome.village);
    rounds += game.round;
  }
  final n = seeds.length;
  final row = [
    spec.id,
    spec.set,
    spec.level,
    spec.vote,
    spec.speech,
    spec.ignore,
    spec.wrong,
    spec.evidence,
    spec.baseline,
    spec.judge,
    spec.gotcha == null ? 'task1' : 'new@${spec.gotcha}',
    n,
    ...outcome,
    (100 * outcome[0] / n).toStringAsFixed(3),
    rounds,
    hints,
    correct,
    hints == 0 ? '' : (100 * correct / hints).toStringAsFixed(3),
    firstHints,
    firstCorrect,
    laterHints,
    laterCorrect,
    botCorrect,
    announcements,
    announceCorrect,
    gotchaRounds,
    falseMatches,
    accusedTotal,
    jailedTotal,
    jailedMafia,
  ].join(',');
  return (row, wins);
}

/// Runs cases on all cores; writes `<name>.csv` and the win bits.
Future<List<(String, List<bool>)>> runAll(
  String name,
  List<CaseSpec> specs,
) async {
  final workers = max(1, Platform.numberOfProcessors - 1);
  final results = List<(String, List<bool>)?>.filled(specs.length, null);
  var next = 0, done = 0;
  final watch = Stopwatch()..start();
  Future<void> worker() async {
    while (next < specs.length) {
      final i = next++;
      final spec = specs[i];
      results[i] = await Isolate.run(() => runCase(spec));
      done++;
      stderr.writeln(
        '[$name] $done/${specs.length} ${spec.id} '
        '(${(watch.elapsedMilliseconds / 1000).toStringAsFixed(0)} s)',
      );
    }
  }

  await Future.wait([for (var w = 0; w < workers; w++) worker()]);
  final rows = results.map((r) => r!).toList();
  Directory('$outDir/bits').createSync(recursive: true);
  File('$outDir/$name.csv').writeAsStringSync(
    '$header\n${rows.map((r) => r.$1).join('\n')}\n'
    '# elapsed_s=${watch.elapsedMilliseconds / 1000}\n',
  );
  for (var i = 0; i < specs.length; i++) {
    final bits = rows[i].$2;
    final bytes = List.filled((bits.length + 7) >> 3, 0);
    for (var j = 0; j < bits.length; j++) {
      if (bits[j]) bytes[j >> 3] |= 1 << (j & 7);
    }
    File('$outDir/bits/${specs[i].id}.bin').writeAsBytesSync(bytes);
  }
  return rows;
}

List<double> readParams(String path) => File(path)
    .readAsLinesSync()
    .where((l) => l.contains('='))
    .map((l) => double.parse(l.split('=')[1]))
    .toList();

const levels = ['dumb', 'easy', 'medium', 'hard'];

Future<void> main(List<String> args) async {
  final command = args.first;
  final count = args.length > 1 ? int.parse(args[1]) : 50000;
  Directory(outDir).createSync(recursive: true);
  final tunedPath = '$outDir/hill_best_params.txt';

  if (command == 'reproduce') {
    // The reviewer's smart-Mafia trial on the Task 1 3,000 starts.
    final specs = [
      for (final level in levels.skip(1))
        for (final vote in ['R', 'S100'])
          CaseSpec(set: 'R42', count: 3000, level: level, vote: vote),
    ];
    for (final r in await runAll('reproduce_3000', specs)) print(r.$1);
  }

  if (command == 'grid') {
    // A01 + FU-16: every Mafia vote style x speech x innocent behaviour.
    final specs = [
      for (final level in levels)
        for (final vote in mafiaVotes.keys)
          for (final speech in speeches.keys)
            for (final ignore in [0.0, .5])
              for (final wrong in [0.0, .25])
                CaseSpec(
                  set: 'A',
                  count: count,
                  level: level,
                  vote: vote,
                  speech: speech,
                  ignore: ignore,
                  wrong: wrong,
                ),
    ];
    await runAll('grid_A_$count', specs);
  }

  if (command == 'ablation') {
    // A01 point 4: speech evidence alone, vote evidence alone, both.
    final specs = [
      for (final vote in mafiaVotes.keys)
        for (final evidence in ['SO', 'VO'])
          CaseSpec(
            set: 'A',
            count: count,
            level: 'hard',
            vote: vote,
            evidence: evidence,
          ),
    ];
    await runAll('ablation_A_$count', specs);
  }

  if (command == 'baselines') {
    // D-117: each level's bots fixed, judge replaced by the three baselines.
    final specs = [
      for (final level in levels.skip(1))
        for (final vote in ['R', 'S100'])
          for (final baseline in baselinePolicies.keys.skip(1))
            CaseSpec(
              set: 'A',
              count: count,
              level: level,
              vote: vote,
              baseline: baseline,
            ),
    ];
    await runAll('baselines_A_$count', specs);
  }

  if (command == 'hill') await hillClimb(count, tunedPath);
  if (command == 'hill2') await hillClimbWide(count, tunedPath);
  if (command == 'hill3') {
    // Continues the wide run with the threshold floor lowered to 50%.
    await hillClimbWide(
      count,
      tunedPath,
      thresholdFloor: .5,
      tag: 'hill_climb3',
    );
  }
  if (command == 'ceiling') {
    // Upper bound: every hint names a real Mafia member (perfect advice).
    final specs = [
      for (final vote in ['R', 'S100'])
        CaseSpec(
          set: 'A',
          count: count,
          level: 'hard',
          vote: vote,
          judge: 'perfect-hint',
        ),
    ];
    await runAll('ceiling_A_$count', specs);
  }

  if (command == 'final') {
    // A02: old vs tuned Hard on unseen starts, every Mafia vote style.
    final tuned = readParams(tunedPath);
    final specs = [
      for (final vote in mafiaVotes.keys)
        for (final (judge, params) in [
          ('default', const <double>[]),
          ('tuned', tuned),
        ])
          CaseSpec(
            set: 'B',
            count: count,
            level: 'hard',
            vote: vote,
            judge: judge,
            params: params,
          ),
    ];
    final rows = await runAll('final_B_$count', specs);
    pairedReport('final_B_$count', specs, rows, count);
  }

  if (command == 'final95') {
    // Same as final, but the tuned judge keeps the Task 1 threshold of 95%,
    // to separate better evidence weights from earlier, riskier announcements.
    final tuned = [...readParams(tunedPath)]..[9] = .95;
    final specs = [
      for (final vote in mafiaVotes.keys)
        for (final (judge, params) in [
          ('default', const <double>[]),
          ('tuned95', tuned),
        ])
          CaseSpec(
            set: 'B',
            count: count,
            level: 'hard',
            vote: vote,
            judge: judge,
            params: params,
          ),
    ];
    final rows = await runAll('final95_B_$count', specs);
    pairedReport('final95_B_$count', specs, rows, count);
  }

  if (command == 'newrules') {
    // FU-05: one table on the Task 2 room rules (roles revealed, Gotcha,
    // prison ballot). Gotcha threshold .95 here; the sweep picks options.
    final tuned = readParams(tunedPath);
    final specs = [
      for (final vote in ['R', 'S100'])
        for (final level in levels)
          for (final (judge, params) in [
            ('default', const <double>[]),
            if (level == 'hard') ('tuned', tuned),
          ])
            CaseSpec(
              set: 'B',
              count: count,
              level: level,
              vote: vote,
              judge: judge,
              params: params,
              gotcha: .95,
            ),
    ];
    await runAll('newrules_B_$count', specs);
  }

  if (command == 'sweep') {
    // FU-10: the code proposes, Ahmed picks the Gotcha threshold.
    final tuned = readParams(tunedPath);
    final specs = [
      for (final t in [.95, .96, .97, .98, .99, 1.0])
        CaseSpec(
          set: 'C',
          count: count,
          level: 'hard',
          vote: 'S100',
          judge: 'tuned',
          params: tuned,
          gotcha: t,
        ),
    ];
    await runAll('sweep_C_$count', specs);
  }
}

/// Paired comparison of default vs tuned on identical starts (A02).
void pairedReport(
  String name,
  List<CaseSpec> specs,
  List<(String, List<bool>)> rows,
  int count,
) {
  final seeds = startSet('B', count);
  final out = StringBuffer(
    'mafia_vote,default_wins,tuned_wins,both,default_only,tuned_only,'
    'neither,first_default_only_seeds\n',
  );
  for (var i = 0; i + 1 < specs.length; i += 2) {
    final a = rows[i].$2, b = rows[i + 1].$2;
    var both = 0, aOnly = 0, bOnly = 0, neither = 0;
    final losses = <int>[];
    for (var j = 0; j < a.length; j++) {
      if (a[j] && b[j]) both++;
      if (a[j] && !b[j]) {
        aOnly++;
        if (losses.length < 20) losses.add(seeds[j]);
      }
      if (!a[j] && b[j]) bOnly++;
      if (!a[j] && !b[j]) neither++;
    }
    out.writeln(
      [
        specs[i].vote,
        both + aOnly,
        both + bOnly,
        both,
        aOnly,
        bOnly,
        neither,
        losses.join(' '),
      ].join(','),
    );
  }
  File('$outDir/${name}_paired.csv').writeAsStringSync(out.toString());
  stdout.write(out);
}

/// Steepest-ascent Hill Climbing on the Hard judge's parameters (ج-2).
/// Objective: village wins against the reviewer's smart Mafia on set T.
Future<void> hillClimb(int count, String bestPath) async {
  var current = const HardParams().values;
  // Multiplicative step for positive constants, additive for bounded ones.
  final additive = {6: (.05, 1.0, .1), 9: (.80, 1.0, .02)};
  var factor = 2.0;
  var addScale = 1.0;
  final log = StringBuffer(
    'step,move,village,village_pct,hints,hint_correct,accuracy_pct,'
    '${HardParams.names.join(',')}\n',
  );

  Future<(int, int, int)> score(List<double> values) async {
    final row = await Isolate.run(
      () => runCase(
        CaseSpec(
          set: 'T',
          count: count,
          level: 'hard',
          vote: 'S100',
          judge: 'hill',
          params: values,
        ),
      ).$1,
    );
    final cols = row.split(',');
    return (int.parse(cols[12]), int.parse(cols[17]), int.parse(cols[18]));
  }

  void record(int step, String move, List<double> v, (int, int, int) s) {
    log.writeln(
      [
        step,
        move,
        s.$1,
        (100 * s.$1 / count).toStringAsFixed(3),
        s.$2,
        s.$3,
        (100 * s.$3 / s.$2).toStringAsFixed(3),
        ...v,
      ].join(','),
    );
    File('$outDir/hill_climb_T_$count.csv').writeAsStringSync(log.toString());
  }

  var best = await score(current);
  record(0, 'start (Task 1 values)', current, best);
  stderr.writeln('[hill] start ${best.$1}/$count');
  final minGain = max(1, (count * .001).round()); // 0.1 percentage point
  for (var step = 1; step <= 40; step++) {
    final neighbours = <(String, List<double>)>[];
    for (var i = 0; i < current.length; i++) {
      for (final up in [true, false]) {
        final v = [...current];
        final bound = additive[i];
        if (bound != null) {
          final (lo, hi, delta) = bound;
          v[i] = (v[i] + (up ? 1 : -1) * delta * addScale).clamp(lo, hi);
        } else {
          v[i] = up ? v[i] * factor : v[i] / factor;
        }
        if (v[i] == current[i]) continue;
        neighbours.add(('${HardParams.names[i]} ${up ? 'up' : 'down'}', v));
      }
    }
    final scores = await Future.wait([for (final n in neighbours) score(n.$2)]);
    var pick = -1;
    for (var j = 0; j < scores.length; j++) {
      final better = pick == -1
          ? scores[j].$1 >= best.$1 + minGain
          : scores[j].$1 > scores[pick].$1 ||
                (scores[j].$1 == scores[pick].$1 &&
                    scores[j].$3 > scores[pick].$3);
      if (better && scores[j].$1 >= best.$1 + minGain) pick = j;
    }
    if (pick == -1) {
      factor = sqrt(factor);
      addScale /= 2;
      record(step, 'no better neighbour: smaller step', current, best);
      stderr.writeln('[hill] step $step: shrink to factor $factor');
      if (factor < 1.05) break;
      continue;
    }
    current = neighbours[pick].$2;
    best = scores[pick];
    record(step, neighbours[pick].$1, current, best);
    stderr.writeln('[hill] step $step: ${neighbours[pick].$1} -> ${best.$1}');
  }
  File(bestPath).writeAsStringSync(
    '# Hill Climbing result on set T ($count starts), smart Mafia S100\n'
    '${HardParams.fromValues(current).toString().replaceAll(' ', '\n')}\n',
  );
}

/// Second Hill Climbing run. The first one shrank its step after one failed
/// round and stopped near the start. This one tries small and large moves
/// for every parameter at every step (x1.5, x4, x16 up and down; bounded
/// parameters by 1 and 3 steps) and moves to the best neighbour while it
/// gains at least 0.1 percentage point. It starts from the first run's result
/// and overwrites the best-parameter file.
Future<void> hillClimbWide(
  int count,
  String bestPath, {
  double thresholdFloor = .80,
  String tag = 'hill_climb2',
}) async {
  var current = readParams(bestPath);
  final additive = {6: (.05, 1.0, .1), 9: (thresholdFloor, 1.0, .02)};
  final log = StringBuffer(
    'step,move,village,village_pct,hints,hint_correct,accuracy_pct,'
    '${HardParams.names.join(',')}\n',
  );
  Future<(int, int, int)> score(List<double> values) async {
    final row = await Isolate.run(
      () => runCase(
        CaseSpec(
          set: 'T',
          count: count,
          level: 'hard',
          vote: 'S100',
          judge: 'hill2',
          params: values,
        ),
      ).$1,
    );
    final cols = row.split(',');
    return (int.parse(cols[12]), int.parse(cols[17]), int.parse(cols[18]));
  }

  void record(int step, String move, List<double> v, (int, int, int) s) {
    log.writeln(
      [
        step,
        move,
        s.$1,
        (100 * s.$1 / count).toStringAsFixed(3),
        s.$2,
        s.$3,
        (100 * s.$3 / s.$2).toStringAsFixed(3),
        ...v,
      ].join(','),
    );
    File('$outDir/${tag}_T_$count.csv').writeAsStringSync(log.toString());
  }

  var best = await score(current);
  record(0, 'start (first run result)', current, best);
  final minGain = max(1, (count * .001).round());
  for (var step = 1; step <= 20; step++) {
    final neighbours = <(String, List<double>)>[];
    for (var i = 0; i < current.length; i++) {
      final bound = additive[i];
      final moves = bound == null
          ? [
              for (final f in [1.5, 4.0, 16.0]) ...[f, 1 / f],
            ]
          : [1.0, 3.0, -1.0, -3.0];
      for (final m in moves) {
        final v = [...current];
        if (bound != null) {
          final (lo, hi, delta) = bound;
          v[i] = (v[i] + m * delta).clamp(lo, hi);
        } else {
          v[i] = v[i] * m;
        }
        if (v[i] == current[i]) continue;
        neighbours.add(('${HardParams.names[i]} x$m', v));
      }
    }
    final scores = await Future.wait([for (final n in neighbours) score(n.$2)]);
    var pick = -1;
    for (var j = 0; j < scores.length; j++) {
      if (scores[j].$1 < best.$1 + minGain) continue;
      if (pick == -1 ||
          scores[j].$1 > scores[pick].$1 ||
          (scores[j].$1 == scores[pick].$1 && scores[j].$3 > scores[pick].$3)) {
        pick = j;
      }
    }
    if (pick == -1) {
      record(step, 'no neighbour gains 0.1 point: stop', current, best);
      break;
    }
    current = neighbours[pick].$2;
    best = scores[pick];
    record(step, neighbours[pick].$1, current, best);
    stderr.writeln('[hill2] step $step: ${neighbours[pick].$1} -> ${best.$1}');
  }
  File(bestPath).writeAsStringSync(
    '# Hill Climbing (wide run) result on set T ($count starts), smart Mafia S100\n'
    '${HardParams.fromValues(current).toString().replaceAll(' ', '\n')}\n',
  );
}
