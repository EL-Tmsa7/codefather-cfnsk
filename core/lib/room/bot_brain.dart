/// How the bots of a room match think (Goals G2, J2 and J3).
///
/// Ahmed chose fixed bots like the Hard level of the experiments
/// (DECISIONS, 9 December). Since Goal J3 they are the experiments'
/// cunning Mafia and doubting village (`lib/cunning.dart`), with the
/// settings tuned there ([appCunning]): the Mafia plan every move by
/// predicting the village's suspicion and choose among the best moves with
/// chance; innocents differ in trust; the Detective checks suspects and the
/// Doctor guards a believable Detective. Bot Mafia beside a living human
/// Mafia plan too and agree with the human's pick when it is about as good
/// as their own.
library;

import 'dart:math';

import '../cunning.dart';
import '../judge.dart' show Event;
import '../match.dart';
import 'statements.dart';

/// The cunning settings the app's bots use: the result of the J3 tuning
/// (results/j3/hill_mafia_best.txt and hill_village_best.txt).
const appCunning = CunningParams(
  threat: 2,
  nightTemp: .1,
  dayTemp: .05,
  claimCost: .4,
  busRate: .9,
  focusRate: .1,
  deadAccuse: 1,
  doctorGuard: 1,
  detectiveFocus: 1,
  villageFocus: 0,
);

/// The other four human-like styles of the J5 gym (bin/j5_experiments.dart):
/// never sacrificing a doomed teammate (J4 arms race round 1), ten times
/// noisier choices, accusing a living teammate on 20% of its days, and a
/// mixed team whose members play trained, sells 20% and no sacrifice.
const appNoSacrifice = CunningParams(
  threat: 2,
  nightTemp: .1,
  dayTemp: .05,
  claimCost: .4,
  busRate: .1,
  focusRate: .1,
  deadAccuse: 1,
  doctorGuard: 1,
  detectiveFocus: 1,
  villageFocus: 0,
);
const appNoisy = CunningParams(
  threat: 2,
  nightTemp: 1,
  dayTemp: .5,
  claimCost: .4,
  busRate: .9,
  focusRate: .1,
  deadAccuse: 1,
  doctorGuard: 1,
  detectiveFocus: 1,
  villageFocus: 0,
);
const appSells20 = CunningParams(
  threat: 2,
  nightTemp: .1,
  dayTemp: .05,
  claimCost: .4,
  busRate: .9,
  focusRate: .1,
  deadAccuse: 1,
  doctorGuard: 1,
  detectiveFocus: 1,
  villageFocus: 0,
  sellRate: .2,
);
const appMixedTeam = CunningParams(
  threat: 2,
  nightTemp: .1,
  dayTemp: .05,
  claimCost: .4,
  busRate: .9,
  focusRate: .1,
  deadAccuse: 1,
  doctorGuard: 1,
  detectiveFocus: 1,
  villageFocus: 0,
  members: [appCunning, appSells20, appNoSacrifice],
);

/// The app's bot Mafia (Ahmed, 10 December, Goal J5: «تتغيّر كل ماتش»):
/// each match they play one of five human-like styles, picked from the
/// match seed, so a player cannot learn one fixed pattern.
const appRotation = CunningParams(
  threat: 2,
  nightTemp: .1,
  dayTemp: .05,
  claimCost: .4,
  busRate: .9,
  focusRate: .1,
  deadAccuse: 1,
  doctorGuard: 1,
  detectiveFocus: 1,
  villageFocus: 0,
  rotation: [appCunning, appNoSacrifice, appNoisy, appSells20, appMixedTeam],
);

class BotBrain {
  /// Share used by Codefather's ordinary-vote model (the simulator's Hard
  /// level value).
  static const informedVoteShare = .29;

  /// Last day on which the Detective bot publishes clears (Hard level).
  static const clearsThroughDay = 3;

