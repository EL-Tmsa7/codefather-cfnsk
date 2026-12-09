import 'dart:math';

import 'package:codefather_core/hard_opening.dart';
import 'package:codefather_core/judges.dart';
import 'package:codefather_core/medium.dart';
import 'package:codefather_core/playable_levels.dart';
import 'package:codefather_core/room.dart';
import 'package:test/test.dart';

/// Days on which nobody was guided (no hint, before any announcement).
Set<int> freeDays(Iterable<Event> events) {
  final guided = guidedDays(events);
  return {
    for (final e in events)
      if (e.type == 'VOTE' && !guided.contains(e.round)) e.round,
  };
}

/// [teammate namings, Mafia namings, said-and-voted same, said-and-voted].
List<int> audit(Match game) {
  final events = game.publicEvents.toList();
  final free = freeDays(events);
  final mafia = {
    for (final s in game.roles.keys)
      if (game.roles[s] == Role.mafia) s,
  };
  final r = [0, 0, 0, 0];
  final said = <(int, int), int>{};
  for (final e in events) {
    if (e.actor == null || e.target == null) continue;
    if (e.type == 'ACCUSE') said[(e.round, e.actor!)] = e.target!;
    final named =
        e.type == 'ACCUSE' || (e.type == 'VOTE' && free.contains(e.round));
    if (named && mafia.contains(e.actor)) {
      r[1]++;
      if (mafia.contains(e.target)) r[0]++;
    }
    if (e.type == 'VOTE' && free.contains(e.round)) {
      final s = said[(e.round, e.actor!)];
      if (s != null) {
        r[3]++;
        if (s == e.target) r[2]++;
      }
    }
  }
  return r;
}

void main() {
  test(
    'simulator: the Mafia never name a teammate; bots vote as they said',
    () {
      final total = [0, 0, 0, 0];
      for (final judge in [
        JudgeId.rookie,
        JudgeId.informant,
        JudgeId.codefather,
      ]) {
        for (var seed = 1; seed <= 60; seed++) {
          final r = audit(
            playJudge(seed, judge, smartMafia: true, smartBots: true),
          );
          for (var i = 0; i < 4; i++) {
            total[i] += r[i];
          }
        }
      }
      expect(total[1], greaterThan(100));
      expect(total[0], 0);
      // ignore: avoid_print
      print('said and voted the same: ${total[2]} of ${total[3]}');
      expect(total[2] / total[3], greaterThan(.6));
    },
  );

  test('without the switch the bots are the old ones (they do name mates)', () {
    var mates = 0;
    for (var seed = 1; seed <= 60; seed++) {
      mates += audit(playJudge(seed, JudgeId.codefather, smartMafia: true))[0];
    }
    expect(mates, greaterThan(0));
  });

  test('teamPairs: last accusation per day, votes only on free days', () {
    const events = [
      Event(1, 1, 'DAY', 'ACCUSE', actor: 1, target: 2),
      Event(2, 1, 'DAY', 'ACCUSE', actor: 1, target: 3),
      Event(3, 1, 'DAY', 'VOTE', actor: 4, target: 5),
      Event(4, 3, 'DAY', 'ASK_CODEFATHER', actor: 6, target: 7),
      Event(5, 3, 'DAY', 'VOTE', actor: 8, target: 7),
    ];
    final pairs = teamPairs(events);
    expect(pairs, containsAll([(1, 3), (4, 5)]));
    expect(pairs, isNot(contains((1, 2))));
    expect(pairs, isNot(contains((8, 7))));
  });

  test('a pair factor of 1 changes nothing; below 1 it clears the pair', () {
    final teams = MediumJudge(15, 3).allTeams;
    const events = [Event(1, 1, 'DAY', 'ACCUSE', actor: 1, target: 2)];
    final w = List.filled(16, 0.0);
    List<double> score(double f) => hardOpeningScores(
      15,
      teams,
      events,
      w,
      useSpeech: false,
      pairs: const [(1, 2)],
      pairFactor: f,
    );
    final plain = hardOpeningScores(15, teams, events, w, useSpeech: false);
    expect(score(1), plain);
    final cleared = score(.05);
    // Seats 1 and 2 together in the Mafia are now unlikely: each of them
    // is less suspected than an uninvolved seat.
    expect(plain[1], closeTo(plain[3], 1e-9));
    expect(cleared[1], lessThan(cleared[3]));
    expect(cleared[2], lessThan(cleared[3]));
  });

  test('the app judge uses the J2 settings only with smart bots', () {
    expect(JudgeAdvisor(JudgeId.codefather).threshold, .74);
    expect(JudgeAdvisor(JudgeId.codefather, smartBots: true).threshold, .9999);
    expect(codefatherJ2Params.teammatePair, .1);
    expect(codefatherParams.teammatePair, 1);
  });

  test(
    'app (J3 bots): Mafia rarely name a teammate; bots vote as they said',
    () {
      final total = [0, 0, 0, 0];
      for (var seed = 1; seed <= 80; seed++) {
        final m = RoomMatch(const [HumanPlayer('أحمد', 4)], seed: seed);
        final r = Random(seed);
        var guard = 0;
        while (!m.ended && guard++ < 3000) {
          final t = m.currentTurn;
          if (t != null) {
            m.startTurn();
            if (t.kind == TurnKind.vote) {
              m.castVote(null);
            } else if (t.kind == TurnKind.prison) {
              m.castPrison(const {});
            } else {
              m.endTurn();
            }
          } else if (m.phase == RoomPhase.discussion) {
            while (!m.botsDone && m.phase == RoomPhase.discussion) {
              m.tick(1);
            }
            if (m.phase != RoomPhase.discussion) continue;
            if (m.canAsk && r.nextBool()) m.askJudge(m.livingHumans.first);
            m.endDiscussion();
          } else {
            m.continueGame();
          }
        }
        // Only bots: drop the human's own lines.
        final human = m.humanSeats.single;
        final bots = Match.withRoles(m.game.roles, Random(0));
        final a = audit(m.game);
        final mine = audit(_only(m.game, human, bots));
        for (var i = 0; i < 4; i++) {
          total[i] += a[i] - mine[i];
        }
      }
      expect(total[1], greaterThan(100));
      // J3: a Mafia bot may sacrifice a doomed teammate, but rarely.
      expect(total[0] / total[1], lessThan(.15));
      expect(total[2] / total[3], greaterThan(.6));
    },
  );
}

/// A copy of [game]'s public log with only [seat]'s accusations and votes,
/// replayed into [into] so [audit] can count them.
Match _only(Match game, int seat, Match into) {
  for (final e in game.publicEvents) {
    if (e.actor != null && e.actor != seat) continue;
    into.round = e.round;
    into.log(
      e.type,
      actor: e.actor,
      target: e.target,
      result: e.result,
      claimedRole: e.claimedRole,
      note: e.note,
    );
  }
  return into;
}
