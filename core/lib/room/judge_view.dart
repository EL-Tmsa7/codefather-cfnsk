/// What the judges and the bots read in a room match (T2-F13).
///
/// The judges were tuned on the simulator, where every living player says
/// exactly one main sentence each day: an «I checked X» claim or speech
/// without a claim. In a room a player may say many sentences or none, so
/// before a judge or a bot reads the log, each day's speech is reduced to
/// that shape: per living player, the last «X is Mafia» claim, else (through
/// day 3, when clears count) the last «X is not Mafia» claim, else speech
/// without a claim. Since Goal J4 that speech keeps the target of the
/// player's last «I suspect X» of the day (Codefather J4 reads whom each
/// player suspected); a day with no such sentence keeps no target. Every
/// other sentence stays in the match log but is not read here.
library;

import '../hard.dart' show ordinaryVoteWeight;
import '../judge.dart' show Event;

const _speech = {
  'ACCUSE',
  'CLAIM_CHECK',
  'CLAIM_ROLE',
  'CLAIM_INNOCENT',
  'TRUST',
  'CHALLENGE',
  'WILL_VOTE',
  'ASK_WHY_VOTE',
  'CLAIM_PROTECT',
  'PASS',
};

/// Events of a day that close its discussion.
const _afterDiscussion = {
  'ASK_CODEFATHER',
  'CODEFATHER_ANNOUNCE',
  'VOTE',
  'ELIMINATE',
  'VOTE_TIE',
  'NO_VOTES',
  'PRISON_VOTE',
  'PRISON_BALLOT',
  'JAIL',
  'NO_JAIL',
};

/// [discussionAlive] maps each day that reached a discussion to the seats
/// alive in it. [clearsThroughDay] is the last day on which a «not Mafia»
/// claim counts (the Hard-level bots publish clears through day 3).
List<Event> judgeView(
  Iterable<Event> events,
  Map<int, Set<int>> discussionAlive, {
  int clearsThroughDay = 3,
}) {
  final public = events.where((e) => e.visibility == 'ALL').toList();
  final mafiaClaim = <(int, int), Event>{};
  final clearClaim = <(int, int), Event>{};
  final suspect = <(int, int), int>{};
  for (final e in public) {
    if (e.type == 'ACCUSE' && e.actor != null && e.target != null) {
      suspect[(e.round, e.actor!)] = e.target!;
    }
    if (e.type != 'CLAIM_CHECK' || e.actor == null || e.target == null) {
      continue;
    }
    final key = (e.round, e.actor!);
    if (e.result == 'MAFIA') {
      mafiaClaim[key] = e;
    } else if (e.round <= clearsThroughDay) {
      clearClaim[key] = e;
    }
  }
  List<Event> mainSpeech(int round) => [
    for (final p in [...discussionAlive[round]!]..sort())
      mafiaClaim[(round, p)] ??
          clearClaim[(round, p)] ??
          Event(
            0,
            round,
            'DAY',
            'ACCUSE',
            actor: p,
            target: suspect[(round, p)],
          ),
  ];

  final result = <Event>[];
  final done = <int>{};
  void insert(int round) {
    if (discussionAlive.containsKey(round) && done.add(round)) {
      result.addAll(mainSpeech(round));
    }
  }

  for (final e in public) {
    if (_speech.contains(e.type)) continue;
    if (e.phase == 'DAY' && _afterDiscussion.contains(e.type)) insert(e.round);
    if (e.type == 'NIGHT_START') {
      for (final r in discussionAlive.keys.where((r) => r < e.round)) {
        insert(r);
      }
    }
    result.add(e);
  }
  for (final r in [...discussionAlive.keys]..sort()) {
    insert(r);
  }
  return result;
}

/// Codefather's model of the ordinary ballots (the simulator's
/// `ordinaryWeights`): after a day on which the bots voted on their own
/// (no hint and no «مسكتكم»), each ballot adds a log-likelihood ratio
/// computed from the bots' scores at that vote.
class OrdinaryVoteModel {
  final double followProbability, informed;
  final List<double> weights;
  OrdinaryVoteModel(
    int seats, {
    this.followProbability = .29,
    this.informed = .5,
  }) : weights = List.filled(seats + 1, 0.0);

  void addDay(Iterable<Event> votes, Map<int, num> botScores) {
    for (final v in votes) {
      if (v.type != 'VOTE' || v.actor == null) continue;
      weights[v.actor!] += ordinaryVoteWeight(
        v.actor!,
        v.target,
        botScores,
        followProbability,
        informed,
      );
    }
  }
}