  /// Share of fake clears Codefather's speech model assumes.
  static const fakeClearShare = .5;

  /// How much the judge's accusation adds to a bot's own suspicion in the
  /// prison ballot, and the approval bar (NewRules defaults, ج-11).
  static const accusationBoost = .30, approveAt = .50;

  /// How close (in the Mafia plan's units) a human Mafia's pick must be to
  /// the bots' own best for them to agree.
  static const agreeMargin = .15;

  final Random votes, talk;
  final Cunning cunning;

  /// Today's intended target of every living bot.
  final intention = <int, int>{};

  BotBrain(int seed, {CunningParams params = appRotation})
    : votes = Random(seed ^ 130363),
      talk = Random(seed ^ 0x74616c),
      cunning = Cunning(params.forMatch(seed), seed);

  void deal(Match game) => cunning.deal(game);

  /// What the village believes (every bot's notes), from public events.
  Map<int, double> scores(List<Event> public, int round, List<int> living) =>
      cunning.village(public, round, living);

  /// Who a bot may name in its plan: anyone else, or for a Mafia bot
  /// innocents only (a sacrifice is a separate move).
  static List<int> pool(Match game, int bot, List<int> living) =>
      game.roles[bot] == Role.mafia
      ? living.where((p) => p != bot && game.roles[p] != Role.mafia).toList()
      : living.where((p) => p != bot).toList();

  List<int> top3(List<int> options, Map<int, double> notes) {
    final order = [...options]..shuffle(talk);
    order.sort((a, b) => notes[b]!.compareTo(notes[a]!));
    return order.take(3).toList();
  }

  /// Still among the three top suspects (ties count), so the bot keeps it.
  static bool amongTop3(int want, List<int> options, Map<int, double> notes) {
    if (!options.contains(want)) return false;
    final values = [for (final s in options) notes[s]!]
      ..sort((a, b) => b.compareTo(a));
    return notes[want]! >= values[min(2, values.length - 1)] - 1e-12;
  }

  /// One of the three top suspects; a bigger suspicion = a bigger chance.
  int pickTop3(List<int> options, Map<int, double> notes) {
    final top = top3(options, notes);
    final total = top.fold(0.0, (a, s) => a + notes[s]!);
    if (!(total > 0)) return top[talk.nextInt(top.length)];
    var r = talk.nextDouble() * total;
    for (final s in top) {
      r -= notes[s]!;
      if (r <= 0) return s;
    }
    return top.last;
  }

  /// At the start of a discussion every living bot picks today's target.
  void planDay(Match game, Iterable<int> bots, Map<int, double> notes) {
    intention.clear();
    final living = game.alive.toList()..sort();
    for (final b in bots) {
      final options = pool(game, b, living);
      if (options.isEmpty) continue;
      intention[b] = game.roles[b] == Role.mafia
          ? cunning.mafiaVote(game, b, notes, pickTop3)
          : cunning.innocentPick(b, options, notes, pickTop3);
    }
  }

  /// One main sentence for a living bot. The Detective publishes what it
  /// found; a Mafia bot plays its planned move; the others say who they
  /// suspect.
  Statement mainStatement(
    Match game,
    int seat,
    int? lastCheck,
    Map<int, double> notes,
  ) {
    final living = game.alive.toList()..sort();
    final role = game.roles[seat]!;
    if (role == Role.detective && lastCheck != null) {
      if (game.roles[lastCheck] == Role.mafia) {
        return Statement(seat, StatementKind.checkedMafia, target: lastCheck);
      }
      if (game.round <= clearsThroughDay && game.alive.contains(lastCheck)) {
        return Statement(
          seat,
          StatementKind.checkedNotMafia,
          target: lastCheck,
        );
      }
    }
    final quiet = intention[seat] ?? pickTop3(pool(game, seat, living), notes);
    if (role == Role.mafia) {
      final move = cunning.mafiaDay(game, seat, quiet);
      if (move.type == 'CLAIM_CHECK') {
        return Statement(
          seat,
          move.claimsMafia
              ? StatementKind.checkedMafia
              : StatementKind.checkedNotMafia,
          target: move.target,
        );
      }
      if (move.tactic == 'bus') intention[seat] = move.target;
      return Statement(seat, StatementKind.suspect, target: move.target);
    }
    return Statement(seat, StatementKind.suspect, target: quiet);
  }

