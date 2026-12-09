import 'dart:math';

import 'judge.dart';

/// Rank suspects by the likelihood of the simulator's public speech and votes.
List<double> hardOpeningScores(
  int seats,
  List<List<int>> teams,
  Iterable<Event> history,
  List<double> voteWeights, {
  double voteScale = 1,
  double noise = .002,
  int? publishClearsThroughDay,
  double fakeClearShare = 0,
  bool useSpeech = true,
  Iterable<(int, int)> pairs = const [],
  double pairFactor = 1,
  double mafiaClaimRate = .2,
  Iterable<(int, int)> coVotes = const [],
  double coVoteFactor = 1,
}) {
  final weights = hardOpeningTeamWeights(
    seats,
    teams,
    history,
    voteWeights,
    voteScale: voteScale,
    noise: noise,
    publishClearsThroughDay: publishClearsThroughDay,
    fakeClearShare: fakeClearShare,
    useSpeech: useSpeech,
    pairs: pairs,
    pairFactor: pairFactor,
    mafiaClaimRate: mafiaClaimRate,
    coVotes: coVotes,
    coVoteFactor: coVoteFactor,
  );
  final scores = List.filled(seats + 1, 0.0);
  for (var i = 0; i < teams.length; i++) {
    for (final id in teams[i]) {
      scores[id] += weights[i];
    }
  }
  return scores;
}

/// The likelihood weight of every team in [teams] (J4 splits it out of
/// [hardOpeningScores] so Codefather J4 can add it to reverse planning).
List<double> hardOpeningTeamWeights(
  int seats,
  List<List<int>> teams,
  Iterable<Event> history,
  List<double> voteWeights, {
  double voteScale = 1,
  double noise = .002,
  int? publishClearsThroughDay,
  double fakeClearShare = 0,
  bool useSpeech = true,
  Iterable<(int, int)> pairs = const [],
  double pairFactor = 1,
  double mafiaClaimRate = .2,
  Iterable<(int, int)> coVotes = const [],
  double coVoteFactor = 1,
}) {
  final coVoteList = coVoteFactor == 1 ? const <(int, int)>[] : [...coVotes];
  // Literals at the Task 1 value so earlier results reproduce bit for bit.
  final claimRate = mafiaClaimRate == .2 ? .2 : mafiaClaimRate;
  final noClaim = mafiaClaimRate == .2 ? .8 : 1 - mafiaClaimRate;
  final teamPairsList = pairFactor == 1 ? const <(int, int)>[] : [...pairs];
  final speech = <int, Map<int, int?>>{};
  final nightsWithDeath = <int>{};
  for (final event in history) {
    if (event.visibility != 'ALL') continue;
    if (event.type == 'DEATH_ANNOUNCE') nightsWithDeath.add(event.round);
    if (event.actor == null || !useSpeech) continue;
    if (event.type == 'ACCUSE') {
      (speech[event.round] ??= {})[event.actor!] = null;
    } else if (event.type == 'CLAIM_CHECK' && event.target != null) {
      if (event.result == 'MAFIA') {
        (speech[event.round] ??= {})[event.actor!] = event.target;
      } else if (event.result == 'NOT_MAFIA' &&
          publishClearsThroughDay != null &&
          event.round <= publishClearsThroughDay) {
        (speech[event.round] ??= {})[event.actor!] = -event.target!;
      }
    }
  }
  final out = <double>[];
  for (final team in teams) {
    var mafiaLikelihood = exp(
      voteScale * team.fold(0.0, (sum, id) => sum + voteWeights[id]),
    );
    for (final (a, t) in teamPairsList) {
      if (team.contains(a) && team.contains(t)) mafiaLikelihood *= pairFactor;
    }
    for (final (a, b) in coVoteList) {
      if (team.contains(a) && team.contains(b)) {
        mafiaLikelihood *= coVoteFactor;
      }
    }
    final detectiveLikelihood = List.filled(seats + 1, 1.0);
    for (final day in speech.entries) {
      final round = day.value;
      final checkChoices =
          round.length - (nightsWithDeath.contains(day.key) ? 0 : 1);
      final livingMafia = team.where(round.containsKey).length;
      final innocents = round.length - livingMafia;
      final publishesClears =
          publishClearsThroughDay != null && day.key <= publishClearsThroughDay;
      for (final entry in round.entries) {
        final actor = entry.key;
        final claim = entry.value;
        if (team.contains(actor)) {
          if (claim == null) {
            mafiaLikelihood *= noClaim;
          } else if (claim < 0) {
            mafiaLikelihood *=
                claimRate * fakeClearShare / (round.length - 1) + noise;
          } else {
            final accusationShare = publishesClears ? 1 - fakeClearShare : 1;
            mafiaLikelihood *= team.contains(claim)
                ? noise
                : claimRate * accusationShare / innocents;
          }
        } else if (claim == null) {
          // The night check precedes the public announcement of any death.
          detectiveLikelihood[actor] *= publishesClears
              ? noise
              : 1 - livingMafia / checkChoices;
        } else {
          final matchesTeam = claim > 0
              ? team.contains(claim)
              : !team.contains(-claim);
          for (var detective = 1; detective <= seats; detective++) {
            detectiveLikelihood[detective] *= detective == actor && matchesTeam
                ? 1 / checkChoices
                : noise;
          }
        }
      }
    }
    final weight =
        mafiaLikelihood *
        [
          for (var id = 1; id <= seats; id++)
            if (!team.contains(id)) detectiveLikelihood[id],
        ].reduce((a, b) => a + b);
    out.add(weight);
  }
  return out;
}

