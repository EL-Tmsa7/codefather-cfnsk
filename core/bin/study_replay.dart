/// Study file for the discussion: find a clear Codefather match and print it
/// day by day with the judge's suspicion, so the team can follow how the
/// judge thinks. Same setup as the replay tab of the experiments screen
/// (lib/live_experiment.dart), so the app shows the same match for a seed.
///
///   dart run bin/study_replay.dart [firstSeed] [lastSeed]
///
/// Writes results/study/study_replay.txt (scan + the full story of up to
/// three good seeds). Reads nothing, changes nothing else.
library;

import 'dart:io';

import '../lib/judges.dart';
import '../lib/live_experiment.dart';
import '../lib/match.dart';

String _role(Match m, int seat) => m.roles[seat]!.name.toUpperCase();

void main(List<String> args) {
  final first = args.isNotEmpty ? int.parse(args[0]) : 1;
  final last = args.length > 1 ? int.parse(args[1]) : 120;
  final out = StringBuffer()
    ..writeln('Codefather replays, seeds $first..$last (live-run setup)')
    ..writeln();
  final good = <int>[];
  for (var seed = first; seed <= last; seed++) {
    final r = replay(seed, JudgeId.codefather);
    final m = r.match;
    final gotcha = m.narrator.any((e) => e.type == 'CODEFATHER_ANNOUNCE');
    out.writeln(
      'seed $seed: ${m.outcome!.name}, rounds ${m.round}, '
      'judge asked on ${r.days.length} day(s), gotcha $gotcha',
    );
    if (m.outcome == Outcome.village &&
        gotcha &&
        m.round >= 4 &&
        m.round <= 7 &&
        r.days.isNotEmpty) {
      good.add(seed);
    }
  }
  out
    ..writeln()
    ..writeln('Good seeds (village win, a Gotcha, 4-7 rounds): $good')
    ..writeln();
  for (final seed in good.take(3)) {
    final r = replay(seed, JudgeId.codefather);
    final m = r.match;
    out
      ..writeln('=' * 70)
      ..writeln('SEED $seed: ${m.outcome!.name} after ${m.round} rounds')
      ..writeln(
        'Mafia: ${m.roles.entries.where((e) => e.value == Role.mafia).map((e) => e.key).toList()}  '
        'Doctor: ${m.roles.entries.firstWhere((e) => e.value == Role.doctor).key}  '
        'Detective: ${m.roles.entries.firstWhere((e) => e.value == Role.detective).key}',
      )
      ..writeln('-' * 70);
    for (final e in m.narrator) {
      if (e.type == 'DEAL') continue;
      final who = e.actor == null ? '' : ' actor=${e.actor}(${_role(m, e.actor!)})';
      final to = e.target == null ? '' : ' target=${e.target}(${_role(m, e.target!)})';
      final extra = [
        if (e.claimedRole != null) 'claims=${e.claimedRole}',
        if (e.result != null) 'result=${e.result}',
        if (e.note.isNotEmpty) 'note=${e.note}',
      ].join(' ');
      out.writeln(
        'R${e.round} ${e.phase.padRight(5)} [${e.visibility}] ${e.type}$who$to $extra',
      );
    }
    out.writeln('-' * 70);
    for (final d in r.days) {
      final top = d.suspicion.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      out.writeln(
        'Judge asked, round ${d.round}${d.firstHint ? ' (first hint)' : ''}: '
        'names ${d.target}; top: '
        '${top.take(6).map((e) => '${e.key}(${_role(m, e.key)}) ${(100 * e.value).toStringAsFixed(1)}%').join(', ')}',
      );
    }
    out.writeln();
  }
  final dir = Directory('../results/study')..createSync(recursive: true);
  final file = File('${dir.path}/study_replay.txt')
    ..writeAsStringSync(out.toString());
  stdout.writeln('Good seeds: $good');
  stdout.writeln('Written: ${file.path}');
}
