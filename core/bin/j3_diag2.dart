/// J3 sanity check 2: Detective checks and night kills of one match.
library;

import '../lib/cunning.dart';
import '../lib/match.dart';
import '../lib/playable_levels.dart';
import '../lib/task2.dart';

void main(List<String> args) {
  for (final cunning in [false, true]) {
    final o = Task2Options.reviewerSmart.copyWith(
      smartVotes: true,
      cunning: cunning ? const CunningParams() : null,
    );
    var checks = 0, checkMafia = 0;
    for (var seed = 1; seed <= 400; seed++) {
      final m = playLevel(seed, PlayableLevel.dumb, task2: o);
      for (final e in m.narrator) {
        if (e.type == 'DETECTIVE_RESULT') {
          checks++;
          if (e.result == 'MAFIA') checkMafia++;
        }
      }
      if (seed == 3) {
        print(
          'cunning=$cunning seed 3: ${[for (final e in m.narrator)
            if (e.type == 'DETECTIVE_CHECK' || e.type == 'DEATH_ANNOUNCE' || e.type == 'MAFIA_KILL_CHOICE') '${e.round}:${e.type}:${e.actor}->${e.target}'].join(' ')}',
        );
      }
    }
    print('cunning=$cunning checks $checks, found Mafia $checkMafia');
  }
}
