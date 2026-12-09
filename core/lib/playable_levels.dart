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
  );
}

/// Plays one simulated match with one of the seven named judges, inside its
/// level's bots (D-117), exactly as in the T2-RUN-02 experiments.
/// [smartMafia] uses the reviewer's smart Mafia (S100); otherwise Task 1.
Match playJudge(int seed, JudgeId judge, {bool smartMafia = false}) {
  final base = smartMafia ? Task2Options.reviewerSmart : const Task2Options();
  return switch (judge) {
    JudgeId.blind => playLevel(seed, PlayableLevel.dumb, task2: base),
    JudgeId.rookie => playLevel(seed, PlayableLevel.easy, task2: base),
    JudgeId.mentor => playLevel(seed, PlayableLevel.medium, task2: base),
    JudgeId.boss => playLevel(seed, PlayableLevel.hard, task2: base),
    JudgeId.scout => playLevel(
      seed,
      PlayableLevel.easy,
      task2: _with(base, JudgeAlgo.easy2, scoutWeights),
    ),
    JudgeId.informant => playLevel(
      seed,
      PlayableLevel.medium,
      task2: _with(base, JudgeAlgo.medium2, informantWeights),
    ),
    JudgeId.codefather => playLevel(
      seed,
      PlayableLevel.hard,
      task2: base.copyWith(judge: codefatherParams),
    ),
  };
}

Task2Options _with(Task2Options b, JudgeAlgo algo, List<double> w) =>
    Task2Options(
      mafiaFollowInnocent: b.mafiaFollowInnocent,
      teammateAdvice: b.teammateAdvice,
      judgeAlgo: algo,
      judgeWeights: w,
    );
