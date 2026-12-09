/// J3 sanity check: what happens in cunning-Mafia matches (not a result).
library;

import '../lib/cunning.dart';
import '../lib/match.dart';
import '../lib/playable_levels.dart';
import '../lib/task2.dart';

void main(List<String> args) {
  final cunning = args.isEmpty || args[0] != 'j2';
  final o = Task2Options.reviewerSmart.copyWith(
    smartVotes: true,
    cunning: cunning ? const CunningParams() : null,
  );
  var mafiaOut = 0, innocentOut = 0, ties = 0, days = 0, wins = 0;
  var detectiveKilledNight = 0, detectiveClaims = 0, trueClaims = 0;
  var mafiaClaims = 0, matches = 0, detectiveDeadByDay2 = 0;
  for (var seed = 1; seed <= 400; seed++) {
    final m = playLevel(seed, PlayableLevel.dumb, task2: o);
    matches++;
    if (m.outcome == Outcome.village) wins++;
    final det = m.roles.keys.firstWhere((s) => m.roles[s] == Role.detective);
    for (final e in m.narrator) {
      if (e.type == 'ELIMINATE') {
        if (m.roles[e.target] == Role.mafia) {
          mafiaOut++;
        } else {
          innocentOut++;
        }
      }
      if (e.type == 'VOTE_TIE' || e.type == 'NO_VOTES') ties++;
      if (e.type == 'DAY_START') days++;
      if (e.type == 'DEATH_ANNOUNCE' && e.target == det) {
        detectiveKilledNight++;
        if (e.round <= 2) detectiveDeadByDay2++;
      }
      if (e.type == 'CLAIM_CHECK' && e.result == 'MAFIA') {
        if (e.actor == det) {
          detectiveClaims++;
          if (m.roles[e.target] == Role.mafia) trueClaims++;
        } else if (m.roles[e.actor] == Role.mafia) {
          mafiaClaims++;
        }
      }
    }
  }
  print(
    '${cunning ? 'J3 cunning' : 'J2 smart'} Blind, $matches matches: '
    'village $wins, days $days, Mafia expelled $mafiaOut, innocents '
    'expelled $innocentOut, no-expulsion days $ties, Detective killed at '
    'night $detectiveKilledNight (by day 2: $detectiveDeadByDay2), '
    'Detective Mafia claims $detectiveClaims (true $trueClaims), Mafia fake '
    'claims $mafiaClaims',
  );
}