/// J2: public accusations and ordinary votes as (actor, target) pairs, for
/// [hardOpeningScores]' `pairs`. One accusation per player per day (the
/// last); votes only from free days: not on a hint day and not from the
/// day of an announcement on (under the Task 1 rules the village then
/// follows the announced list), because on guided days the smart Mafia may
/// vote against a named teammate.
List<(int, int)> teamPairs(Iterable<Event> history) {
  final public = history.where((e) => e.visibility == 'ALL').toList();
  final guided = guidedDays(public);
  final accuse = <(int, int), int>{};
  final out = <(int, int)>[];
  for (final e in public) {
    if (e.actor == null || e.target == null) continue;
    if (e.type == 'ACCUSE') accuse[(e.round, e.actor!)] = e.target!;
    if (e.type == 'VOTE' && !guided.contains(e.round)) {
      out.add((e.actor!, e.target!));
    }
  }
  accuse.forEach((key, target) => out.add((key.$2, target)));
  return out;
}

/// Days on which the village was guided by the judge: hint days, and every
/// day from the first announcement on.
Set<int> guidedDays(Iterable<Event> public) {
  final hints = <int>{};
  int? announced;
  for (final e in public) {
    if (e.type == 'ASK_CODEFATHER') hints.add(e.round);
    if (e.type == 'CODEFATHER_ANNOUNCE') {
      announced = announced == null || e.round < announced
          ? e.round
          : announced;
    }
  }
  final last = public.isEmpty ? 0 : public.map((e) => e.round).reduce(max);
  return {
    ...hints,
    if (announced != null)
      for (var r = announced; r <= last; r++) r,
  };
}

/// J3 (experimental): pairs of players who voted for the same player on a
/// free day; the cunning Mafia often vote together.
List<(int, int)> teamCoVotes(Iterable<Event> history) {
  final public = history.where((e) => e.visibility == 'ALL').toList();
  final guided = guidedDays(public);
  final byTarget = <(int, int), List<int>>{};
  for (final e in public) {
    if (e.type != 'VOTE' || e.actor == null || e.target == null) continue;
    if (guided.contains(e.round)) continue;
    (byTarget[(e.round, e.target!)] ??= []).add(e.actor!);
  }
  final out = <(int, int)>[];
  for (final voters in byTarget.values) {
    for (var i = 0; i < voters.length; i++) {
      for (var j = i + 1; j < voters.length; j++) {
        out.add((voters[i], voters[j]));
      }
    }
  }
  return out;
}
