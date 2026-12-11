/// The seven judges a live match can use (names decided 6–9 December).
///
/// Each judge reads only public events and returns a suspicion value in
/// [0, 1] for every living seat, the seat it names, and at most once per
/// match an announcement («مسكتكم») when every remaining Mafia member
/// reaches its threshold. The announcement is only computed inside
/// [JudgeAdvisor.advise], so it always follows a player's question.
library;

import 'dart:math';

import 'easy.dart';
import 'hard.dart';
import 'hard_opening.dart';
import 'judge.dart';
import 'cunning.dart' show CunningParams;
import 'medium.dart';
import 'reverse_plan.dart';
import 'style_mix.dart';
import 'task2.dart';
import 'task2_judges.dart';

enum JudgeLevel { easy, medium, hard }

enum JudgeId {
  /// The dumb baseline. Outside the game; experiments only.
  blind('Blind', 'الأعمى', null, baseline: true),

  /// Task 1 judges, frozen.
  rookie('Rookie', 'الصبي', JudgeLevel.easy),
  mentor('Mentor', 'المعلّم', JudgeLevel.medium),
  boss('Boss', 'الكبير', JudgeLevel.hard),

  /// Task 2 judges, tuned against the smart Mafia (T2-RUN-02).
  scout('Scout', 'الكشّاف', JudgeLevel.easy),
  informant('Informant', 'المخبر', JudgeLevel.medium),
  codefather('Codefather', 'الكود فاذر', JudgeLevel.hard);

  final String english, arabic;
  final JudgeLevel? level;
  final bool baseline;
  const JudgeId(this.english, this.arabic, this.level, {this.baseline = false});

  /// Judges a host may pick in a room: the three judges tuned against the
  /// cunning Mafia (Informant and Codefather since 10 December, Scout added
  /// on 11 December after Goal J5). Blind and the frozen Task 1 judges stay
  /// for the experiments screen only.
  static const inGame = [scout, informant, codefather];
  static List<JudgeId> get playable => inGame;
}

/// Tuned weights from `results/task2/hill_*_best.txt` (T2-RUN-02).
const scoutWeights = [4.0, 0.0, 8.0, 8.0, 0.0, 0.0, -4.0, 1.0];
const informantWeights = [5.0, -2.0, -6.0, 2.5, -7.5, 2.0, 0.0];

/// Informant after Goal J2 (8 weights; the last one is the teammate-pair
/// penalty), tuned on set X against the smart Mafia on the smarter bots,
/// aiming at about 85% (Ahmed, 9 December): 84.93% on set X
/// (results/j2/hill_informantJ2_best.txt).
const informantJ2Weights = [5.0, -2.0, -6.0, 2.5, -7.5, 4.0, 0.0, -4.0];

/// Scout J4 (Goal J4, 10 weights: the last two are silence and few
/// accusers), tuned on set T3 against the cunning Mafia to sit 10 points
/// above Blind: 23.93% on T3 (results/j4/scout_final_best.txt).
const scoutJ4Weights = [4.0, 0.0, 8.0, 8.0, 20.0, 0.0, -4.0, 4.0, 0.5, -4.0];

/// Codefather as measured in T2-RUN-02 (kept for the record).
const codefatherT2Params = HardParams(
  claimMafiaOnMafia: .02,
  claimMafiaOnInnocent: 18,
  detectorTrue: 40,
  detectorFalse: .02,
  followRatio: 1,
  dissentRatio: 1,
  ordinaryInformed: .5,
  openingVoteScale: .0371628,
  openingNoise: .003,
  threshold: .74, // Ahmed chose 74% (F1, 9 December).
);

/// Codefather after Goal J1: the speech model on every hint and for the
/// announcement; openingVoteScale and openingNoise tuned on set V
/// (results/j1/hill_codefatherJ1_best.txt).
const codefatherParams = HardParams(
  claimMafiaOnMafia: .02,
  claimMafiaOnInnocent: 18,
  detectorTrue: 40,
  detectorFalse: .02,
  followRatio: 1,
  dissentRatio: 1,
  ordinaryInformed: .5,
  openingVoteScale: .0743256,
  openingNoise: .0015,
  threshold: .74,
);