  // ---------------------------------------------------------------- night

  /// The Mafia's planned victim when all living Mafia are bots.
  int mafiaTarget(Match game) => cunning.nightTarget(game);

  /// The plan's score of every possible victim (lower is better for the
  /// Mafia), for agreeing with a human Mafia.
  Map<int, double> nightScores(Match game) => cunning.nightScores(game);

  /// The bots' own pick among [scores], with chance like the plan.
  int choosePlan(Map<int, double> scores) => cunning.choose([
    for (final e in scores.entries) (e.key, e.value),
  ], cunning.p.nightTemp);

  int? doctorChoice(Match game, int doctor) =>
      cunning.doctorProtect(game, doctor);

  int? detectiveChoice(Match game, int detective) =>
      cunning.detectiveCheck(game, detective);

  /// Whether the bot Mafia follow a human Mafia's pick ([pick] 0 = skip):
  /// when it scores about as well as their own best in the plan. They
  /// refuse a skip on the third targetless night (it would lose the match)
  /// or while a likely Detective is alive.
  static bool agrees(
    int pick,
    int best,
    Map<int, double> scores, {
    required int targetless,
    bool dangerAlive = false,
  }) {
    if (pick == 0) return targetless < 2 && !dangerAlive;
    final s = scores[pick];
    return s != null && s <= scores[best]! + agreeMargin;
  }

  // ---------------------------------------------------------------- votes

  /// Ballots of the bots for one day. [hint] is the seat the judge named
  /// today (null if nobody asked). Returns the bots' notes when they voted
  /// on their own, for Codefather's vote model.
  Map<int, double>? botVotes(
    Match game,
    List<Event> public,
    Iterable<int> bots,
    int? hint,
    Map<int, int> ballots,
  ) {
    final living = game.alive.toList()..sort();
    if (hint == null) {
      final notes = scores(public, game.round, living);
      for (final b in bots) {
        final options = pool(game, b, living);
        if (options.isEmpty) continue;
        final want = intention[b];
        if (game.roles[b] == Role.mafia) {
          // The Mafia keep their plan (a focus target or a sacrifice).
          ballots[b] = want != null && want != b && living.contains(want)
              ? want
              : cunning.mafiaVote(game, b, notes, pickTop3);
        } else {
          ballots[b] = want != null && amongTop3(want, options, notes)
              ? want
              : cunning.innocentPick(b, options, notes, pickTop3);
        }
      }
      return notes;
    }
    for (final b in bots) {
      final others = living.where((p) => p != b).toList();
      if (game.roles[b] != Role.mafia) {
        ballots[b] = hint != b ? hint : others[votes.nextInt(others.length)];
      } else if (game.roles[hint] != Role.mafia || b != hint) {
        // Smart Mafia follow advice naming an innocent, and vote against a
        // named teammate (the reviewer's smart Mafia).
        ballots[b] = hint;
      } else {
        ballots[b] = others[votes.nextInt(others.length)];
      }
    }
    return null;
  }

  /// Prison ballot approvals of one bot (ج-11): innocents decide from
  /// their own notes plus the judge's accusation; smart Mafia approve all.
  Map<int, bool> prisonVotes(
    Match game,
    int bot,
    List<int> accused,
    Map<int, double> notes,
  ) => {
    for (final a in accused)
      a: game.roles[bot] == Role.mafia
          ? true
          : notes[a]! + accusationBoost >= approveAt,
  };
}
