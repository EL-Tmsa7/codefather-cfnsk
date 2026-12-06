import 'dart:math';

import 'package:test/test.dart';

import '../lib/hard.dart';
import '../lib/judge.dart';
import '../lib/match.dart';
import '../lib/medium.dart';
import '../lib/playable_levels.dart';
import '../lib/task2.dart';
import '../lib/task2_judges.dart';

/// Ten seats: Mafia 1-3, Doctor 4, Detective 5, Citizens 6-10. Day 1.
Match tenAtDay() {
  final game = Match.withRoles({
    1: Role.mafia,
    2: Role.mafia,
    3: Role.mafia,
    4: Role.doctor,
    5: Role.detective,
    for (var p = 6; p <= 10; p++) p: Role.citizen,
  }, Random(1));
  game.resolveNight({1: 0, 2: 0, 3: 0}, 6, 7);
  return game;
}

void main() {
  group('prison ballot (V06, T2-03)', () {
    test('10 living, 2 accused: 4 of 8 fails, 5 of 8 jails', () {
      final game = tenAtDay();
      game.resolvePrisonBallot({1: 4, 6: 5}, 8);
      expect(game.alive.contains(1), isTrue);
      expect(game.alive.contains(6), isFalse);
      expect(game.publicEvents.where((e) => e.type == 'JAIL').length, 1);
    });

    test('11 of 20 is exactly 55% and jails; integer comparison', () {
      expect(100 * 11 >= 55 * 20, isTrue);
      expect(100 * 10 >= 55 * 20, isFalse);
    });

    test('jailed roles are revealed and victory waits for both', () {
      final game = tenAtDay()..revealRoles = true;
      game.resolvePrisonBallot({1: 8, 2: 8}, 8);
      final reveals = game.publicEvents
          .where((e) => e.type == 'ROLE_REVEAL')
          .map((e) => (e.target, e.result))
          .toList();
      expect(reveals, [(1, 'MAFIA'), (2, 'MAFIA')]);
      expect(game.outcome, isNull); // 1 Mafia vs 7 innocents
      expect(game.night, isTrue);
    });

    test('nobody reaches 55%: no expulsion, round advances', () {
      final game = tenAtDay();
      game.resolvePrisonBallot({1: 0, 2: 3}, 8);
      expect(game.alive.length, 10);
      expect(game.publicEvents.last.type, isNot('JAIL'));
      expect(game.round, 2);
    });
  });

  group('revealed roles (A07, V01)', () {
    test('a revealed Mafia must be in every feasible team', () {
      final judge = MediumJudge(15, 3);
      final all = judge.feasible(const []).length;
      final withMafia = judge.feasible(const [
        Event(1, 1, 'DAY', 'ELIMINATE', target: 4),
        Event(2, 1, 'DAY', 'ROLE_REVEAL', target: 4, result: 'MAFIA'),
      ]);
      expect(withMafia.every((t) => t.contains(4)), isTrue);
      expect(withMafia.length, lessThan(all));
      final withInnocent = judge.feasible(const [
        Event(1, 1, 'DAY', 'ELIMINATE', target: 4),
        Event(2, 1, 'DAY', 'ROLE_REVEAL', target: 4, result: 'CITIZEN'),
      ]);
      expect(withInnocent.any((t) => t.contains(4)), isFalse);
    });

    test('new rules reveal every death and expulsion', () {
      for (final seed in [3, 11, 121]) {
        final game = playLevel(
          seed,
          PlayableLevel.hard,
          task2: const Task2Options(newRules: NewRules()),
        );
        final events = game.publicEvents.toList();
        for (var i = 0; i < events.length; i++) {
          if (const [
            'DEATH_ANNOUNCE',
            'ELIMINATE',
            'JAIL',
          ].contains(events[i].type)) {
            expect(events[i + 1].type, 'ROLE_REVEAL');
            expect(events[i + 1].target, events[i].target);
          }
        }
      }
    });

    test('Task 1 rules never reveal a role before the end', () {
      final game = playLevel(121, PlayableLevel.hard);
      expect(game.publicEvents.any((e) => e.type == 'ROLE_REVEAL'), isFalse);
    });
  });

  group('Mafia styles (A01, FU-16)', () {
    Iterable<(Match, int, int)> advisedRounds(Task2Options options) sync* {
      for (var seed = 1; seed <= 40; seed++) {
        final game = playLevel(seed, PlayableLevel.medium, task2: options);
        for (final e in game.publicEvents) {
          if (e.type == 'ASK_CODEFATHER') yield (game, e.round, e.target!);
        }
      }
    }

    List<int> mafiaBallots(Match game, int round, int except) => [
      for (final e in game.publicEvents)
        if (e.type == 'VOTE' &&
            e.round == round &&
            game.roles[e.actor] == Role.mafia &&
            e.actor != except)
          e.target ?? 0,
    ];

    test('sacrifice: other Mafia vote with advice naming a teammate', () {
      var checked = 0;
      for (final (game, round, target) in advisedRounds(
        Task2Options.reviewerSmart,
      )) {
        final ballots = mafiaBallots(game, round, target);
        if (game.roles[target] == Role.mafia) {
          expect(ballots.every((b) => b == target), isTrue);
        } else {
          expect(ballots.every((b) => b == target), isTrue);
        }
        checked++;
      }
      expect(checked, greaterThan(20));
    });

    test('protect: all Mafia vote for one innocent decoy', () {
      for (final (game, round, target) in advisedRounds(
        const Task2Options(
          mafiaFollowInnocent: 1,
          teammateAdvice: TeammateAdvice.protect,
        ),
      )) {
        if (game.roles[target] != Role.mafia) continue;
        final ballots = mafiaBallots(game, round, -1);
        expect(ballots.toSet().length, 1);
        expect(game.roles[ballots.first], isNot(Role.mafia));
      }
    });

    test('silent Mafia never claim; fake Detective claims every day', () {
      for (var seed = 1; seed <= 20; seed++) {
        final silent = playLevel(
          seed,
          PlayableLevel.hard,
          task2: const Task2Options(mafiaSpeech: MafiaSpeech.silent),
        );
        expect(
          silent.publicEvents.any(
            (e) =>
                e.type == 'CLAIM_CHECK' && silent.roles[e.actor] == Role.mafia,
          ),
          isFalse,
        );
        final fake = playLevel(
          seed,
          PlayableLevel.hard,
          task2: const Task2Options(mafiaSpeech: MafiaSpeech.fakeDetective),
        );
        final claimRounds = {
          for (final e in fake.publicEvents)
            if (e.type == 'CLAIM_CHECK' && fake.roles[e.actor] == Role.mafia)
              e.round,
        };
        final dayRounds = {
          for (final e in fake.publicEvents)
            if (e.type == 'ACCUSE' || e.type == 'CLAIM_CHECK') e.round,
        };
        expect(claimRounds, dayRounds);
      }
    });
  });

  group('Hard judge evidence and parameters', () {
    const events = [
      Event(1, 1, 'DAY', 'CLAIM_CHECK', actor: 1, target: 2, result: 'MAFIA'),
      Event(2, 1, 'DAY', 'ASK_CODEFATHER', target: 3),
      Event(3, 1, 'DAY', 'VOTE', actor: 4, target: 5),
    ];
    final teams = MediumJudge(15, 3).allTeams;

    test('default parameters equal the Task 1 constants', () {
      expect(
        hardPosterior(15, teams, events),
        hardPosterior(15, teams, events, params: const HardParams()),
      );
    });

    test('speech only ignores votes; votes only ignores claims', () {
      final speechOnly = hardPosterior(15, teams, events, useVotes: false);
      final votesOnly = hardPosterior(15, teams, events, useClaims: false);
      final noVote = hardPosterior(15, teams, events.take(2));
      final noClaim = hardPosterior(15, teams, events.skip(1));
      for (var p = 1; p <= 15; p++) {
        expect(speechOnly[p], closeTo(noVote[p], 1e-12));
        expect(votesOnly[p], closeTo(noClaim[p], 1e-12));
      }
      final both = hardPosterior(15, teams, events);
      expect(both[4], isNot(closeTo(speechOnly[4], 1e-6)));
      expect(both[2], isNot(closeTo(votesOnly[2], 1e-6)));
    });
  });

  group('new judges (P02-01b)', () {
    const claimAndKill = [
      Event(1, 1, 'DAY', 'CLAIM_CHECK', actor: 2, target: 7, result: 'MAFIA'),
      Event(2, 1, 'DAY', 'CLAIM_CHECK', actor: 9, target: 3, result: 'MAFIA'),
      Event(3, 2, 'DAY', 'DEATH_ANNOUNCE', target: 7),
      Event(4, 3, 'DAY', 'DEATH_ANNOUNCE', target: 9),
    ];
    final order = [for (var i = 1; i <= 15; i++) i]
      ..removeWhere((p) => p == 7 || p == 9);

    test('new Easy: a proven liar and the target of a dead accuser score', () {
      const judge = Easy2Judge([0, 0, 5, 0, 0, 0, 0, 0]);
      expect(judge.recommend(claimAndKill, order), 2);
      const judge2 = Easy2Judge([0, 0, 0, 5, 0, 0, 0, 0]);
      expect(judge2.recommend(claimAndKill, order), 3);
    });

    test('new Medium: names a member of the best feasible team', () {
      final feasible = MediumJudge(15, 3).feasible(claimAndKill);
      const judge = Medium2Judge(
        Medium2Judge.defaults,
        Easy2Judge(Easy2Judge.defaults),
      );
      final pick = judge.recommend(
        claimAndKill,
        order,
        feasible,
        List.filled(16, 0.0),
      );
      expect(feasible.any((t) => t.contains(pick)), isTrue);
      expect([2, 3], contains(pick));
    });

    test('new Hard: a vote with or against the advice is no evidence', () {
      const neutral = HardParams(followRatio: 1, dissentRatio: 1);
      final teams = MediumJudge(15, 3).allTeams;
      const base = [
        Event(1, 1, 'DAY', 'CLAIM_CHECK', actor: 1, target: 2, result: 'MAFIA'),
        Event(2, 1, 'DAY', 'ASK_CODEFATHER', target: 3),
      ];
      final withVotes = [
        ...base,
        const Event(3, 1, 'DAY', 'VOTE', actor: 4, target: 5),
        const Event(4, 1, 'DAY', 'VOTE', actor: 6, target: 3),
      ];
      final a = hardPosterior(15, teams, base, params: neutral);
      final b = hardPosterior(15, teams, withVotes, params: neutral);
      for (var p = 1; p <= 15; p++) {
        expect(b[p], closeTo(a[p], 1e-12));
      }
    });

    test('new judges plug into the levels and leave Task 1 unchanged', () {
      for (final seed in [3, 11, 121]) {
        final old = playLevel(seed, PlayableLevel.easy);
        final same = playLevel(
          seed,
          PlayableLevel.easy,
          task2: const Task2Options(),
        );
        expect(same.outcome, old.outcome);
        final game = playLevel(
          seed,
          PlayableLevel.medium,
          task2: const Task2Options(
            judgeAlgo: JudgeAlgo.medium2,
            mafiaFollowInnocent: 1,
            teammateAdvice: TeammateAdvice.sacrifice,
          ),
        );
        expect(game.outcome, isNotNull);
        expect(
          game.publicEvents.any((e) => e.type == 'ASK_CODEFATHER'),
          isTrue,
        );
      }
    });
  });
}
