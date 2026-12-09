import 'easy.dart';
import 'judge.dart';
import 'judges.dart';
import 'match.dart';
import 'policy_match.dart';
import 'task2.dart';

enum PlayableLevel { dumb, easy, medium, hard }

Match playLevel(
  int seed,
  PlayableLevel level, {
  double hardMafiaClearShare = .5,
  Policy? comparisonBaseline,
  void Function(bool)? onAdvice,
  void Function(bool, bool)? onPairedAdvice,
  Task2Options task2 = const Task2Options(),
  bool perfectHint = false,
  void Function(bool first, bool correct)? onAdviceDetail,
  void Function(bool)? onAnnouncement,
  void Function(int round, List<int> accused, List<bool> mafia)? onGotcha,
  void Function(int accused, int jailed, int jailedMafia)? onPrison,
  void Function(Match, List<int>, List<double>, bool)? onHintState,
  void Function(Map<String, int> tactics)? onTactics,
}) {
  final medium = level == PlayableLevel.medium;
  final hard = level == PlayableLevel.hard;
  final policy = switch (level) {
    PlayableLevel.dumb || PlayableLevel.easy => Policy.simpleBaseline,
    PlayableLevel.medium => Policy.medium,
    PlayableLevel.hard => Policy.hard,
  };
  return runPolicyMatch(
    seed,
    policy,
    comparisonBaseline: comparisonBaseline,
    baselineRandomShare: level == PlayableLevel.dumb ? .5 : 0,
    easyRules: level == PlayableLevel.easy ? const EasyRules(0, 2, 8) : null,
    compareClaimPatterns: medium,
    independentBotVotes: medium || hard,
    informedVoteShare: hard ? .29 : .15,
    mediumHintVoteBonus: 0,
    enableAnnouncement: hard && comparisonBaseline == null,
    useActualVoteTarget: hard,
    usePublicOrdinaryVotes: hard,
    preferAnnouncedTarget: hard,
    hardOpeningVoteScale: hard ? 1 : null,
    publishOpeningClears: hard,
    fakeOpeningClearShare: hard ? hardMafiaClearShare : 0,
    assumedFakeOpeningClearShare: hard ? .5 : null,
    onAdvice: onAdvice,
    onPairedAdvice: onPairedAdvice,
    task2: task2,
    perfectHint: perfectHint,
    onAdviceDetail: onAdviceDetail,
    onAnnouncement: onAnnouncement,
    onGotcha: onGotcha,
    onPrison: onPrison,
    onHintState: onHintState,
    onTactics: onTactics,
  );
}

/// Plays one simulated match with one of the seven named judges, inside its
/// level's bots (D-117), exactly as in the T2-RUN-02 experiments.
/// [smartMafia] uses the reviewer's smart Mafia (S100); otherwise Task 1.
Match playJudge(
  int seed,
  JudgeId judge, {
  bool smartMafia = false,
  void Function(Match, List<int>, List<double>, bool)? onHintState,
  void Function(bool first, bool correct)? onAdviceDetail,

  /// J2: the smarter bots in every level, and Codefather tuned for them.
  bool smartBots = false,
}) {
  final base = (smartMafia ? Task2Options.reviewerSmart : const Task2Options())
      .copyWith(smartVotes: smartBots);
  Match play(PlayableLevel level, Task2Options o) => playLevel(
    seed,
    level,
    task2: o,
    onHintState: onHintState,
    onAdviceDetail: onAdviceDetail,
  );
  return switch (judge) {
    JudgeId.blind => play(PlayableLevel.dumb, base),
    JudgeId.rookie => play(PlayableLevel.easy, base),
    JudgeId.mentor => play(PlayableLevel.medium, base),
    JudgeId.boss => play(PlayableLevel.hard, base),
    JudgeId.scout => play(
      PlayableLevel.easy,
      _with(base, JudgeAlgo.easy2, scoutWeights),
    ),
    JudgeId.informant => play(
      PlayableLevel.medium,
      _with(base, JudgeAlgo.medium2, informantWeights),
    ),
    JudgeId.codefather => play(
      PlayableLevel.hard,
      base.copyWith(
        judge: smartBots ? codefatherJ2Params : codefatherParams,
        openingEveryHint: true,
        openingAnnouncement: true,
      ),
    ),
  };
}

Task2Options _with(Task2Options b, JudgeAlgo algo, List<double> w) =>
    Task2Options(
      mafiaFollowInnocent: b.mafiaFollowInnocent,
      teammateAdvice: b.teammateAdvice,
      judgeAlgo: algo,
      judgeWeights: w,
      smartVotes: b.smartVotes,
      cunning: b.cunning,
    );
