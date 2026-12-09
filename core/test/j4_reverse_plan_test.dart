import 'package:codefather_core/cunning.dart';
import 'package:codefather_core/judge.dart';
import 'package:codefather_core/match.dart';
import 'package:codefather_core/medium.dart';
import 'package:codefather_core/playable_levels.dart';
import 'package:codefather_core/reverse_plan.dart';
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
