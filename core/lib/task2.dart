import 'cunning.dart' show CunningParams;
import 'easy.dart';
import 'reverse_plan.dart' show ReverseParams;
import 'style_mix.dart' show MixOptions;

/// Task 2 experiment settings. Every default reproduces Task 1 exactly.

/// What the other Mafia do on a day when the public advice names a teammate.
enum TeammateAdvice {
  /// Task 1: Mafia ballots stay random.
  random,

  /// Vote with the advice against the teammate.
  sacrifice,

  /// All living Mafia vote together for one innocent to split the vote.
  protect,
}

/// How the Mafia speak.
enum MafiaSpeech {
  /// Task 1: each Mafia member accuses an innocent 20% of days.
  normal,

  /// The lowest living Mafia seat claims Detective every day and names an
  /// innocent as Mafia. The other members keep the normal 20%.
  fakeDetective,

  /// Mafia never make a claim.
  silent,
}

/// Which public evidence the Hard judge may use (A01 point 4).
enum HardEvidence { both, speechOnly, votesOnly }

/// Likelihood constants of the Hard judge. Defaults are the Task 1 values.
class HardParams {
  final double claimMafiaOnMafia; // a Mafia claimant names a teammate
  final double claimMafiaOnInnocent; // a Mafia claimant names an innocent
  final double detectorTrue; // an innocent claimant names a Mafia member
  final double detectorFalse; // an innocent claimant names an innocent
  final double followRatio; // P(follow | Mafia) / P(follow | innocent)
  final double dissentRatio; // P(dissent | Mafia) / P(dissent | innocent)
  final double ordinaryInformed; // modelled share of informed ordinary votes
  final double openingVoteScale;
  final double openingNoise;
  final double threshold; // announcement threshold per suspect

  /// J2: likelihood factor of a public accusation or ordinary vote by one
  /// member of a candidate Mafia team against another member (the smart
  /// bots' Mafia never do it). 1 = not used. Kept out of [values] so the
  /// earlier Hill Climbing runs stay reproducible.
  final double teammatePair;

  /// J3: share of days on which a Mafia member makes a claim, in the speech
  /// model (the simulator's Task 1 value is 0.2). Out of [values], like
  /// [teammatePair].
  final double mafiaClaimRate;

  /// J3 (experimental): likelihood factor per pair of team members who
  /// voted for the same player on a free day. 1 = not used.
  final double coVoteFactor;

  const HardParams({
    this.claimMafiaOnMafia = .02,
    this.claimMafiaOnInnocent = 12.0,
    this.detectorTrue = 40,
    this.detectorFalse = .08,
    this.followRatio = .10 / .98,
    this.dissentRatio = .90 / .02,
    this.ordinaryInformed = .9,
    this.openingVoteScale = 1,
    this.openingNoise = .002,
    this.threshold = .95,
    this.teammatePair = 1,
    this.mafiaClaimRate = .2,
    this.coVoteFactor = 1,
  });

  HardParams withCoVote(double f) => HardParams(
    claimMafiaOnMafia: claimMafiaOnMafia,
    claimMafiaOnInnocent: claimMafiaOnInnocent,
    detectorTrue: detectorTrue,
    detectorFalse: detectorFalse,
    followRatio: followRatio,
    dissentRatio: dissentRatio,
    ordinaryInformed: ordinaryInformed,
    openingVoteScale: openingVoteScale,
    openingNoise: openingNoise,
    threshold: threshold,
    teammatePair: teammatePair,
    mafiaClaimRate: mafiaClaimRate,
    coVoteFactor: f,
  );

  HardParams withTeammatePair(double factor) => HardParams.fromValues(
    values,
    teammatePair: factor,
    mafiaClaimRate: mafiaClaimRate,
  );

  HardParams withClaimRate(double rate) => HardParams.fromValues(
    values,
    teammatePair: teammatePair,
    mafiaClaimRate: rate,
  );

  static const names = [
    'claimMafiaOnMafia',
    'claimMafiaOnInnocent',
    'detectorTrue',
    'detectorFalse',
    'followRatio',
    'dissentRatio',
    'ordinaryInformed',
    'openingVoteScale',
    'openingNoise',
    'threshold',
  ];

  List<double> get values => [
    claimMafiaOnMafia,
    claimMafiaOnInnocent,
    detectorTrue,
    detectorFalse,
    followRatio,
    dissentRatio,
    ordinaryInformed,
    openingVoteScale,
    openingNoise,
    threshold,
  ];

  factory HardParams.fromValues(
    List<double> v, {
    double teammatePair = 1,
    double mafiaClaimRate = .2,
  }) => HardParams(
    claimMafiaOnMafia: v[0],
    claimMafiaOnInnocent: v[1],
    detectorTrue: v[2],
    detectorFalse: v[3],
    followRatio: v[4],
    dissentRatio: v[5],
    ordinaryInformed: v[6],
    openingVoteScale: v[7],
    openingNoise: v[8],
    threshold: v[9],
    teammatePair: teammatePair,
    mafiaClaimRate: mafiaClaimRate,
  );

  @override
  String toString() => [
    for (var i = 0; i < names.length; i++)
      '${names[i]}=${values[i].toStringAsPrecision(6)}',
  ].join(' ');
}

/// Settings for the Task 2 room rules (A07, V01, V05, V06, د-10, ج-11).
class NewRules {
  /// Gotcha: every remaining Mafia member must reach this suspicion.
  final double gotchaThreshold;

  /// How much the judge's accusation adds to a bot's own suspicion (ج-11).
  final double accusationBoost;

  /// A bot approves jailing when its suspicion plus the boost reaches this.
  final double approveAt;

  const NewRules({
    this.gotchaThreshold = .95,
    this.accusationBoost = .30,
    this.approveAt = .50,
  });
}