/// Codefather after Goal J2, for the smarter bots (Task2Options.smartVotes):
/// the J1 model plus the teammate-pair evidence (a Mafia bot never accuses
/// or votes against a teammate), tuned on set X
/// (results/j2/hill_codefatherJ2_best.txt).
const codefatherJ2Params = HardParams(
  claimMafiaOnMafia: .02,
  claimMafiaOnInnocent: 18,
  detectorTrue: 40,
  detectorFalse: .02,
  followRatio: 1,
  dissentRatio: 1,
  ordinaryInformed: .5,
  openingVoteScale: .0743256,
  openingNoise: .0015,
  threshold: .74,
  teammatePair: .1,
);

/// Codefather after Goal J3, against the cunning Mafia: the J2 model with
/// teammatePair 0.05, the Mafia claim rate of the speech model at 0.1 and
/// the co-vote evidence at 4, tuned on set T3 (rounds A and B) (results/j3/hill_codefatherJ3_best.txt).
const codefatherJ3Params = HardParams(
  claimMafiaOnMafia: .02,
  claimMafiaOnInnocent: 18,
  detectorTrue: 40,
  detectorFalse: .02,
  followRatio: 1,
  dissentRatio: 1,
  ordinaryInformed: .5,
  openingVoteScale: .0743256,
  openingNoise: .0015,
  threshold: .74,
  teammatePair: .05,
  mafiaClaimRate: .1,
  coVoteFactor: 4,
);

/// Codefather's «مسكتكم» threshold in the room with the smarter bots:
/// Ahmed picked 99.99% from the J2 table (about 19% of matches, no innocent
/// accused on 20,000 tuning starts), replacing 74% in the app, and kept it
/// after Goal J4 (Codefather J4: 34.5% of matches, no innocent accused on
/// 10,000 starts of set T3; results/j4/gotcha_T3_10000.csv).
const codefatherRoomGotcha = .9999;

/// Codefather J4 (Goal J4): reverse planning with the Mafia style it
/// learned from 1,000 training matches of set T3 (results/j4/
/// fit_style_best.txt) and its own settings tuned there (results/j4/
/// hill_codefatherJ4_best.txt): 69.63% on T3 against the smart Mafia.
/// The arms race ended on the J3 Mafia (the app's bots), so this is the
/// style it learned from them.
const codefatherJ4Reverse = ReverseParams(
  threat: 2,
  nightTemp: .05,
  dayTemp: .04,
  claimCost: .4,
  busRate: .9,
  focusRate: .1,
  stray: .05,
  scale: 2,
  noise: .0015,
);

/// Informant J4 (Goal J4, 13 weights; the last one weighs the playbook day
/// score of [Medium2Judge]), tuned on set T3 against the cunning Mafia as
/// high as it goes: 34.63% on T3 (results/j4/informant_final_best.txt).
const informantJ4Weights = [
  9.0, -2.0, -6.0, -1.5, -3.5, -4.5, 1.0, -3.0, //
  0.0, 0.0, 0.0, 0.0, 4.0,
];

/// Informant J4's planner: Codefather J4's learned style without the
/// sharper scale (as in the experiments, bin/j4_experiments.dart `weak`).
const informantJ4Reverse = ReverseParams(
  threat: 2,
  nightTemp: .05,
  dayTemp: .04,
  claimCost: .4,
  busRate: .9,
  focusRate: .1,
  stray: .05,
  scale: 1,
  noise: .0015,
);

/// Scout J5 (Goal J5, 13 weights: J4's ten plus named by a revealed Mafia
/// member, named a revealed Mafia member, voted with one on a free day),
/// tuned on the gym's seven styles under the room rules: 48.33% on T3
/// (results/j5/hill_scoutJ5_best.txt).
const scoutJ5Weights = [
  4.0, 0.0, 8.0, 8.0, 12.0, 0.0, -4.0, 8.0, 0.5, -4.0, //
  -8.0, -12.0, 4.0,
];

/// Informant J5 (Goal J5): J4's weights with the teammate-pair penalty
/// dropped and the playbook day score at 7, read through [informantJ5Mix]:
/// 63.90% on T3 (results/j5/hill_informantJ5_best.txt), 63.61% over the 13
/// styles of the final set F5.
const informantJ5Weights = [
  9.0, -2.0, -6.0, -1.5, -3.5, -4.5, 1.0, 0.0, //
  0.0, 0.0, 0.0, 0.0, 7.0,
];

