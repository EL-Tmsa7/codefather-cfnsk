// Goal G5: the live run and the replay of the experiments screen.
import 'package:codefather_core/judges.dart';
import 'package:codefather_core/live_experiment.dart';
import 'package:codefather_core/match.dart';
import 'package:test/test.dart';

void main() {
  test('every one of the seven judges plays live matches to the end', () {
    for (final j in JudgeId.values) {
      final r = runLive(j, 7, 3);
      expect(r.matches, 3, reason: j.name);
      expect(r.village + r.mafia + r.draws, 3, reason: j.name);
      expect(r.wrongAnnouncements, lessThanOrEqualTo(r.announced));
    }
  });

  test('a live run is repeatable and its parts add up to the whole', () {
    final whole = runLive(JudgeId.scout, 100, 6);
    final a = runLive(JudgeId.scout, 100, 3);
    final b = runLive(JudgeId.scout, 103, 3);
    expect(whole.village, a.village + b.village);
    expect(runLive(JudgeId.scout, 100, 6).village, whole.village);
  });

  test('the margin shrinks with more matches', () {
    const small = LiveResult(JudgeId.blind, 20, 10, 10, 0, 0, 0);
    const big = LiveResult(JudgeId.blind, 2000, 1000, 1000, 0, 0, 0);
    expect(small.villagePct, 50);
    expect(small.margin, greaterThan(big.margin));
    expect(big.margin, closeTo(2.19, .01));
  });

  test('a replay shows the suspicion of every living player on each day', () {
    for (final j in [JudgeId.codefather, JudgeId.informant, JudgeId.blind]) {
      final r = replay(42, j);
      expect(r.match.outcome, isNotNull);
      for (final d in r.days) {
        expect(d.suspicion, isNotEmpty);
        expect(d.suspicion.keys.every((s) => s >= 1 && s <= 15), isTrue);
        expect(d.suspicion.values.every((v) => v >= 0 && v <= 1), isTrue);
        if (d.target != null) expect(d.suspicion.containsKey(d.target), isTrue);
      }
    }
  });

  test('a replay of the same start and judge is always the same', () {
    final a = replay(7, JudgeId.codefather);
    final b = replay(7, JudgeId.codefather);
    expect(a.days.length, b.days.length);
    for (var i = 0; i < a.days.length; i++) {
      expect(a.days[i].suspicion, b.days[i].suspicion);
    }
    expect(a.match.outcome, b.match.outcome);
    expect(
      a.match.outcome,
      isIn([Outcome.village, Outcome.mafia, Outcome.draw]),
    );
  });
}
