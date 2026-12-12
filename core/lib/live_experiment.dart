/// Goal G5: the experiments screen's live run and replay.
///
/// A small live run plays the seven judges against the J2 bots (a smart
/// Mafia that does not plan; the gym style `j2_bots` of Goal J5), under the
/// room rules (roles of the dead revealed, prison ballot, «مسكتكم» at
/// 99.99%). The judges are built from the constants of [JudgeAdvisor], so
/// they are the ones measured in J5 (TEST_REPORT J5-RUN-01) and the saved
/// numbers of the same style can be compared with a live run.
library;

import 'dart:math';

import 'hard_opening.dart' show teamCoVotes, teamPairs;
import 'judges.dart';
import 'match.dart';
import 'playable_levels.dart';
import 'task2.dart';

/// The room rules of the app: «مسكتكم» at 99.99% (Ahmed's pick).
const liveRules = NewRules(gotchaThreshold: .9999);

/// The level (the bots' style) and options of [id] in the live run.
(PlayableLevel, Task2Options) liveSetup(JudgeId id) {
  // The smart Mafia that follows the advice and sacrifices a doomed
  // teammate, with the smarter bots (J2) and the room rules.
  const base = Task2Options(
    mafiaFollowInnocent: 1,
    teammateAdvice: TeammateAdvice.sacrifice,
    smartVotes: true,
    newRules: liveRules,
  );
  Task2Options alt(JudgeAlgo a, List<double> w) => Task2Options(
    mafiaFollowInnocent: 1,
    teammateAdvice: TeammateAdvice.sacrifice,
    judgeAlgo: a,
    judgeWeights: w,
    smartVotes: true,
    newRules: liveRules,
  );
  return switch (id) {
    JudgeId.blind => (PlayableLevel.dumb, base),
    JudgeId.rookie => (PlayableLevel.easy, base),
    JudgeId.mentor => (PlayableLevel.medium, base),
    JudgeId.boss => (PlayableLevel.hard, base),
    JudgeId.scout => (PlayableLevel.easy, alt(JudgeAlgo.easy2, scoutJ5Weights)),
    JudgeId.informant => (
      PlayableLevel.medium,
      alt(
        JudgeAlgo.medium2,
        informantJ5Weights,
      ).copyWith(reverse: codefatherJ4Reverse, mix: informantJ5Mix),
    ),
    JudgeId.codefather => (
      PlayableLevel.hard,
      base.copyWith(
        judge: codefatherJ3Params,
        openingEveryHint: true,
        openingAnnouncement: true,
        reverse: codefatherJ4Reverse,
        reverseSpeech: 0,
        assumedFakeClears: 0,
        mix: codefatherJ5Mix,
      ),
    ),
  };
}

/// What a batch of live matches found.
class LiveResult {
  final JudgeId judge;
  final int matches, village, mafia, draws;

  /// «مسكتكم» announcements, and the matches where one named an innocent.
  final int announced, wrongAnnouncements;
  const LiveResult(
    this.judge,
    this.matches,
    this.village,
    this.mafia,
    this.draws,
    this.announced,
    this.wrongAnnouncements,
  );

  double get villagePct => matches == 0 ? 0 : 100 * village / matches;

  /// The 95% margin of the village rate, in points.
  double get margin {
    if (matches == 0) return 0;
    final p = village / matches;
    return 196 * sqrt(p * (1 - p) / matches);
  }
}

/// Plays [count] matches of [judge] on the starts [first], [first] + 1, ...
LiveResult runLive(JudgeId judge, int first, int count) {
  final (level, options) = liveSetup(judge);
  var village = 0, mafia = 0, draws = 0, announced = 0, wrong = 0;
  for (var seed = first; seed < first + count; seed++) {
    var wrongToday = false;
    final m = playLevel(
      seed,
      level,
      task2: options,
      onGotcha: (round, accused, mafiaFlags) {
        announced++;
        if (mafiaFlags.any((x) => !x)) wrongToday = true;
      },
    );
    if (wrongToday) wrong++;
    switch (m.outcome) {
      case Outcome.village:
        village++;
      case Outcome.mafia:
        mafia++;
      default:
        draws++;
    }
  }
  return LiveResult(judge, count, village, mafia, draws, announced, wrong);
}

/// The judge's suspicion of every living player on one day.
class DaySuspicion {
  final int round;
  final bool firstHint;

  /// Suspicion in [0, 1] for every living seat (the judge's own reading of
  /// the public log that day, as a player who asks it would see).
  final Map<int, double> suspicion;

  /// The seat the judge names that day.
  final int? target;
  const DaySuspicion(this.round, this.firstHint, this.suspicion, this.target);
}

/// One replayed match with the judge's suspicion on every hint day.
class Replay {
  final JudgeId judge;
  final int seed;
  final Match match;
  final List<DaySuspicion> days;
  const Replay(this.judge, this.seed, this.match, this.days);
}

/// Plays one match with [judge] (the live-run setup) and records, on each
/// day the judge is asked, what [JudgeAdvisor] (the judge of the game) makes
/// of the public log: the suspicion of every living player.
Replay replay(int seed, JudgeId judge) {
  final (level, options) = liveSetup(judge);
  final advisor = JudgeAdvisor(judge, seed: seed, smartBots: true);
  final days = <DaySuspicion>[];
  final m = playLevel(
    seed,
    level,
    task2: options,
    onHintState: (game, living, weights, first) {
      final events = game.publicEvents.toList();
      final advice = advisor.advise(
        events,
        living,
        ordinaryWeights: weights,
        pairs: teamPairs(events),
        coVotes: teamCoVotes(events),
      );
      days.add(
        DaySuspicion(game.round, first, advice.suspicion, advice.target),
      );
    },
  );
  return Replay(judge, seed, m, days);
}