/// The five Mafia styles Codefather J5 keeps (learned on T3,
/// results/j5/mix_styles.txt), each keeping at least 1.25% of moves
/// unexplained: trained, no sacrifice, noisy, accuses a teammate 20%, the
/// J2 bots.
const codefatherJ5Styles = [
  ReverseParams(
    threat: 2,
    nightTemp: .05,
    dayTemp: .04,
    claimCost: .4,
    busRate: .88,
    focusRate: .1,
    stray: .0125,
    noise: .0015,
  ),
  ReverseParams(
    threat: 2,
    nightTemp: .05,
    dayTemp: .04,
    claimCost: .4,
    busRate: .18,
    focusRate: .1,
    stray: .0125,
    noise: .0015,
  ),
  ReverseParams(
    threat: 1.2208,
    nightTemp: .7813,
    dayTemp: .4,
    claimCost: .25,
    busRate: .88,
    focusRate: .1,
    stray: .0125,
    noise: .0015,
  ),
  ReverseParams(
    threat: 2,
    nightTemp: .025,
    dayTemp: .08,
    claimCost: .4,
    busRate: .9,
    focusRate: .1,
    stray: .0125,
    noise: .0015,
    sellRate: .2,
  ),
  ReverseParams(
    threat: .125,
    nightTemp: 3.2,
    dayTemp: .04,
    claimCost: 1.6,
    busRate: .18,
    focusRate: 0,
    stray: .3125,
    noise: .0015,
  ),
];

/// Codefather J5 (Goal J5): the five styles with equal trust, a quarter
/// of the "each member its own style" reading, scale 2, tuned on the gym
/// (results/j5/hill_codefatherJ5_best.txt; 74.61% on T3 1,000 per style).
/// «مسكتكم» needs the mix at 99.99%, every style alone at 99% or more, and
/// the J3 model at its top too.
const codefatherJ5Mix = MixOptions(
  styles: codefatherJ5Styles,
  memberMix: .25,
  scale: 2,
  styleCheck: true,
  oldModelCheck: true,
  styleFloor: .99,
);

/// The mix Informant J5 was tuned and measured with: the same five styles
/// before Codefather's tuning (each keeps at least 5% of moves unexplained,
/// the whole team reads one style).
final informantJ5Mix = MixOptions(
  styles: [
    for (final s in codefatherJ5Styles)
      ReverseParams.fromValues([...s.values]..[6] = max(s.stray, .05)),
  ],
  scale: 2,
);

/// The village's notes the bots keep (the app's bots: no extra weight for
/// a dead accuser, lib/room/bot_brain.dart).
const _appVillage = CunningParams(deadAccuse: 1);

/// Task 1 Hard: Task 1 constants, Gotcha at 95% (FU-10).
const bossParams = HardParams();

class JudgeAdvice {
  /// The seat the judge names, or null if nobody is alive to name.
  final int? target;

  /// Suspicion in [0, 1] for every living seat. For the Bayesian judges it
  /// is the posterior probability of being Mafia; for the rule and team
  /// judges it is a relative score (see [JudgeAdvisor]).
  final Map<int, double> suspicion;

  /// Non-empty only on the single «مسكتكم» announcement.
  final List<int> announced;
  const JudgeAdvice(this.target, this.suspicion, this.announced);

  double get targetSuspicion => target == null ? 0 : suspicion[target]!;
}

class JudgeAdvisor {
  final JudgeId id;
  final int seats, mafiaCount;
  final Random random;
  final MediumJudge _teams;
  bool announced = false;

  /// Speech model settings of Codefather: the last day on which the
  /// Detective publishes clears and the assumed share of fake clears by the
  /// Mafia. The defaults are the simulator's Hard level (D-117); the match
  /// logic must give the bots the same speech for the model to fit.
  final int? clearsThroughDay;
  final double fakeClearShare;

  /// J2: the match has the smarter bots, so Codefather uses
  /// [codefatherJ2Params] and the accusation/vote pairs given to [advise].
  /// Since J4 Codefather reads the bots' planning in reverse instead, and
  /// Scout and Informant use their J4 weights ([scoutJ4Weights],
  /// [informantJ4Weights] with its own planner).
  final bool smartBots;

