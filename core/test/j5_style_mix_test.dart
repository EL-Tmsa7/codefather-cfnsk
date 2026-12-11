// Goal J5: the gym of Mafia styles and the judge that keeps several styles.
import 'package:codefather_core/match.dart';
import 'package:codefather_core/medium.dart';
import 'package:codefather_core/playable_levels.dart';
import 'package:codefather_core/reverse_plan.dart';
import 'package:codefather_core/style_mix.dart';
import 'package:codefather_core/hard_opening.dart' show teamCoVotes, teamPairs;
import 'package:codefather_core/judge.dart';
import 'package:codefather_core/judges.dart';
import 'package:codefather_core/room/bot_brain.dart' show appRotation;
import 'package:codefather_core/task2.dart';
import 'package:codefather_core/task2_judges.dart';
import 'package:test/test.dart';

import 'j4_reverse_plan_test.dart' show j3Mafia, smartJ3;

List<int> mafiaOf(Match m) => [
  for (final s in m.roles.keys)
    if (m.roles[s] == Role.mafia) s,
]..sort();

/// Day accusations of a Mafia member against a teammate, per accuser.
Map<int, int> teammateAccusations(Match m) {
  final out = <int, int>{};
  for (final e in m.publicEvents) {
    if (e.type == 'ACCUSE' &&
        e.phase == 'DAY' &&
        m.roles[e.actor] == Role.mafia &&
        m.roles[e.target] == Role.mafia) {
      out.update(e.actor!, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return out;
}

void main() {
  group('gym switches', () {
    test('off by default: the same match as before J5', () {
      for (final level in [PlayableLevel.dumb, PlayableLevel.hard]) {
        for (final seed in [3, 4]) {
          final off = playLevel(seed, level, task2: smartJ3);
          final gym = playLevel(
            seed,
            level,
            task2: smartJ3.copyWith(cunning: j3Mafia.withGym()),
          );
          expect(
            [for (final e in gym.narrator) '${e.type}${e.actor}${e.target}'],
            [for (final e in off.narrator) '${e.type}${e.actor}${e.target}'],
          );
        }
      }
    });

    test('careless: Mafia speeches name random players, teammates too', () {
      var careless = 0, onMates = 0;
      for (var seed = 1; seed <= 20; seed++) {
        final m = playLevel(
          seed,
          PlayableLevel.dumb,
          task2: smartJ3.copyWith(cunning: j3Mafia.withGym(carelessRate: 1)),
          onTactics: (t) => careless += t['careless'] ?? 0,
        );
        onMates += teammateAccusations(m).values.fold(0, (a, b) => a + b);
      }
      expect(careless, greaterThan(100));
      expect(onMates, greaterThan(5));
    });

    test('always claims: the fake Detective claims on every day it speaks', () {
      var days = 0, claimed = 0;
      for (var seed = 1; seed <= 20; seed++) {
        final m = playLevel(
          seed,
          PlayableLevel.dumb,
          task2: smartJ3.copyWith(cunning: j3Mafia.withGym(alwaysClaim: true)),
        );
        final speeches = [
          for (final e in m.publicEvents)
            if (e.phase == 'DAY' &&
                (e.type == 'ACCUSE' || e.type == 'CLAIM_CHECK') &&
                e.actor != null)
              e,
        ];
        final persona = speeches
            .where(
              (e) => e.type == 'CLAIM_CHECK' && m.roles[e.actor] == Role.mafia,
            )
            .firstOrNull
            ?.actor;
        expect(persona, isNotNull, reason: 'seed $seed');
        for (final e in speeches.where((e) => e.actor == persona)) {
          days++;
          if (e.type == 'CLAIM_CHECK') claimed++;
        }
      }
      expect(days, greaterThan(40));
      expect(claimed, days);
    });

    test('a mixed team: each member plays its own style', () {
      final seller = j3Mafia.withSell(1);
      final cp = j3Mafia.withGym(members: [seller, j3Mafia, j3Mafia]);
      var sellers = 0, matches = 0;
      for (var seed = 1; seed <= 30; seed++) {
        final m = playLevel(
          seed,
          PlayableLevel.dumb,
          task2: smartJ3.copyWith(cunning: cp),
        );
        final byActor = teammateAccusations(m);
        if (byActor.isEmpty) continue;
        matches++;
        // Only one member ever accuses a teammate on a non-sacrifice day;
        // the seller does it every day while a teammate lives.
        final top = byActor.values.reduce((a, b) => a > b ? a : b);
        if (top >= 2) sellers++;
      }
      expect(matches, greaterThan(20));
      expect(sellers / matches, greaterThan(.7));
    });
  });

  test('with the right sell guess every move of a selling Mafia is '
      'explained (no probability 0); without it some are not', () {
    final cp = j3Mafia.withSell(.3);
    var zeroWith = 0, zeroWithout = 0, counted = 0;
    for (var seed = 1; seed <= 30; seed++) {
      final m = playLevel(
        seed,
        PlayableLevel.dumb,
        task2: smartJ3.copyWith(cunning: cp),
      );
      final team = mafiaOf(m);
      final pub = m.publicEvents.toList();
      final knowing = ReverseParams.knowing(j3Mafia, stray: 0);
      final withSell = ReverseParams.fromValues([...knowing.values]..[11] = .3);
      for (final (kind, p, _) in ReversePlanner(
        withSell,
        j3Mafia,
      ).explainMafia(pub, team)) {
        counted++;
        if (p == 0) zeroWith++;
        expect(kind, isIn(['night', 'mafia']));
      }
      for (final (_, p, _) in ReversePlanner(
        knowing,
        j3Mafia,
      ).explainMafia(pub, team)) {
        if (p == 0) zeroWithout++;
      }
    }
    expect(counted, greaterThan(300));
    expect(zeroWith, 0);
    expect(zeroWithout, greaterThan(10));
  });

  test('a mix of one style is exactly J4\'s planner', () {
    for (final level in [PlayableLevel.dumb, PlayableLevel.hard]) {
      final m = playLevel(11, level, task2: smartJ3);
      final events = m.publicEvents.toList();
      final teams = MediumJudge(15, 3).feasible(events);
      const p = ReverseParams(scale: 2, threat: 2, nightTemp: .05);
      final clears = level == PlayableLevel.hard ? 3 : null;
      final j4 = ReversePlanner(p, j3Mafia, clearsThroughDay: clears);
      final mix = StyleMix(
        const MixOptions(styles: [p], scale: 2),
        j3Mafia,
        clearsThroughDay: clears,
      );
      final a = j4.scores(events, teams);
      final b = mix.scores(events, teams);
      for (var s = 1; s <= 15; s++) {
        expect(b[s], closeTo(a[s], 1e-9));
      }
      j4.load(events);
      mix.load(events);
      for (final t in teams.take(40)) {
        expect(mix.dayScore(t), closeTo(j4.dayScore(t), 1e-9));
      }
    }
  });

  test('a mix of two styles lies between them, and each style alone is '
      'kept for the «مسكتكم» check', () {
    final m = playLevel(
      5,
      PlayableLevel.dumb,
      task2: smartJ3.copyWith(cunning: j3Mafia.withSell(.3)),
    );
    final events = m.publicEvents.toList();
    final teams = MediumJudge(15, 3).feasible(events);
    const a = ReverseParams(threat: 2, nightTemp: .05);
    const b = ReverseParams(threat: 2, nightTemp: .05, sellRate: .3);
    final mix = StyleMix(const MixOptions(styles: [a, b]), j3Mafia);
    final s = mix.scores(events, teams);
    expect(s.fold(0.0, (x, y) => x + y), closeTo(3, 1e-9));
    expect(mix.componentScores.length, 2);
    final sa = ReversePlanner(a, j3Mafia).scores(events, teams);
    final sb = ReversePlanner(b, j3Mafia).scores(events, teams);
    for (var i = 1; i <= 15; i++) {
      expect(mix.componentScores[0][i], closeTo(sa[i], 1e-9));
      expect(mix.componentScores[1][i], closeTo(sb[i], 1e-9));
    }
    // The member reading is a proper mix too.
    final each = StyleMix(
      const MixOptions(styles: [a, b], memberMix: .5),
      j3Mafia,
    ).scores(events, teams);
    expect(each.fold(0.0, (x, y) => x + y), closeTo(3, 1e-9));
  });

  test('topAre: the named players strictly above every other living one', () {
    final s = List.filled(16, 0.0)
      ..[1] = .99
      ..[2] = .98
      ..[3] = .5
      ..[4] = .5;
    expect(topAre([1, 2], [1, 2, 3, 4], s), isTrue);
    expect(topAre([1, 3], [1, 2, 3, 4], s), isFalse);
    expect(topAre([1, 2, 3], [1, 2, 3, 4], s), isFalse); // tie with 4
    expect(topAre([1, 2], [1, 2, 3, 4], s, floor: .985), isFalse);
    expect(topAre([1], [1, 5], s), isTrue);
  });

  test('«مسكتكم» checks only remove announcements, never add one', () {
    final style = ReverseParams.knowing(j3Mafia);
    final base = smartJ3.copyWith(
      reverse: ReverseParams.fromValues([...style.values]..[7] = 2),
      assumedFakeClears: 0,
      newRules: const NewRules(gotchaThreshold: .9999),
      openingEveryHint: true,
      openingAnnouncement: true,
    );
    final mix = MixOptions(
      styles: [
        style,
        ReverseParams.fromValues([...style.values]..[11] = .2),
      ],
      scale: 2,
    );
    final open = base.copyWith(mix: mix);
    final checked = base.copyWith(
      mix: mix.copyWith(styleCheck: true, oldModelCheck: true),
    );
    var plain = 0, guarded = 0;
    for (var seed = 1; seed <= 40; seed++) {
      playLevel(
        seed,
        PlayableLevel.hard,
        task2: open,
        onGotcha: (_, _, _) => plain++,
      );
      playLevel(
        seed,
        PlayableLevel.hard,
        task2: checked,
        onGotcha: (_, _, _) => guarded++,
      );
    }
    expect(plain, greaterThan(5));
    expect(guarded, lessThanOrEqualTo(plain));
  });

  test('Scout J5 rules read only revealed Mafia; off with ten weights', () {
    Event e(int r, String type, {int? actor, int? target, String? result}) =>
        Event(0, r, 'DAY', type, actor: actor, target: target, result: result);
    final events = [
      e(1, 'ACCUSE', actor: 1, target: 2), // 1 later revealed Mafia
      e(1, 'ACCUSE', actor: 3, target: 1),
      e(1, 'VOTE', actor: 1, target: 5),
      e(1, 'VOTE', actor: 4, target: 5),
      e(1, 'VOTE', actor: 6, target: 7),
      e(1, 'ROLE_REVEAL', target: 1, result: 'MAFIA'),
    ];
    final seats = [for (var s = 1; s <= 7; s++) s];
    final ten = [...Easy2Judge.defaults, 0.0, 0.0];
    final off = Easy2Judge(ten).points(events, seats);
    final on = Easy2Judge([...ten, 1, 10, 100]).points(events, seats);
    expect(on[2]! - off[2]!, 1); // named by revealed Mafia 1
    expect(on[5]! - off[5]!, 1); // voted for by 1 on a free day
    expect(on[3]! - off[3]!, 10); // named the revealed Mafia
    expect(on[4]! - off[4]!, 100); // voted with the revealed Mafia
    expect(on[6]! - off[6]!, 0);
    expect(on[7]! - off[7]!, 0);
  });

  test('rotation: each match the Mafia play one style, picked by the seed', () {
    final a = j3Mafia.withSell(.2), b = j3Mafia.withGym(carelessRate: 1);
    final cp = j3Mafia.withGym(rotation: [a, b]);
    final picks = {
      for (var seed = 1; seed <= 40; seed++) identical(cp.forMatch(seed), a),
    };
    expect(picks, {true, false});
    expect(identical(j3Mafia.forMatch(7), j3Mafia), isTrue);
    for (final seed in [3, 9]) {
      final rotated = playLevel(
        seed,
        PlayableLevel.dumb,
        task2: smartJ3.copyWith(cunning: cp),
      );
      final direct = playLevel(
        seed,
        PlayableLevel.dumb,
        task2: smartJ3.copyWith(cunning: cp.forMatch(seed)),
      );
      expect(
        [for (final e in rotated.narrator) '${e.type}${e.actor}${e.target}'],
        [for (final e in direct.narrator) '${e.type}${e.actor}${e.target}'],
      );
    }
  });

  test('the app Codefather J5 gives the simulator\'s hint (app bots, room '
      'rules)', () {
    const sim = Task2Options(
      mafiaFollowInnocent: 1,
      teammateAdvice: TeammateAdvice.sacrifice,
      judge: codefatherJ3Params,
      openingEveryHint: true,
      openingAnnouncement: true,
      smartVotes: true,
      cunning: appRotation,
      reverse: codefatherJ4Reverse,
      assumedFakeClears: 0,
      mix: codefatherJ5Mix,
      newRules: NewRules(gotchaThreshold: codefatherRoomGotcha),
    );
    var compared = 0;
    for (var seed = 1; seed <= 10; seed++) {
      final app = <int, int?>{};
      final m = playLevel(
        seed,
        PlayableLevel.hard,
        task2: sim,
        onHintState: (game, living, weights, first) {
          final raw = game.narrator.toList();
          app[game.round] = JudgeAdvisor(JudgeId.codefather, smartBots: true)
              .advise(
                raw,
                living,
                ordinaryWeights: weights,
                pairs: teamPairs(raw),
                coVotes: teamCoVotes(raw),
              )
              .target;
        },
      );
      final pub = m.publicEvents.toList();
      final announced = pub
          .where((e) => e.type == 'CODEFATHER_ANNOUNCE')
          .map((e) => e.round)
          .firstOrNull;
      for (final e in pub.where((e) => e.type == 'ASK_CODEFATHER')) {
        if (announced != null && e.round >= announced) continue;
        expect(app[e.round], e.target, reason: 'seed $seed round ${e.round}');
        compared++;
      }
    }
    expect(compared, greaterThan(10));
  });

  test('the app Informant J5 reads the mix it was tuned and measured with '
      '(each style keeps at least 5% unexplained, whole-team reading)', () {
    expect(informantJ5Mix.memberMix, 0);
    expect(informantJ5Mix.scale, 2);
    expect(informantJ5Mix.styles.length, codefatherJ5Styles.length);
    for (var i = 0; i < codefatherJ5Styles.length; i++) {
      final cf = codefatherJ5Styles[i].values;
      final inf = informantJ5Mix.styles[i].values;
      for (var k = 0; k < cf.length; k++) {
        expect(
          inf[k],
          k == 6 ? (cf[6] < .05 ? .05 : cf[6]) : cf[k],
          reason: 'style $i value $k',
        );
      }
    }
  });
}
