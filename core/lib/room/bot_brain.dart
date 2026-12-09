/// How the bots of a room match think (Goals G2 and J2).
///
/// Ahmed chose fixed bots like the Hard level of the experiments
/// (DECISIONS, 9 December): speech, night choices and votes copy
/// `runPolicyMatch` with the Hard-level settings, the reviewer's smart
/// Mafia and the smarter votes of Goal J2 (Task2Options.smartVotes), so
/// Codefather sees the log shape it was measured on (T2-F13). Each bot
/// says it suspects one of its three top suspects and votes against the
/// same one while it stays among them; a Mafia bot only ever names
/// innocents («ذكي ومخادع»). Bot Mafia beside a living human Mafia reason
/// about danger and may agree or disagree with the human's pick.
library;

import 'dart:math';

import '../bot_memory.dart';
import '../hard.dart';
import '../judge.dart' show Event, Policy;
import '../match.dart';
import '../medium.dart';
import 'statements.dart';

class BotBrain {
  /// Share used by Codefather's ordinary-vote model (the simulator's Hard
  /// level value; the J2 tuning kept it).
  static const informedVoteShare = .29;

  /// Last day on which the Detective bot publishes clears and the Mafia
  /// may fake them (Hard level, `firstHintDay` = 3).
  static const clearsThroughDay = 3;

  /// Share of Mafia claims that are fake clears through day 3.
  static const fakeClearShare = .5;

  /// How much the judge's accusation adds to a bot's own suspicion in the
  /// prison ballot, and the approval bar (NewRules defaults, ج-11).
  static const accusationBoost = .30, approveAt = .50;

  final Random speech, fakeClears, night, votes, voteTies, prison, talk;
  final MediumJudge _teams = MediumJudge(15, 3);

  /// Today's intended target of every living bot (J2).
  final intention = <int, int>{};

  BotBrain(int seed)
    : speech = Random(seed ^ 8191),
      fakeClears = Random(seed ^ 164921),
      night = Random(seed ^ 0x6e6967),
      votes = Random(seed ^ 130363),
      voteTies = Random(seed ^ 104729),
      prison = Random(seed ^ 0x2d2026),
      talk = Random(seed ^ 0x74616c);

  /// The bots' own suspicion of every living seat: the Hard bots' posterior
  /// on what they remember (`botEvidence`), from the judge view.
  Map<int, double> scores(List<Event> view, int round, List<int> living) {
    final memory = botEvidence(view, round, Policy.hard);
    final p = hardPosterior(15, _teams.feasible(memory), memory);
    return {for (final s in living) s: p[s]};
  }

