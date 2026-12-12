/// Goal G5 check: the live run of the experiments screen
/// (lib/live_experiment.dart) must give the same village win rate as the
/// saved J5 row of the gym style `j2_bots` (results/j5/final_F5*.csv).
///
///   dart run bin/g5_check_live.dart [count] [judge,...]
///
/// Uses the first starts of the unseen set F5, as the gym does.
library;

import 'dart:io';
import 'dart:isolate';

import '../lib/judges.dart';
import '../lib/live_experiment.dart';
import 'task2_experiments.dart' show startSet;

Future<void> main(List<String> args) async {
  final count = args.isEmpty ? 2000 : int.parse(args[0]);
  final names = args.length > 1
      ? args[1].split(',')
      : [for (final j in JudgeId.values) j.name];
  final seeds = startSet('F5', count);
  final cores = Platform.numberOfProcessors;
  final chunk = (count / cores).ceil();
  stdout.writeln('judge,matches,village_pct,margin95,announced,wrong');
  for (final name in names) {
    final judge = JudgeId.values.firstWhere((j) => j.name == name);
    final w = Stopwatch()..start();
    final parts = await Future.wait([
      for (var i = 0; i < seeds.length; i += chunk)
        Isolate.run(() {
          final part = seeds.sublist(i, (i + chunk).clamp(0, seeds.length));
          // The starts of F5 are not consecutive, so run them one by one.
          var v = 0, a = 0, wr = 0;
          for (final s in part) {
            final r = runLive(judge, s, 1);
            v += r.village;
            a += r.announced;
            wr += r.wrongAnnouncements;
          }
          return [part.length, v, a, wr];
        }),
    ]);
    final n = parts.fold(0, (t, p) => t + p[0]);
    final v = parts.fold(0, (t, p) => t + p[1]);
    final a = parts.fold(0, (t, p) => t + p[2]);
    final wr = parts.fold(0, (t, p) => t + p[3]);
    final r = LiveResult(judge, n, v, 0, 0, a, wr);
    stdout.writeln(
      '${judge.name},$n,${r.villagePct.toStringAsFixed(2)},'
      '${r.margin.toStringAsFixed(2)},$a,$wr  (${w.elapsed.inSeconds}s)',
    );
  }
}