  /// Codefather J5's mix of styles, kept for the match (it caches the
  /// village's notes of past days). J5 replaced J4's single planner.
  StyleMix? _planner;

  /// Informant J5's mix (the same styles), kept for the match.
  StyleMix? _informantPlanner;

  /// J5-4: the confirmations of the last Codefather advice, checked by
  /// [_announce] ((b) each style alone, (c) the old J3 model).
  bool Function(List<int> suspects, List<int> living)? _confirm;

  JudgeAdvisor(
    this.id, {
    this.seats = 15,
    this.mafiaCount = 3,
    int seed = 0,
    this.clearsThroughDay = 3,
    this.fakeClearShare = .5,
    this.smartBots = false,
  }) : random = Random(seed),
       _teams = MediumJudge(seats, mafiaCount);

  /// The announcement threshold per remaining Mafia member, or null if this
  /// judge never announces (only the Bayesian Hard judges do).
  double? get threshold => switch (id) {
    JudgeId.boss => bossParams.threshold,
    JudgeId.codefather =>
      smartBots ? codefatherRoomGotcha : _codefather.threshold,
    _ => null,
  };

  HardParams get _codefather =>
      smartBots ? codefatherJ3Params : codefatherParams;

  JudgeAdvice advise(
    List<Event> events,
    List<int> living, {
    List<double>? ordinaryWeights,
    Iterable<(int, int)> pairs = const [],
    Iterable<(int, int)> coVotes = const [],
  }) {
    final public = events.where((e) => e.visibility == 'ALL').toList();
    final order = [...living]..sort();
    if (order.isEmpty) return const JudgeAdvice(null, {}, []);
    final weights = ordinaryWeights ?? List.filled(seats + 1, 0.0);
    Map<int, double> suspicion;
    int target;
    switch (id) {
      case JudgeId.blind:
        final judge = Judge(seats, mafiaCount, Policy.simpleBaseline);
        public.forEach(judge.observe);
        suspicion = {for (final s in order) s: judge.scores[s]};
        // Half of its hints are random, as in the experiments (D-132).
        target = random.nextBool()
            ? order[random.nextInt(order.length)]
            : _best(order, suspicion);
      case JudgeId.rookie:
        final points = const EasyRules(0, 2, 8).suspicionPoints(public, order);
        suspicion = _relative(order, {
          for (final s in order) s: points[s]!.toDouble(),
        });
        target = const EasyRules(0, 2, 8).recommend(public, order);
      case JudgeId.scout:
        final judge = Easy2Judge(smartBots ? scoutJ5Weights : scoutWeights);
        suspicion = _relative(order, judge.points(public, order));
        target = judge.recommend(public, order);
      case JudgeId.mentor:
        final feasible = _teams.feasible(public);
        suspicion = _teamShare(order, feasible);
        // Task 1 Medium as played: no bonus for votes against the hint.
        target = _teams.recommend(public, order, feasible, hintVoteBonus: 0);
      case JudgeId.informant:
        final feasible = _teams.feasible(public);
        suspicion = _teamShare(order, feasible);
        target =
            Medium2Judge(
              smartBots ? informantJ5Weights : informantWeights,
              const Easy2Judge(Easy2Judge.defaults),
            ).recommend(
              public,
              order,
              feasible,
              weights,
              pairs: smartBots ? pairs : const [],
              planner: smartBots
                  ? _informantPlanner ??= StyleMix(
                      informantJ5Mix,
                      _appVillage,
                      clearsThroughDay: clearsThroughDay,
                      revealRoles: true,
                    )
                  : null,
            );
      case JudgeId.boss:
        final feasible = _teams.feasible(public);
        final p = hardPosterior(seats, feasible, public, params: bossParams);
        suspicion = {for (final s in order) s: p[s]};
        target = _best(order, suspicion);
      case JudgeId.codefather when smartBots:
        // J5: a mix of five learned styles (results/j5). Room rules reveal
        // roles.
        final feasible = _teams.feasible(public);
        final mix = _planner ??= StyleMix(
          codefatherJ5Mix,
          _appVillage,
          clearsThroughDay: clearsThroughDay,
          revealRoles: true,
        );
        final raw = mix.scores(public, feasible);
        _confirm = (suspects, living) {
          for (final s in mix.componentScores) {
            if (!topAre(
              suspects,
              living,
              s,
              floor: codefatherJ5Mix.styleFloor,
            )) {
              return false;
            }
          }
          // The J3 model, as the simulator's Hard level reads it (no fake
          // clears by the cunning Mafia).
          final old = hardOpeningScores(
            seats,
            feasible,
            public,
            weights,
            voteScale: codefatherJ3Params.openingVoteScale,
            noise: codefatherJ3Params.openingNoise,
            publishClearsThroughDay: clearsThroughDay,
            fakeClearShare: 0,
            pairs: pairs,
            pairFactor: codefatherJ3Params.teammatePair,
            mafiaClaimRate: codefatherJ3Params.mafiaClaimRate,
            coVotes: coVotes,
            coVoteFactor: codefatherJ3Params.coVoteFactor,
          );
          return topAre(suspects, living, old);
        };
        if (raw.any((x) => x > 0)) {
          suspicion = {for (final s in order) s: min(1, raw[s])};
        } else {
          // No team fits the log (it should not happen): the posterior.
          final p = hardPosterior(seats, feasible, public);
          suspicion = {for (final s in order) s: p[s]};
        }
        target = _best(order, suspicion);
      case JudgeId.codefather:
        // J1: the speech model on every hint (results/j1).
        final feasible = _teams.feasible(public);
        final raw = hardOpeningScores(
          seats,
          feasible,
          public,
          weights,
          voteScale: _codefather.openingVoteScale,
          noise: _codefather.openingNoise,
          publishClearsThroughDay: clearsThroughDay,
          fakeClearShare: fakeClearShare,
          pairs: smartBots ? pairs : const [],
          pairFactor: _codefather.teammatePair,
          mafiaClaimRate: _codefather.mafiaClaimRate,
          coVotes: smartBots ? coVotes : const [],
          coVoteFactor: _codefather.coVoteFactor,
        );
        final total = raw.fold(0.0, (a, b) => a + b) / mafiaCount;
        if (total > 0 && total.isFinite) {
          suspicion = {for (final s in order) s: min(1, raw[s] / total)};
        } else {
          // The speech model needs one speech event per living player per
          // day (as the simulator logs). Without it, use the posterior.
          final p = hardPosterior(
            seats,
            feasible,
            public,
            params: _codefather,
            ordinaryVoteWeights: weights,
          );
          suspicion = {for (final s in order) s: p[s]};
        }
        target = _best(order, suspicion);
    }
    return JudgeAdvice(target, suspicion, _announce(public, order, suspicion));
  }