  /// Who a bot may name: anyone else, or for a Mafia bot innocents only.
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
      if (options.isNotEmpty) intention[b] = pickTop3(options, notes);
    }
  }

  /// One main sentence for a living bot at the start of a discussion,
  /// following the simulator's Hard-level speech. "I suspect X" carries no
  /// claim for the judge, so X is the bot's own top suspect.
  Statement mainStatement(
    Match game,
    int seat,
    int? lastCheck,
    Map<int, double> notes,
  ) {
    final living = game.alive.toList()..sort();
    final others = living.where((q) => q != seat).toList();
    final innocents = living.where((p) => game.roles[p] != Role.mafia).toList();
    final publishClears = game.round <= clearsThroughDay;
    final role = game.roles[seat]!;
    if (role == Role.detective && lastCheck != null) {
      if (game.roles[lastCheck] == Role.mafia) {
        return Statement(seat, StatementKind.checkedMafia, target: lastCheck);
      }
      if (publishClears && game.alive.contains(lastCheck)) {
        return Statement(
          seat,
          StatementKind.checkedNotMafia,
          target: lastCheck,
        );
      }
    }
    if (role == Role.mafia && speech.nextDouble() < .20) {
      if (publishClears && fakeClears.nextDouble() < fakeClearShare) {
        return Statement(
          seat,
          StatementKind.checkedNotMafia,
          target: others[fakeClears.nextInt(others.length)],
        );
      }
      return Statement(
        seat,
        StatementKind.checkedMafia,
        target: innocents[speech.nextInt(innocents.length)],
      );
    }
    final target = intention[seat] ?? pickTop3(pool(game, seat, living), notes);
    return Statement(seat, StatementKind.suspect, target: target);
  }

  // ---------------------------------------------------------------- night

  /// The simulator's night for bots: one random target for the whole
  /// Mafia, each bot skips 1 time in 8.
  int mafiaTargetAllBots(Match game) {
    final mafia = game.members(Role.mafia);
    final others = game.alive.where((p) => !mafia.contains(p)).toList()..sort();
    return others[night.nextInt(others.length)];
  }

  bool skipsTonight() => night.nextInt(8) == 0;

  int? doctorChoice(Match game, int doctor) {
    final options =
        game.alive
            .where((p) => p != doctor && p != game.previousProtection)
            .toList()
          ..sort();
    return options.isEmpty ? null : options[night.nextInt(options.length)];
  }

  int? detectiveChoice(Match game, int detective) {
    final options = game.alive.where((p) => p != detective).toList()..sort();
    return options.isEmpty ? null : options[night.nextInt(options.length)];
  }

  /// Danger of each living innocent from the Mafia's side, from public
  /// events only (Ahmed: the bots must reason, «يكون فيه ذكاء»).
  Map<int, double> danger(Match game, Iterable<Event> public) {
    final mafia = game.roles.keys
        .where((p) => game.roles[p] == Role.mafia)
        .toSet();
    final targets = game.alive.where((p) => !mafia.contains(p)).toSet();
    final d = {for (final t in targets) t: 0.0};
    final exposed = <int>{}, detective = <int>{}, doctor = <int>{};
    final pressure = <int, int>{}, accused = <int, int>{};
    final hinted = <int>{};
    for (final e in public) {
      if (e.visibility != 'ALL' ||
          (e.actor == null && e.type != 'ASK_CODEFATHER')) {
        continue;
      }
      final a = e.actor, t = e.target;
      final recent = e.round >= game.round - 1;
      switch (e.type) {
        case 'CLAIM_CHECK':
          detective.add(a!);
          if (e.result == 'MAFIA' && mafia.contains(t)) exposed.add(a);
          if (e.result == 'MAFIA' && t != null && recent) {
            accused.update(t, (n) => n + 1, ifAbsent: () => 1);
          }
        case 'CLAIM_ROLE':
          if (e.claimedRole == 'DETECTIVE') detective.add(a!);
          if (e.claimedRole == 'DOCTOR') doctor.add(a!);
        case 'CLAIM_PROTECT':
          doctor.add(a!);
        case 'ACCUSE' || 'VOTE' when recent && t != null:
          if (mafia.contains(t)) {
            pressure.update(a!, (n) => n + 1, ifAbsent: () => 1);
          } else {
            accused.update(t, (n) => n + 1, ifAbsent: () => 1);
          }
        case 'ASK_CODEFATHER' when t != null && e.round >= game.round - 2:
          hinted.add(t);
      }
    }
    for (final t in targets) {
      var v = 0.0;
      if (exposed.contains(t)) {
        v += 10;
      } else if (detective.contains(t)) {
        v += 5;
      }
      if (doctor.contains(t)) v += 4;
      v += min(pressure[t] ?? 0, 4).toDouble();
      // A player the village already suspects is worth more alive.
      v -= min(accused[t] ?? 0, 3).toDouble();
      if (hinted.contains(t)) v -= 4;
      d[t] = v;
    }
    return d;
  }

  /// The bots' own pick tonight: the most dangerous innocent (random among
  /// ties, fixed for the night by the caller).
  int bestDanger(Map<int, double> d) {
    final order = d.keys.toList()
      ..sort()
      ..shuffle(night);
    return order.reduce((a, b) => d[b]! > d[a]! ? b : a);
  }

  /// Whether the bot Mafia follow a human Mafia's pick ([pick] 0 = skip).
  /// They follow when the pick is about as dangerous as their best; they
  /// refuse a skip on the third targetless night or when a clear danger
  /// (a likely Detective) is alive.
  static bool agrees(
    int pick,
    int best,
    Map<int, double> d, {
    required int targetless,
  }) {
    if (pick == 0) return targetless < 2 && d[best]! < 5;
    return d[pick]! >= d[best]! - 2;
  }

  // ---------------------------------------------------------------- votes

  /// A random ballot of the simulator: a random other living seat, or an
  /// abstention 1 time in 7.
  int randomBallot(List<int> living, int voter) {
    final others = living.where((p) => p != voter).toList();
    final accused = others[votes.nextInt(others.length)];
    return votes.nextInt(7) == 0 ? 0 : accused;
  }

  /// Ballots of the bots for one day. [hint] is the seat the judge named
  /// today (null if nobody asked). Returns the bots' scores when they voted
  /// on their own, for Codefather's vote model.
  Map<int, double>? botVotes(
    Match game,
    List<Event> view,
    Iterable<int> bots,
    int? hint,
    Map<int, int> ballots,
  ) {
    final living = game.alive.toList()..sort();
    for (final b in bots) {
      ballots[b] = randomBallot(living, b);
    }
    if (hint == null) {
      // J2: keep today's intention while it is among the three top
      // suspects; otherwise pick again (a Mafia bot among innocents only).
      final notes = scores(view, game.round, living);
      for (final b in bots) {
        final options = pool(game, b, living);
        if (options.isEmpty) continue;
        final want = intention[b];
        ballots[b] = want != null && amongTop3(want, options, notes)
            ? want
            : pickTop3(options, notes);
      }
      return notes;
    }
    for (final b in bots) {
      if (game.roles[b] != Role.mafia) {
        final others = living.where((p) => p != b).toList();
        ballots[b] = hint != b ? hint : others[votes.nextInt(others.length)];
      } else if (game.roles[hint] != Role.mafia) {
        ballots[b] = hint; // smart Mafia follow advice naming an innocent
      } else if (b != hint) {
        ballots[b] = hint; // and sacrifice a named teammate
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
