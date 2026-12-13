// The rule tests written by a teammate (Khaled, Task 2: 22 cases from the
// Task 1 rules file, §6–§9). The cases that live in the engine are checked
// here on lib/match.dart; the cases that belong to the room (timeouts, the
// hint button, the announcement, what each player sees) are already covered
// by test/g1_engine_test.dart and test/g2_room_test.dart, under the room
// rules that replaced some Task 1 rules (see the study file).
import 'dart:math';

import 'package:test/test.dart';

import '../lib/match.dart';

// Nine seats: three Mafia, the Doctor, the Detective, four citizens.
Match nine() => Match.withRoles({
  1: Role.mafia,
  2: Role.mafia,
  3: Role.mafia,
  4: Role.doctor,
  5: Role.detective,
  6: Role.citizen,
  7: Role.citizen,
  8: Role.citizen,
  9: Role.citizen,
}, Random(1));

Map<int, int> abstain(Match g) => {for (final p in g.alive) p: 0};
Map<int, int> mafiaOn(Match g, int target) => {
  for (final p in g.members(Role.mafia)) p: target,
};
List<String> types(Match g) => g.narrator.map((e) => e.type).toList();

void main() {
  test('T-01 §9.1: the Doctor cannot protect himself', () {
    final g = nine();
    final before = g.narrator.length;
    expect(() => g.resolveNight(mafiaOn(g, 6), 4, null), throwsArgumentError);
    expect(g.narrator.length, before, reason: 'nothing is recorded');
    g.resolveNight(mafiaOn(g, 6), 7, null);
    expect(g.alive.contains(6), isFalse);
  });

  test('T-02 §9.2: no protection of the same player two nights in a row', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 6), 7, null);
    g.resolveDay(abstain(g));
    expect(() => g.resolveNight(mafiaOn(g, 8), 7, null), throwsArgumentError);
    g.resolveNight(mafiaOn(g, 8), 9, null);
    expect(g.alive.contains(8), isFalse);
  });

  test('T-03 §9.3: a top tie among the Mafia cancels the attack', () {
    final g = nine();
    g.resolveNight({1: 6, 2: 7, 3: 0}, 8, null);
    expect(g.alive.length, 9, reason: 'nobody dies');
    expect(g.publicEvents.last.type, 'NO_DEATH_ANNOUNCE');
    expect(g.targetless, 1);
    expect(types(g).where((t) => t == 'NIGHT_START').length, 1,
        reason: 'no revote');
  });

  test('T-04 §9.4 §7: three nights without a target lose for the Mafia', () {
    final g = nine();
    for (var night = 1; night <= 3; night++) {
      g.resolveNight(mafiaOn(g, 0), 5 + night, null);
      if (night < 3) g.resolveDay(abstain(g));
    }
    expect(g.outcome, Outcome.village);
    expect(g.narrator.last.note, 'THREE_TARGETLESS_NIGHTS');
    expect(types(g).contains('MAFIA_WARNING'), isTrue,
        reason: 'the Mafia are warned before the third choice');
    expect(() => g.resolveDay(abstain(g)), throwsStateError,
        reason: 'no vote after the end');
  });

  test('T-05 §9.5: checking the Doctor gives "not Mafia", privately', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 6), 7, 4);
    final result = g.narrator.lastWhere((e) => e.type == 'DETECTIVE_RESULT');
    expect(result.result, 'NOT_MAFIA');
    expect(result.visibility, 'DETECTIVE');
    expect(g.publicEvents.any((e) => e.result == 'DOCTOR'), isFalse);
  });

  test('T-06 §9.6: a dying Detective gets his result before the morning', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 5), 7, 1);
    final t = types(g);
    expect(t.indexOf('DETECTIVE_RESULT'), lessThan(t.indexOf('DEATH_ANNOUNCE')));
    expect(
      g.narrator.lastWhere((e) => e.type == 'DETECTIVE_RESULT').result,
      'MAFIA',
    );
    expect(g.alive.contains(5), isFalse);
    expect(() => g.claimRole(5, Role.detective), throwsStateError,
        reason: 'the dead cannot speak');
  });

  test('T-07 §9.7: a top tie in the day vote expels nobody', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 6), 6, null);
    g.resolveDay({...abstain(g), 1: 7, 2: 7, 3: 8, 4: 8});
    expect(g.publicEvents.last.type, 'VOTE_TIE');
    expect(g.alive.length, 9);
  });

  test('T-08 §9.8: when everyone abstains, nobody is expelled', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 6), 6, null);
    g.resolveDay(abstain(g));
    expect(g.publicEvents.last.type, 'NO_VOTES');
    expect(g.alive.length, 9);
  });

  test('T-09 §9.8: 2 votes beat 1 even if most abstain', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 6), 6, null);
    g.resolveDay({...abstain(g), 1: 6, 2: 6, 3: 7});
    expect(g.publicEvents.last.type, 'ELIMINATE');
    expect(g.publicEvents.last.target, 6);
    expect(g.alive.contains(6), isFalse);
  });

  test('T-10 §9.9: nobody can vote for himself', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 6), 6, null);
    final before = g.narrator.length;
    expect(() => g.resolveDay({...abstain(g), 4: 4}), throwsArgumentError);
    expect(g.narrator.length, before);
  });

  test('T-11 §9.10 §7: expelling the last Mafia ends the match at once', () {
    final g = Match.withRoles({
      1: Role.mafia,
      2: Role.doctor,
      3: Role.detective,
      4: Role.citizen,
      5: Role.citizen,
      6: Role.citizen,
    }, Random(1));
    g.resolveNight({1: 4}, 4, null);
    g.resolveDay({1: 0, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1});
    expect(g.outcome, Outcome.village);
    expect(g.narrator.last.note, 'LAST_MAFIA_OUT');
    expect(() => g.resolveNight({}, null, null), throwsStateError);
  });

  test('T-12 §9.11 §7: parity after the night ends the match before a vote',
      () {
    final g = Match.withRoles({
      1: Role.mafia,
      2: Role.mafia,
      3: Role.doctor,
      4: Role.detective,
      5: Role.citizen,
    }, Random(0));
    g.resolveNight({1: 3, 2: 3}, 5, 1);
    expect(g.outcome, Outcome.mafia);
    expect(g.narrator.last.note, 'PARITY');
    expect(() => g.resolveDay(abstain(g)), throwsStateError);
  });

  test('T-13 §9.12: two Detective claims stay claims; none is confirmed', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 6), 6, 1);
    g.claimRole(1, Role.detective);
    g.claimRole(5, Role.detective);
    final claims =
        g.publicEvents.where((e) => e.type == 'CLAIM_ROLE').toList();
    expect(claims.map((e) => e.actor), [1, 5]);
    expect(claims.every((e) => e.claimedRole == 'DETECTIVE'), isTrue);
    expect(g.publicEvents.any((e) => e.result == 'DETECTIVE'), isFalse,
        reason: 'nobody tells the village who the real Detective is');
  });

  test('T-15 §9.14 §7: fifteen rounds with no elimination are a draw', () {
    final g = nine();
    for (var round = 1; round <= 15; round++) {
      final p = round.isOdd ? 6 : 7;
      expect(g.outcome, isNull, reason: 'still playing in round $round');
      g.resolveNight(mafiaOn(g, p), p, null); // saved every night
      g.resolveDay(abstain(g));
    }
    expect(g.outcome, Outcome.draw);
    expect(g.narrator.last.note, 'FIFTEEN_INACTIVE_ROUNDS');
  });

  test('T-18 §7: a saved attack still resets the targetless counter', () {
    final g = nine();
    g.resolveNight(mafiaOn(g, 0), 7, null);
    g.resolveDay(abstain(g));
    g.resolveNight(mafiaOn(g, 0), 8, null);
    g.resolveDay(abstain(g));
    expect(g.targetless, 2);
    g.resolveNight(mafiaOn(g, 6), 6, null);
    expect(g.alive.contains(6), isTrue);
    expect(g.targetless, 0);
    expect(g.outcome, isNull);
  });
}
