import 'dart:math';

import 'package:codefather_core/cunning.dart';
import 'package:codefather_core/hard_opening.dart' show teamPairs;
import 'package:codefather_core/judge.dart';
import 'package:codefather_core/judges.dart';
import 'package:codefather_core/match.dart';
import 'package:codefather_core/medium.dart';
import 'package:codefather_core/playable_levels.dart';
import 'package:codefather_core/reverse_plan.dart';
import 'package:codefather_core/room/judge_view.dart';
import 'package:codefather_core/task2.dart';
import 'package:codefather_core/task2_judges.dart';
import 'package:test/test.dart';

/// The J3 final Mafia and village settings (results/j3/hill_*_best.txt).
const j3Mafia = CunningParams(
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

const smartJ3 = Task2Options(
  mafiaFollowInnocent: 1,
  teammateAdvice: TeammateAdvice.sacrifice,
  smartVotes: true,
  cunning: j3Mafia,
);

void main() {
  group('pTop3 (the bots\' pick among their three top suspects)', () {
    test('weights inside the top three, nothing outside', () {
      final v = {1: .5, 2: .3, 3: .2, 4: .1};
      final pool = [1, 2, 3, 4];
      expect(pTop3(1, pool, v), closeTo(.5, 1e-12));
      expect(pTop3(3, pool, v), closeTo(.2, 1e-12));
      expect(pTop3(4, pool, v), 0);
      expect(pTop3(9, pool, v), 0);
    });
    test('ties at the edge share the free places', () {
      final v = {1: .4, 2: .2, 3: .2, 4: .2};
      final pool = [1, 2, 3, 4];
      // Two places for three tied players; the total is fixed (.8).
      expect(pTop3(2, pool, v), closeTo(2 / 3 * .2 / .8, 1e-12));
      final sum = pool.fold(0.0, (a, s) => a + pTop3(s, pool, v));
      expect(sum, closeTo(1, 1e-12));
    });
    test('all zero: uniform over the top three', () {
      final v = {1: 0.0, 2: 0.0, 3: 0.0, 4: 0.0};
      final pool = [1, 2, 3, 4];
      expect(pTop3(1, pool, v), closeTo(.75 / 3, 1e-12));
    });
  });

  test('the playbook explains every real move of the true team '
      '(no move gets probability 0)', () {
    for (final level in [PlayableLevel.dumb, PlayableLevel.hard]) {
      var counted = 0;
      for (var seed = 1; seed <= 40; seed++) {
        final m = playLevel(seed, level, task2: smartJ3);
        final team = [
          for (final s in m.roles.keys)
            if (m.roles[s] == Role.mafia) s,
        ];
        final planner = ReversePlanner(
          ReverseParams.knowing(j3Mafia, stray: 0),
          j3Mafia,
          clearsThroughDay: level == PlayableLevel.hard ? 3 : null,
        );
        for (final (kind, round, seat, p) in planner.explain(
          m.publicEvents.toList(),
          team,
        )) {
          counted++;
          expect(p, greaterThan(0), reason: '$level $seed $kind $round $seat');
        }
      }
      expect(counted, greaterThan(1000));
    }
  });

  test('reverse planning gives every seat a share and the shares sum to 3', () {
    final m = playLevel(7, PlayableLevel.dumb, task2: smartJ3);
    final events = m.publicEvents.toList();
    final teams = MediumJudge(15, 3).feasible(events);
    final s = ReversePlanner(
      const ReverseParams(),
      j3Mafia,
    ).scores(events, teams);
    expect(s.fold(0.0, (a, b) => a + b), closeTo(3, 1e-9));
    expect(s.every((x) => x >= 0 && x <= 1 + 1e-9), isTrue);
  });

  test('Scout with the eight old weights gives the old points', () {
    final m = playLevel(3, PlayableLevel.easy, task2: smartJ3);
    final events = m.publicEvents.toList();
    final seats = [for (var s = 1; s <= 15; s++) s];
    final old = const Easy2Judge(Easy2Judge.defaults).points(events, seats);
    final j4 = const Easy2Judge([
      ...Easy2Judge.defaults,
      0,
      0,
    ]).points(events, seats);
    expect(j4, old);
  });

  test('the app judges (smarter bots, J5 since 10 December) read the room '
      'view as the full log, and Scout names a seat with the most points', () {
    var states = 0;
    for (final (id, level) in [
      (JudgeId.scout, PlayableLevel.easy),
      (JudgeId.informant, PlayableLevel.medium),
      (JudgeId.codefather, PlayableLevel.hard),
    ]) {
      for (final seed in [31, 32, 33]) {
        playLevel(
          seed,
          level,
          task2: smartJ3,
          onHintState: (game, living, weights, first) {
            final raw = game.narrator;
            final alive = <int, Set<int>>{};
            for (final e in raw) {
              if (e.visibility == 'ALL' &&
                  e.actor != null &&
                  (e.type == 'ACCUSE' || e.type == 'CLAIM_CHECK')) {
                (alive[e.round] ??= {}).add(e.actor!);
              }
            }
            final pairs = teamPairs(raw);
            final a = JudgeAdvisor(
              id,
              smartBots: true,
            ).advise(raw, living, ordinaryWeights: weights, pairs: pairs);
            final b = JudgeAdvisor(id, smartBots: true).advise(
              judgeView(raw, alive),
              living,
              ordinaryWeights: weights,
              pairs: pairs,
            );
            expect(b.target, a.target, reason: '${id.name} seed $seed');
            for (final s in living) {
              expect(b.suspicion[s], closeTo(a.suspicion[s]!, 1e-9));
            }
            if (id == JudgeId.scout) {
              final p = const Easy2Judge(
                scoutJ5Weights,
              ).points(raw.where((e) => e.visibility == 'ALL'), living);
              expect(p[a.target], p.values.reduce(max));
            }
            states++;
          },
        );
      }
    }
    expect(states, greaterThan(10));
  });

  test('no judge reads hidden information: the full log (roles dealt, '
      'night actions, checks) gives the same advice as the public log', () {
    var states = 0;
    for (final (id, level) in [
      (JudgeId.scout, PlayableLevel.easy),
      (JudgeId.informant, PlayableLevel.medium),
      (JudgeId.codefather, PlayableLevel.hard),
    ]) {
      for (final seed in [41, 42]) {
        playLevel(
          seed,
          level,
          task2: smartJ3,
          onHintState: (game, living, weights, first) {
            final raw = game.narrator.toList();
            expect(raw.any((e) => e.visibility != 'ALL'), isTrue);
            final public = raw.where((e) => e.visibility == 'ALL').toList();
            final pairs = teamPairs(public);
            final a = JudgeAdvisor(
              id,
              smartBots: true,
            ).advise(raw, living, ordinaryWeights: weights, pairs: pairs);
            final b = JudgeAdvisor(
              id,
              smartBots: true,
            ).advise(public, living, ordinaryWeights: weights, pairs: pairs);
            expect(b.target, a.target, reason: '${id.name} seed $seed');
            for (final s in living) {
              expect(b.suspicion[s], closeTo(a.suspicion[s]!, 1e-12));
            }
            states++;
          },
        );
      }
    }
    expect(states, greaterThan(5));
  });

  test('check Mafia that accuses a teammate: off by default, on when set', () {
    final off = playLevel(5, PlayableLevel.hard, task2: smartJ3);
    final zero = playLevel(
      5,
      PlayableLevel.hard,
      task2: smartJ3.copyWith(cunning: j3Mafia.withSell(0)),
    );
    expect(
      [for (final e in zero.narrator) '${e.type}${e.actor}${e.target}'],
      [for (final e in off.narrator) '${e.type}${e.actor}${e.target}'],
    );
    var sells = 0;
    for (var seed = 1; seed <= 20; seed++) {
      final m = playLevel(
        seed,
        PlayableLevel.hard,
        task2: smartJ3.copyWith(cunning: j3Mafia.withSell(.5)),
      );
      for (final e in m.publicEvents) {
        if (e.type == 'ACCUSE' &&
            m.roles[e.actor] == Role.mafia &&
            m.roles[e.target] == Role.mafia) {
          sells++;
        }
      }
    }
    expect(sells, greaterThan(20));
  });

  test('Scout J4 rule: a player is silent with his teammates', () {
    // Seat 1 accuses 2, 2 accuses 3; seat 1 and 3 never named each other.
    final events = [
      const Event(1, 1, 'DAY', 'ACCUSE', actor: 1, target: 2),
      const Event(2, 1, 'DAY', 'ACCUSE', actor: 2, target: 3),
    ];
    final p = const Easy2Judge([
      0, 0, 0, 0, 0, 0, 0, 0, //
      1, 0,
    ]).points(events, [1, 2, 3]);
    expect(p, {1: 1.0, 2: 0.0, 3: 1.0});
  });
}
