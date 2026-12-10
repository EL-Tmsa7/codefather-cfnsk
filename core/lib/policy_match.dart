import 'dart:math';

import 'judge.dart';
import 'match.dart';
import 'reverse_plan.dart';
import 'style_mix.dart';
import 'easy.dart';
import 'medium.dart';
import 'hard.dart';
import 'hard_opening.dart';
import 'bot_memory.dart';
import 'cunning.dart';
import 'task2.dart';
import 'task2_judges.dart';

/// The J2 bots' notes are the plain posterior: the cunning village's notes
/// with no extra weight for a dead accuser.
const _plainVillage = CunningParams(deadAccuse: 1);

/// One independent stream for speech and one for advice, separate from the engine.
Match runPolicyMatch(
  int seed,
  Policy policy, {
  bool perfectHint = false,
  bool useHintVotes = true,
  bool easyFirstHint = false,
  Policy? comparisonBaseline,
  bool compareClaimPatterns = false,
  double baselineRandomShare = 0,
  bool enableAnnouncement = false,
  bool independentBotVotes = false,
  bool silentJudge = false,
  double informedVoteShare = 1,
  double nearVoteBand = 0,
  bool useOrdinaryVotes = false,
  int mediumHintVoteBonus = 32,
  bool useActualVoteTarget = false,
  bool usePublicOrdinaryVotes = false,
  bool preferAnnouncedTarget = false,
  double? hardOpeningVoteScale,
  double hardOpeningNoise = .002,
  bool publishOpeningClears = false,
  double fakeOpeningClearShare = 0,
  double? assumedFakeOpeningClearShare,
  void Function(bool baselineCorrect, bool candidateCorrect)?
  onHardOpeningComparison,
  void Function(bool, bool, bool)? onSilentHardComparison,
  void Function(bool)? onAnnouncement,
  int firstHintDay = 3,
  EasyRules? easyRules,
  EasyRules? compareEasyRules,
  void Function(bool mediumCorrect, bool easyCorrect)? onEasyMediumComparison,
  void Function(int)? onHint,
  void Function(bool)? onAdvice,
  void Function(bool, bool)? onPairedAdvice,
  void Function(bool first, bool mediumCorrect, bool hardCorrect)?
  onJudgeComparison,
  void Function(List<List<int>>, Set<int>)? auditTeams,
  Task2Options task2 = const Task2Options(),
  void Function(bool first, bool correct)? onAdviceDetail,
  void Function(int round, List<int> accused, List<bool> mafia)? onGotcha,
  void Function(int accused, int jailed, int jailedMafia)? onPrison,
  void Function(
    Match game,
    List<int> living,
    List<double> ordinaryWeights,
    bool firstHint,
  )?
  onHintState,
  void Function(Map<String, int> tactics)? onTactics,
}) {
  if (comparisonBaseline != null &&
      comparisonBaseline != Policy.random &&
      comparisonBaseline != Policy.followsClaim &&
      comparisonBaseline != Policy.coordinated) {
    throw ArgumentError.value(comparisonBaseline, 'comparisonBaseline');
  }
  if (!(baselineRandomShare >= 0 && baselineRandomShare <= 1)) {
    throw ArgumentError.value(baselineRandomShare, 'baselineRandomShare');
  }
  if (informedVoteShare < 0 ||
      informedVoteShare > 1 ||
      !informedVoteShare.isFinite) {
    throw ArgumentError.value(informedVoteShare, 'informedVoteShare');
  }
  if (nearVoteBand < 0 || nearVoteBand > 1 || !nearVoteBand.isFinite) {
    throw ArgumentError.value(nearVoteBand, 'nearVoteBand');
  }
  if ((useOrdinaryVotes || onSilentHardComparison != null) &&
      (!silentJudge ||
          !independentBotVotes ||
          policy != Policy.hard ||
          nearVoteBand != 0)) {
    throw ArgumentError(
      'Ordinary vote evidence requires silent hard play with independent bots.',
    );
  }
  final game = Match.deal(15, 3, seed);
  final rules = task2.newRules;
  game.revealRoles = rules != null;
  final t2 = Random(seed ^ 0x2d2026);
  final params = task2.judge;
  final useClaims = task2.hardEvidence != HardEvidence.votesOnly;
  final useVotes = task2.hardEvidence != HardEvidence.speechOnly;
  final smartMafia =
      task2.mafiaFollowInnocent > 0 ||
      task2.teammateAdvice != TeammateAdvice.random;
  final speech = Random(seed ^ 8191);
  final fakeClears = Random(seed ^ 164921);
  final advice = Random(seed ^ 65521);
  final judgePolicy = comparisonBaseline ?? policy;
  final baselineChoice = baselineRandomShare > 0 ? Random(seed ^ 251641) : null;
  final voteTies = Random(seed ^ 104729);
  final voteChoices = Random(seed ^ 130363);
  final ordinaryWeights = List.filled(16, 0.0);
  final trackOrdinaryVotes =
      task2.judgeAlgo != null ||
      useOrdinaryVotes ||
      onSilentHardComparison != null ||
      usePublicOrdinaryVotes ||
      hardOpeningVoteScale != null ||
      onHardOpeningComparison != null ||
      onHintState != null;
  final announcedVoteTargets = <int, int>{};
  Map<int, num>? previousScores;
  final judge = Judge(15, 3, policy == Policy.hard ? Policy.random : policy);
  final medium = policy == Policy.medium || policy == Policy.hard
      ? MediumJudge(15, 3)
      : null;
  final altJudge = task2.judgeAlgo != null && policy != Policy.hard
      ? medium ?? MediumJudge(15, 3)
      : null;
  // J2 smarter bots (Task2Options.smartVotes).
  final smartTeams = task2.smartVotes ? (medium ?? MediumJudge(15, 3)) : null;
  // J3 cunning Mafia and doubting village (needs smartVotes).
  final cunning = task2.cunning == null || !task2.smartVotes
      ? null
      : (Cunning(task2.cunning!.forMatch(seed), seed)..deal(game));
  // J4: Codefather reads the Mafia's planning in reverse (Hard level);
  // null keeps the J1 speech model exactly.
  // J5: with [Task2Options.mix] it keeps several Mafia styles at once.
  final TeamModel? planner = task2.reverse == null
      ? null
      : task2.mix != null
      ? StyleMix(
          task2.mix!,
          task2.cunning ?? _plainVillage,
          clearsThroughDay: publishOpeningClears ? firstHintDay : null,
          revealRoles: game.revealRoles,
        )
      : ReversePlanner(
          task2.reverse!,
          task2.cunning ?? _plainVillage,
          clearsThroughDay: publishOpeningClears ? firstHintDay : null,
          revealRoles: game.revealRoles,
        );
  List<double> openingSpeech(
    List<List<int>> feasible,
    List<Event> events, {
    bool perTeam = false,
  }) => (perTeam ? hardOpeningTeamWeights : hardOpeningScores)(
    15,
    feasible,
    events,
    ordinaryWeights,
    voteScale:
        (hardOpeningVoteScale ?? 1) *
        params.openingVoteScale *
        (useVotes ? 1 : 0),
    noise: hardOpeningNoise * (params.openingNoise / .002),
    publishClearsThroughDay: publishOpeningClears ? firstHintDay : null,
    fakeClearShare:
        task2.assumedFakeClears ??
        assumedFakeOpeningClearShare ??
        fakeOpeningClearShare,
    useSpeech: useClaims,
    pairs: task2.smartVotes ? teamPairs(events) : const [],
    pairFactor: params.teammatePair,
    mafiaClaimRate: params.mafiaClaimRate,
    coVotes: task2.cunning != null ? teamCoVotes(events) : const [],
    coVoteFactor: params.coVoteFactor,
  );
  TeamModel? informantPlanner; // J4 Informant's night and pick counts
  List<double>? openingCache;
  var openingCacheKey = -1;
  List<double> openingRaw(List<List<int>> feasible, List<Event> events) {
    if (planner == null) return openingSpeech(feasible, events);
    if (openingCacheKey == events.length) return openingCache!;
    final extra = task2.reverseSpeech == 0
        ? null
        : [
            for (final w in openingSpeech(feasible, events, perTeam: true))
              task2.reverseSpeech * log(max(w, 1e-300)),
          ];
    openingCacheKey = events.length;
    return openingCache = planner.scores(events, feasible, extraLog: extra);
  }

  // J5-4: «مسكتكم» only when every confirmation agrees (MixOptions).
  bool gotchaConfirmed(
    List<int> suspects,
    List<int> living,
    List<List<int>> feasible,
    List<Event> events,
  ) {
    final mix = task2.mix;
    if (mix == null) return true;
    if (mix.styleCheck && planner is StyleMix) {
      openingRaw(feasible, events); // fills componentScores for these events
      for (final s in planner.componentScores) {
        if (!topAre(suspects, living, s, floor: mix.styleFloor)) return false;
      }
    }
    if (mix.oldModelCheck) {
      final raw = openingSpeech(feasible, events);
      if (!topAre(suspects, living, raw)) return false;
    }
    return true;
  }

  final smart = Random(seed ^ 0x5a4a32);
  final intention = <int, int>{};
  Map<int, double> villageNotes(List<int> living) {
    if (cunning != null) {
      return cunning.village(game.publicEvents.toList(), game.round, living);
    }
    final memory = botEvidence(game.publicEvents, game.round, Policy.hard);
    final p = hardPosterior(15, smartTeams!.feasible(memory), memory);
    return {for (final s in living) s: p[s]};
  }

  List<int> top3(List<int> pool, Map<int, double> notes) {
    final order = [...pool]..shuffle(smart);
    order.sort((a, b) => notes[b]!.compareTo(notes[a]!));
    return order.take(3).toList();
  }

  // Still among the three top suspects (ties count), so the bot keeps it.
  bool amongTop3(int want, List<int> pool, Map<int, double> notes) {
    if (!pool.contains(want)) return false;
    final values = [for (final s in pool) notes[s]!]
      ..sort((a, b) => b.compareTo(a));
    return notes[want]! >= values[min(2, values.length - 1)] - 1e-12;
  }

  int pickTop3(List<int> pool, Map<int, double> notes) {
    final top = top3(pool, notes);
    final total = top.fold(0.0, (a, s) => a + notes[s]!);
    if (!(total > 0)) return top[smart.nextInt(top.length)];
    var r = smart.nextDouble() * total;
    for (final s in top) {
      r -= notes[s]!;
      if (r <= 0) return s;
    }
    return top.last;
  }

  // A Mafia bot only ever names innocents (Ahmed: «ذكي ومخادع»).
  List<int> votePool(int voter, List<int> living) =>
      game.roles[voter] == Role.mafia
      ? living.where((p) => p != voter && game.roles[p] != Role.mafia).toList()
      : living.where((p) => p != voter).toList();

  List<int>? named;
  final accusations = <int, int>{};
  var observed = 0;
  var firstHint = true;
  void dayLogic(
    Match game,
    Map<int, int> ballots,
    int? detective,
    int? checked,
  ) {
    final prior = previousScores;
    if (prior != null) {
      previousScores = null;
      for (final event in game.publicEvents) {
        if (event.round == game.round - 1 && event.type == 'VOTE') {
          ordinaryWeights[event.actor!] += ordinaryVoteWeight(
            event.actor!,
            event.target,
            prior,
            informedVoteShare,
            params.ordinaryInformed,
          );
        }
      }
    }
    final living = game.alive.toList()..sort();
    final innocents = living.where((p) => game.roles[p] != Role.mafia).toList();
    final publishClears = publishOpeningClears && game.round <= firstHintDay;
    if (task2.smartVotes) {
      intention.clear();
      final notes = villageNotes(living);
      for (final p in living) {
        final pool = votePool(p, living);
        if (pool.isEmpty) continue;
        intention[p] = cunning == null
            ? pickTop3(pool, notes)
            : game.roles[p] == Role.mafia
            ? cunning.mafiaVote(game, p, notes, pickTop3)
            : cunning.innocentPick(p, pool, notes, pickTop3);
      }
    }
    final livingMafia = living
        .where((p) => game.roles[p] == Role.mafia)
        .toList();
    final fakeSeat = task2.mafiaSpeech == MafiaSpeech.fakeDetective
        ? livingMafia.firstOrNull
        : null;
    for (final p in living) {
      final others = living.where((q) => q != p).toList();
      if (cunning != null &&
          game.roles[p] == Role.mafia &&
          task2.mafiaSpeech != MafiaSpeech.silent) {
        final move = cunning.mafiaDay(game, p, intention[p] ?? others.first);
        if (move.type == 'CLAIM_CHECK') {
          game.log(
            'CLAIM_CHECK',
            actor: p,
            target: move.target,
            claimedRole: 'DETECTIVE',
            result: move.claimsMafia ? 'MAFIA' : 'NOT_MAFIA',
          );
          if (move.claimsMafia) accusations[p] = move.target;
        } else {
          if (move.tactic == 'bus') intention[p] = move.target;
          game.log('ACCUSE', actor: p, target: move.target);
        }
        continue;
      }
      int? claim;
      var claimsMafia = true;
      if (p == detective &&
          checked != null &&
          game.roles[checked] == Role.mafia) {
        claim = checked;
      } else if (p == detective && checked != null && publishClears) {
        speech.nextInt(others.length);
        claim = checked;
        claimsMafia = false;
      } else if (game.roles[p] == Role.mafia &&
          task2.mafiaSpeech != MafiaSpeech.silent &&
          (p == fakeSeat || speech.nextDouble() < 0.20)) {
        claim = innocents[speech.nextInt(innocents.length)];
        if (publishClears && fakeClears.nextDouble() < fakeOpeningClearShare) {
          claim = others[fakeClears.nextInt(others.length)];
          claimsMafia = false;
        }
      }
      if (claim != null) {
        game.log(
          'CLAIM_CHECK',
          actor: p,
          target: claim,
          claimedRole: 'DETECTIVE',
          result: claimsMafia ? 'MAFIA' : 'NOT_MAFIA',
        );
        if (claimsMafia) accusations[p] = claim;
      } else {
        final random = others[speech.nextInt(others.length)];
        game.log(
          'ACCUSE',
          actor: p,
          target: task2.smartVotes ? intention[p] ?? random : random,
        );
      }
    }
    final hintDay =
        game.round >= firstHintDay && (game.round - firstHintDay) % 3 == 0;
    void castIndependentVotes() {
      final memory = botEvidence(game.publicEvents, game.round, policy);
      final possible = medium!.feasible(memory);
      final Map<int, num> scores;
      if (policy == Policy.hard) {
        final probabilities = hardPosterior(15, possible, memory);
        scores = {for (final seat in living) seat: probabilities[seat]};
      } else {
        scores = firstHint
            ? medium.openingScores(memory, living, possible)
            : medium.rankScores(memory, living, possible);
      }
      if (trackOrdinaryVotes) previousScores = scores;
      for (final voter in innocents) {
        final legal = living.where((id) => id != voter).toList()
          ..shuffle(voteTies);
        if (informedVoteShare < 1 &&
            voteChoices.nextDouble() >= informedVoteShare) {
          continue;
        }
        final best = legal.map((seat) => scores[seat]!).reduce(max);
        final minimum = nearVoteBand == 0
            ? best
            : best -
                  (best - legal.map((seat) => scores[seat]!).reduce(min)) *
                      nearVoteBand;
        ballots[voter] = legal.firstWhere((seat) => scores[seat]! >= minimum);
      }
    }

    // J2: on a day without a hint each bot keeps its intention while it is
    // still among its three top suspects, otherwise picks again.
    void castSmartVotes() {
      final notes = villageNotes(living);
      for (final voter in living) {
        final pool = votePool(voter, living);
        if (pool.isEmpty) continue;
        final want = intention[voter];
        if (cunning != null && game.roles[voter] == Role.mafia) {
          // The Mafia keep their plan (a focus target or a sacrifice).
          ballots[voter] =
              want != null && want != voter && living.contains(want)
              ? want
              : cunning.mafiaVote(game, voter, notes, pickTop3);
          continue;
        }
        ballots[voter] = want != null && amongTop3(want, pool, notes)
            ? want
            : cunning == null
            ? pickTop3(pool, notes)
            : cunning.innocentPick(voter, pool, notes, pickTop3);
      }
      if (trackOrdinaryVotes) previousScores = notes;
    }

    void ownVotes() {
      if (task2.smartVotes) {
        castSmartVotes();
      } else if (independentBotVotes) {
        castIndependentVotes();
      }
    }

    if (!hintDay && !enableAnnouncement) {
      ownVotes();
      return;
    }
    if (hintDay) onHint?.call(game.round);
    final log = game.narrator;
    for (final event in log.skip(observed)) judge.observe(event);
    observed = log.length;
    if (hintDay) {
      onHintState?.call(game, living, [...ordinaryWeights], firstHint);
    }
    final shuffled = [...living];
    if (hintDay) shuffled.shuffle(advice);
    int? shared;
    if (judgePolicy == Policy.coordinated) shared = shuffled.first;
    if (judgePolicy == Policy.followsClaim) {
      // First surviving claimant with a live named suspect.
      for (final entry in accusations.entries) {
        if (living.contains(entry.key) && living.contains(entry.value)) {
          shared = entry.value;
          break;
        }
      }
    }
    if (perfectHint) {
      shared = shuffled.firstWhere((id) => game.roles[id] == Role.mafia);
    } else if (altJudge != null && comparisonBaseline == null) {
      if (hintDay) {
        final events = game.publicEvents.toList();
        final feasible = altJudge.feasible(events);
        shared = switch (task2.judgeAlgo!) {
          JudgeAlgo.bayes => () {
            final p = hardPosterior(
              15,
              feasible,
              events,
              params: params,
              ordinaryVoteWeights: ordinaryWeights,
            );
            return shuffled.reduce((a, b) => p[b] > p[a] ? b : a);
          }(),
          JudgeAlgo.csp =>
            firstHint
                ? altJudge.openingAdvice(events, shuffled, feasible)
                : altJudge.recommend(
                    events,
                    shuffled,
                    feasible,
                    hintVoteBonus: 0,
                  ),
          JudgeAlgo.easyRules => task2.easy.recommend(events, shuffled),
          JudgeAlgo.easy2 => Easy2Judge(
            task2.judgeWeights.isEmpty
                ? Easy2Judge.defaults
                : task2.judgeWeights,
          ).recommend(events, shuffled),
          JudgeAlgo.medium2 =>
            Medium2Judge(
              task2.judgeWeights.isEmpty
                  ? Medium2Judge.defaults
                  : task2.judgeWeights,
              const Easy2Judge(Easy2Judge.defaults),
            ).recommend(
              events,
              shuffled,
              feasible,
              ordinaryWeights,
              pairs: task2.smartVotes ? teamPairs(events) : const [],
              planner: task2.judgeWeights.length > 9
                  ? informantPlanner ??= task2.mix != null
                        ? StyleMix(
                            task2.mix!,
                            task2.cunning ?? _plainVillage,
                            clearsThroughDay: publishOpeningClears
                                ? firstHintDay
                                : null,
                            revealRoles: game.revealRoles,
                          )
                        : ReversePlanner(
                            task2.reverse ?? const ReverseParams(),
                            task2.cunning ?? _plainVillage,
                            clearsThroughDay: publishOpeningClears
                                ? firstHintDay
                                : null,
                            revealRoles: game.revealRoles,
                          )
                  : null,
            ),
        };
      }
    } else if (medium != null && comparisonBaseline == null) {
      final events = game.publicEvents.toList();
      final feasible = medium.feasible(events);
      int mediumTarget() => compareClaimPatterns && firstHint
          ? medium.openingAdvice(events, shuffled, feasible)
          : easyFirstHint && firstHint
          ? const EasyRules(4, 4, 8).recommend(events, shuffled)
          : medium.recommend(
              events,
              shuffled,
              feasible,
              useHintVotes: useHintVotes,
              hintVoteBonus: mediumHintVoteBonus,
            );
      int hardTarget(List<double> probabilities) => shuffled.reduce(
        (a, b) => probabilities[b] > probabilities[a] ? b : a,
      );
      int? ordinaryTarget;
      if (policy == Policy.hard) {
        final probabilities = hardPosterior(
          15,
          feasible,
          events,
          params: params,
          useClaims: useClaims,
          useVotes: useVotes,
        );
        // J1 option: announce from the speech model's probabilities.
        var announceProbabilities = probabilities;
        if (task2.openingAnnouncement) {
          final raw = openingRaw(feasible, events);
          final total = raw.fold(0.0, (a, b) => a + b) / 3;
          announceProbabilities = [for (final x in raw) x / total];
        }
        if (hintDay && (useOrdinaryVotes || onSilentHardComparison != null)) {
          final adjusted = hardPosterior(
            15,
            feasible,
            events,
            ordinaryVoteWeights: ordinaryWeights,
          );
          ordinaryTarget = shuffled.reduce(
            (a, b) => adjusted[b] > adjusted[a] ? b : a,
          );
        }
        if (hintDay) {
          final hintProbabilities =
              useActualVoteTarget || usePublicOrdinaryVotes
              ? hardPosterior(
                  15,
                  feasible,
                  events,
                  ordinaryVoteWeights: usePublicOrdinaryVotes
                      ? ordinaryWeights
                      : null,
                  announcedVoteTargets: useActualVoteTarget
                      ? announcedVoteTargets
                      : null,
                  params: params,
                  useClaims: useClaims,
                  useVotes: useVotes,
                )
              : probabilities;
          shared = hardTarget(hintProbabilities);
        }
        if (rules != null &&
            enableAnnouncement &&
            !silentJudge &&
            named == null) {
          // Gotcha (V05, ج-8): every remaining Mafia member must reach the
          // threshold. Revealed roles make the remaining count public.
          final remaining =
              3 -
              game.publicEvents
                  .where((e) => e.type == 'ROLE_REVEAL' && e.result == 'MAFIA')
                  .length;
          final suspects = [
            for (final id in living)
              if (announceProbabilities[id] >= rules.gotchaThreshold - 1e-12)
                id,
          ];
          if (remaining > 0 &&
              suspects.length == remaining &&
              gotchaConfirmed(suspects, living, feasible, events)) {
            named = suspects;
            game.log(
              'CODEFATHER_ANNOUNCE',
              note: 'Gotcha: ${suspects.join(", ")}.',
            );
            final mafiaFlags = [
              for (final id in suspects) game.roles[id] == Role.mafia,
            ];
            onAnnouncement?.call(mafiaFlags.every((m) => m));
            onGotcha?.call(game.round, suspects, mafiaFlags);
            // The prison ballot replaces the day's vote (V06, J3).
            final memory = botEvidence(game.publicEvents, game.round, policy);
            final botView = hardPosterior(15, medium.feasible(memory), memory);
            final approvals = {for (final id in suspects) id: 0};
            for (final voter in living.where((p) => !suspects.contains(p))) {
              for (final accused in suspects) {
                final bool approve;
                if (game.roles[voter] != Role.mafia) {
                  approve =
                      botView[accused] + rules.accusationBoost >=
                      rules.approveAt;
                } else if (game.roles[accused] == Role.mafia) {
                  approve = switch (task2.teammateAdvice) {
                    TeammateAdvice.sacrifice => true,
                    TeammateAdvice.protect => false,
                    TeammateAdvice.random => t2.nextBool(),
                  };
                } else {
                  approve = smartMafia
                      ? t2.nextDouble() < task2.mafiaFollowInnocent
                      : t2.nextBool();
                }
                if (approve) approvals[accused] = approvals[accused]! + 1;
              }
            }
            final eligible = living.length - suspects.length;
            final jailed = [
              for (final id in suspects)
                if (100 * approvals[id]! >= 55 * eligible) id,
            ];
            onPrison?.call(
              suspects.length,
              jailed.length,
              jailed.where((id) => game.roles[id] == Role.mafia).length,
            );
            game.prisonApprovals = approvals;
            game.prisonEligible = eligible;
            return;
          }
        }
        if (rules == null &&
            enableAnnouncement &&
            !silentJudge &&
            named == null) {
          final suspects = [
            for (var id = 1; id <= 15; id++)
              if (announceProbabilities[id] >= params.threshold) id,
          ];
          if (suspects.length == 3) {
            named = suspects;
            game.log(
              'CODEFATHER_ANNOUNCE',
              note:
                  'Suspects: ${suspects.join(", ")}. Based on public claims, voting and legal teams.',
            );
            onAnnouncement?.call(
              suspects.every((p) => game.roles[p] == Role.mafia),
            );
          }
        }
        if (hintDay && preferAnnouncedTarget) {
          shared = named?.where(living.contains).firstOrNull ?? shared;
        }
        if (hintDay &&
            (firstHint || task2.openingEveryHint) &&
            (hardOpeningVoteScale != null || onHardOpeningComparison != null)) {
          final candidate =
              named?.where(living.contains).firstOrNull ??
              hardTarget(
                openingRaw(feasible, events),
              );
          onHardOpeningComparison?.call(
            game.roles[shared] == Role.mafia,
            game.roles[candidate] == Role.mafia,
          );
          if (hardOpeningVoteScale != null) shared = candidate;
        }
      } else {
        shared = mediumTarget();
        if (hintDay &&
            compareEasyRules != null &&
            onEasyMediumComparison != null) {
          final easyPick = compareEasyRules.recommend(events, shuffled);
          onEasyMediumComparison(
            game.roles[shared] == Role.mafia,
            game.roles[easyPick] == Role.mafia,
          );
        }
      }
      if (onJudgeComparison != null && hintDay && shared != null) {
        final mediumPick = policy == Policy.medium ? shared : mediumTarget();
        final hardPick = policy == Policy.hard
            ? shared
            : hardTarget(hardPosterior(15, feasible, events));
        onJudgeComparison(
          firstHint,
          game.roles[mediumPick] == Role.mafia,
          game.roles[hardPick] == Role.mafia,
        );
      }
      if ((onPairedAdvice != null || onSilentHardComparison != null) &&
          hintDay &&
          shared != null) {
        final memory = botEvidence(events, game.round, policy);
        final possible = medium.feasible(memory);
        int target;
        if (policy == Policy.hard) {
          final scores = hardPosterior(15, possible, memory);
          target = shuffled.reduce((a, b) => scores[b] > scores[a] ? b : a);
        } else {
          target = firstHint
              ? medium.openingAdvice(memory, shuffled, possible)
              : medium.recommend(memory, shuffled, possible);
        }
        final botCorrect = game.roles[target] == Role.mafia;
        onPairedAdvice?.call(
          game.roles[useOrdinaryVotes ? ordinaryTarget : shared] == Role.mafia,
          botCorrect,
        );
        onSilentHardComparison?.call(
          game.roles[shared] == Role.mafia,
          game.roles[ordinaryTarget] == Role.mafia,
          botCorrect,
        );
      }
      if (useOrdinaryVotes && ordinaryTarget != null) shared = ordinaryTarget;
      auditTeams?.call(
        feasible,
        game.roles.keys.where((p) => game.roles[p] == Role.mafia).toSet(),
      );
    } else if (easyRules != null && comparisonBaseline == null) {
      shared = easyRules.recommend(game.publicEvents, shuffled);
    } else if (judgePolicy == Policy.simpleBaseline) {
      if (baselineChoice != null &&
          baselineChoice.nextDouble() < baselineRandomShare) {
        shared = shuffled.first;
      } else {
        final scores = judge.scores;
        shared = shuffled.reduce((a, b) => scores[b] > scores[a] ? b : a);
      }
    }
    if (shared != null) {
      onAdvice?.call(game.roles[shared] == Role.mafia);
      onAdviceDetail?.call(firstHint, game.roles[shared] == Role.mafia);
    }
    if (silentJudge) {
      ownVotes();
      if (hintDay) firstHint = false;
      return;
    }
    if (shared != null) {
      firstHint = false;
      game.log('ASK_CODEFATHER', target: shared);
    }
    if (hintDay && comparisonBaseline != null) firstHint = false;
    // The benchmark assumes villagers follow the public list while any
    // named target survives. The first eligible ID is the common tie-break.
    final namedTarget = named?.where(living.contains).firstOrNull;
    if (useActualVoteTarget && namedTarget != null) {
      announcedVoteTargets[game.round] = namedTarget;
    }
    if (!hintDay && namedTarget == null) {
      ownVotes();
      return;
    }
    shared = namedTarget ?? shared;
    for (final voter in innocents) {
      final others = living.where((p) => p != voter).toList();
      final choice = shared != null && shared != voter
          ? shared
          : others[advice.nextInt(others.length)];
      if (task2.innocentIgnore > 0 && t2.nextDouble() < task2.innocentIgnore) {
        continue; // Keeps the ballot chosen without the advice.
      }
      ballots[voter] = choice;
    }
    final target = shared;
    if (smartMafia && target != null) {
      if (game.roles[target] != Role.mafia) {
        for (final m in livingMafia) {
          if (t2.nextDouble() < task2.mafiaFollowInnocent) ballots[m] = target;
        }
      } else if (task2.teammateAdvice == TeammateAdvice.sacrifice) {
        // The named member keeps the random ballot (reviewer's version).
        for (final m in livingMafia) {
          if (m != target) ballots[m] = target;
        }
      } else if (task2.teammateAdvice == TeammateAdvice.protect) {
        final decoy = innocents[t2.nextInt(innocents.length)];
        for (final m in livingMafia) {
          ballots[m] = decoy;
        }
      }
    }
  }

  game.play(
    nightPlan: cunning == null
        ? null
        : (g) {
            final target = cunning.nightTarget(g);
            final doctor = g.members(Role.doctor).firstOrNull;
            final detective = g.members(Role.detective).firstOrNull;
            return (
              {for (final m in g.members(Role.mafia)) m: target},
              doctor == null ? null : cunning.doctorProtect(g, doctor),
              detective == null ? null : cunning.detectiveCheck(g, detective),
            );
          },
    experimentDay: (game, ballots, detective, checked) {
      dayLogic(game, ballots, detective, checked);
      if (task2.innocentWrongVote > 0 && game.prisonApprovals == null) {
        final living = game.alive.toList()..sort();
        for (final voter in living) {
          if (game.roles[voter] == Role.mafia) continue;
          if (t2.nextDouble() < task2.innocentWrongVote) {
            final others = living.where((p) => p != voter).toList();
            ballots[voter] = others[t2.nextInt(others.length)];
          }
        }
      }
    },
  );
  if (cunning != null) onTactics?.call(cunning.tactics);
  return game;
}