  List<int> _announce(
    List<Event> public,
    List<int> order,
    Map<int, double> suspicion,
  ) {
    final t = threshold;
    if (t == null || announced) return const [];
    final remaining =
        mafiaCount -
        public
            .where((e) => e.type == 'ROLE_REVEAL' && e.result == 'MAFIA')
            .length;
    final suspects = [
      for (final s in order)
        if (suspicion[s]! >= t - 1e-12) s,
    ];
    if (remaining <= 0 || suspects.length != remaining) return const [];
    final confirm = _confirm;
    if (id == JudgeId.codefather && smartBots && confirm != null) {
      if (!confirm(suspects, order)) return const [];
    }
    announced = true;
    return suspects;
  }

  static int _best(List<int> order, Map<int, double> s) =>
      order.reduce((a, b) => s[b]! > s[a]! ? b : a);

  /// Rule points mapped to [0, 1]: the lowest living score is 0 and the
  /// highest is 1 (all equal = 0).
  static Map<int, double> _relative(List<int> order, Map<int, double> p) {
    final lo = order.map((s) => p[s]!).reduce(min);
    final hi = order.map((s) => p[s]!).reduce(max);
    return {for (final s in order) s: hi == lo ? 0 : (p[s]! - lo) / (hi - lo)};
  }

  /// Share of the rule-allowed Mafia teams that contain each seat.
  static Map<int, double> _teamShare(
    List<int> order,
    List<List<int>> feasible,
  ) {
    if (feasible.isEmpty) return {for (final s in order) s: 0};
    return {
      for (final s in order)
        s: feasible.where((t) => t.contains(s)).length / feasible.length,
    };
  }
}
