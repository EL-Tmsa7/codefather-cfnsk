import 'package:codefather_core/event_labels.dart';
import 'package:codefather_core/judge.dart';
import 'package:codefather_core/judges.dart';
import 'package:codefather_core/match.dart';
import 'package:codefather_core/playable_levels.dart';
import 'package:test/test.dart';

Match dayMatch() {
  final m = Match.deal(15, 3, 7)..matchId = 'm-7';
  m.humans.add(5);
  final mafia = m.members(Role.mafia);
  final doctor = m.members(Role.doctor).first;
  final detective = m.members(Role.detective).first;
  final victim = m.alive.firstWhere(
    (p) => !mafia.contains(p) && p != doctor && p != detective,
  );
  m.resolveNight(
    {for (final p in mafia) p: victim},
    m.alive.firstWhere((p) => p != doctor && p != victim),
    m.alive.firstWhere((p) => p != detective),
  );
  return m;
}

/// Public log where seats 1 and 2 were revealed Mafia and a night victim
/// (seat 4, so proven innocent) had claimed that seat 3 is Mafia.
List<Event> caughtLog() => [
  const Event(1, 1, 'DAY', 'CLAIM_CHECK', actor: 4, target: 3, result: 'MAFIA'),
  const Event(2, 1, 'DAY', 'ELIMINATE', target: 1),
  const Event(3, 1, 'DAY', 'ROLE_REVEAL', target: 1, result: 'MAFIA'),
  const Event(4, 2, 'NIGHT', 'NIGHT_START'),
  const Event(5, 2, 'DAY', 'DEATH_ANNOUNCE', target: 4),
  const Event(6, 2, 'DAY', 'ROLE_REVEAL', target: 4, result: 'CITIZEN'),
  const Event(7, 2, 'DAY', 'ELIMINATE', target: 2),
  const Event(8, 2, 'DAY', 'ROLE_REVEAL', target: 2, result: 'MAFIA'),
  const Event(9, 3, 'NIGHT', 'NIGHT_START'),
];

void main() {
  group('events (P02-02)', () {
    test('export carries match_id and the true is_bot value', () {
      final m = dayMatch();
      final rows = m.exportRows();
      expect(rows.every((r) => r['match_id'] == 'm-7'), isTrue);
      m.claimInnocent(5);
      m.claimInnocent(6);
      final last = m.exportRows().reversed.take(2).toList();
      expect(last[1]['is_bot'], isFalse); // seat 5 is human
      expect(last[0]['is_bot'], isTrue);
    });

    test('role claim, innocence claim and check claim are public', () {
      final m = dayMatch();
      final speaker = m.alive.first;
      m.claimRole(speaker, Role.detective);
      m.claimInnocent(speaker);
      m.claimCheck(speaker, m.alive.last, mafia: true);
      final types = m.publicEvents.map((e) => e.type).toList();
      expect(
        types,
        containsAllInOrder(['CLAIM_ROLE', 'CLAIM_INNOCENT', 'CLAIM_CHECK']),
      );
      expect(
        m.publicEvents.firstWhere((e) => e.type == 'CLAIM_ROLE').claimedRole,
        'DETECTIVE',
      );
    });

    test('dead players and night time cannot speak', () {
      final m = dayMatch();
      final dead = m.roles.keys.firstWhere((p) => !m.alive.contains(p));
      expect(() => m.claimInnocent(dead), throwsStateError);
      m.resolveDay({for (final p in m.alive) p: 0});
      expect(() => m.claimInnocent(m.alive.first), throwsStateError);
    });

    test('ASK_CODEFATHER keeps the requester and the percentage', () {
      final m = dayMatch();
      final asker = m.alive.first, named = m.alive.last;
      m.logAdvice(asker, named, .8123);
      final e = m.publicEvents.last;
      expect(
        [e.type, e.actor, e.target, e.result],
        ['ASK_CODEFATHER', asker, named, '81.2%'],
      );
    });

    test('every event type of a played match has an Arabic label', () {
      final m = playLevel(121, PlayableLevel.hard);
      for (final e in m.narrator) {
        expect(eventLabel(e, (s) => 'س$s'), isNot(e.type), reason: e.type);
      }
    });
  });

  group('seven judges', () {
    test('names and levels', () {
      expect(JudgeId.values.length, 7);
      // In the game: Scout, Informant, Codefather (10 and 11 December).
      expect(JudgeId.playable, [
        JudgeId.scout,
        JudgeId.informant,
        JudgeId.codefather,
      ]);
      expect(JudgeId.codefather.arabic, 'الكود فاذر');
      expect(JudgeAdvisor(JudgeId.codefather).threshold, .74);
      expect(JudgeAdvisor(JudgeId.boss).threshold, .95);
      expect(JudgeAdvisor(JudgeId.scout).threshold, isNull);
    });

    test('each judge names a living seat with suspicion in [0, 1]', () {
      final m = dayMatch();
      m.claimCheck(m.alive.first, m.alive.last, mafia: true);
      final living = m.alive.toList();
      for (final id in JudgeId.values) {
        final a = JudgeAdvisor(id, seed: 1).advise(m.narrator, living);
        expect(living, contains(a.target), reason: id.name);
        expect(a.suspicion.keys.toSet(), living.toSet(), reason: id.name);
        expect(
          a.suspicion.values.every((v) => v >= 0 && v <= 1),
          isTrue,
          reason: id.name,
        );
      }
    });

    test('the announcement fires once, only from a question (11, 14)', () {
      final living = [3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];
      final judge = JudgeAdvisor(JudgeId.codefather);
      // Strong public-vote evidence against seat 3 (log-likelihood ratio).
      final votes = List.filled(16, 0.0)..[3] = 6;
      expect(judge.advise(caughtLog(), living).announced, isEmpty);
      final first = judge.advise(caughtLog(), living, ordinaryWeights: votes);
      expect(first.announced, [3]);
      expect(first.target, 3);
      final second = judge.advise(caughtLog(), living, ordinaryWeights: votes);
      expect(second.announced, isEmpty);
      expect(judge.announced, isTrue);
    });

    test('judges without a threshold never announce', () {
      final living = [3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];
      for (final id in [
        JudgeId.rookie,
        JudgeId.mentor,
        JudgeId.scout,
        JudgeId.informant,
      ]) {
        expect(JudgeAdvisor(id).advise(caughtLog(), living).announced, isEmpty);
      }
    });
  });
  test('every named judge plays a full simulated match', () {
    for (final j in JudgeId.values) {
      expect(
        playJudge(5, j, smartMafia: true).outcome,
        isNotNull,
        reason: j.name,
      );
    }
  });
  test('J1 Codefather: speech-model suspicion on simulated hints', () {
    var checked = 0;
    for (final seed in [11, 12, 13]) {
      playJudge(
        seed,
        JudgeId.codefather,
        smartMafia: true,
        onHintState: (game, living, weights, first) {
          final a = JudgeAdvisor(
            JudgeId.codefather,
          ).advise(game.narrator, living, ordinaryWeights: weights);
          final values = a.suspicion.values;
          expect(values.every((v) => v.isFinite && v >= 0 && v <= 1), isTrue);
          expect(living, contains(a.target));
          checked++;
        },
      );
    }
    expect(checked, greaterThan(0));
  });
}