/// Which algorithm gives the hint, independent of the level's bots
/// (P02-01b probes). Null keeps the level's own Task 1 judge.
enum JudgeAlgo { easyRules, csp, bayes, easy2, medium2 }

class Task2Options {
  /// Share of Mafia ballots that follow advice naming an innocent.
  /// 0 keeps the Task 1 random Mafia vote.
  final double mafiaFollowInnocent;
  final TeammateAdvice teammateAdvice;
  final MafiaSpeech mafiaSpeech;

  /// Share of innocents who ignore the advice and keep their own ballot.
  final double innocentIgnore;

  /// Share of innocent ballots replaced by a random legal vote, every day.
  final double innocentWrongVote;
  final HardEvidence hardEvidence;

  /// Parameters of the Hard judge only. Bots keep the defaults.
  final HardParams judge;

  /// Null keeps the Task 1 rules.
  final NewRules? newRules;

  /// Null keeps the level's own judge. Used inside the Easy and Medium
  /// levels only; the Hard level changes its judge through [judge].
  final JudgeAlgo? judgeAlgo;

  /// Rule points used when [judgeAlgo] is [JudgeAlgo.easyRules].
  final EasyRules easy;

  /// Weights of the new Easy or new Medium judge; empty = their defaults.
  final List<double> judgeWeights;

  /// J1: the Hard judge uses its speech model on every hint, not only the
  /// first one. False keeps the T2-RUN-02 behaviour.
  final bool openingEveryHint;

  /// J1: the Hard judge announces from the speech model's probabilities.
  final bool openingAnnouncement;

  /// J2 (Ahmed, 9 December): smarter bots in every level. On a day without
  /// a hint each bot says it suspects, and then votes against, one of its
  /// three top suspects (a bigger suspicion = a bigger chance); a Mafia bot
  /// does the same among innocents only, so it never accuses or votes
  /// against a teammate. Hint days are unchanged. False keeps every earlier
  /// result.
  final bool smartVotes;

  /// J3: the cunning Mafia and the doubting village (with [smartVotes]).
  /// Null keeps J2.
  final CunningParams? cunning;

  /// J4: Codefather reads the Mafia's planning in reverse (Hard level).
  /// Null keeps the J1 speech model.
  final ReverseParams? reverse;

  /// J4: weight of the J1 speech model's log-likelihood added to reverse
  /// planning (0 = reverse planning alone).
  final double reverseSpeech;

  /// J4 quick fix: the share of Mafia fake clears the Hard judge assumes.
  /// Null keeps the level's value (0.5); the cunning Mafia never fake one.
  final double? assumedFakeClears;

  /// J5: the judge keeps several Mafia styles at once (lib/style_mix.dart)
  /// instead of [reverse]'s one; used where [reverse] would be (Codefather
  /// in the Hard level, Informant's planner). Null keeps J4.
  final MixOptions? mix;

  const Task2Options({
    this.mafiaFollowInnocent = 0,
    this.teammateAdvice = TeammateAdvice.random,
    this.mafiaSpeech = MafiaSpeech.normal,
    this.innocentIgnore = 0,
    this.innocentWrongVote = 0,
    this.hardEvidence = HardEvidence.both,
    this.judge = const HardParams(),
    this.newRules,
    this.judgeAlgo,
    this.easy = const EasyRules(0, 2, 8),
    this.judgeWeights = const [],
    this.openingEveryHint = false,
    this.openingAnnouncement = false,
    this.smartVotes = false,
    this.cunning,
    this.reverse,
    this.reverseSpeech = 0,
    this.assumedFakeClears,
    this.mix,
  });

  /// The reviewer's smart Mafia: follow all advice unless it names oneself.
  static const reviewerSmart = Task2Options(
    mafiaFollowInnocent: 1,
    teammateAdvice: TeammateAdvice.sacrifice,
  );

  Task2Options copyWith({
    double? mafiaFollowInnocent,
    TeammateAdvice? teammateAdvice,
    MafiaSpeech? mafiaSpeech,
    double? innocentIgnore,
    double? innocentWrongVote,
    HardEvidence? hardEvidence,
    HardParams? judge,
    NewRules? newRules,
    bool clearNewRules = false,
    JudgeAlgo? judgeAlgo,
    bool? openingEveryHint,
    bool? openingAnnouncement,
    bool? smartVotes,
    CunningParams? cunning,
    ReverseParams? reverse,
    double? reverseSpeech,
    double? assumedFakeClears,
    MixOptions? mix,
  }) => Task2Options(
    mafiaFollowInnocent: mafiaFollowInnocent ?? this.mafiaFollowInnocent,
    teammateAdvice: teammateAdvice ?? this.teammateAdvice,
    mafiaSpeech: mafiaSpeech ?? this.mafiaSpeech,
    innocentIgnore: innocentIgnore ?? this.innocentIgnore,
    innocentWrongVote: innocentWrongVote ?? this.innocentWrongVote,
    hardEvidence: hardEvidence ?? this.hardEvidence,
    judge: judge ?? this.judge,
    newRules: clearNewRules ? null : newRules ?? this.newRules,
    judgeAlgo: judgeAlgo ?? this.judgeAlgo,
    easy: easy,
    judgeWeights: judgeWeights,
    openingEveryHint: openingEveryHint ?? this.openingEveryHint,
    openingAnnouncement: openingAnnouncement ?? this.openingAnnouncement,
    smartVotes: smartVotes ?? this.smartVotes,
    cunning: cunning ?? this.cunning,
    reverse: reverse ?? this.reverse,
    reverseSpeech: reverseSpeech ?? this.reverseSpeech,
    assumedFakeClears: assumedFakeClears ?? this.assumedFakeClears,
    mix: mix ?? this.mix,
  );
}
