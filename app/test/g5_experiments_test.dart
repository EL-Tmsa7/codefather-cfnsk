// Goal G5: the experiments screen (saved table, live run, replay).
import 'package:codefather_demo/audio/sound.dart';
import 'package:codefather_demo/screens/experiments.dart';
import 'package:codefather_demo/screens/experiments_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: ExperimentsScreen()));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => Sound.instance = Sound.silent());

  test('the saved numbers are the ones of the report (J5-RUN-01)', () {
    // Average over all 13 styles on F5 (TEST_REPORT J5-RUN-01, J5-6b).
    expect(savedAverages['blind']![0], 30.83);
    expect(savedAverages['scout_J5']![0], 37.64);
    expect(savedAverages['informant_J5']![0], 63.61);
    expect(savedAverages['codefather_J5']![0], 72.91);
    expect(savedAverages['codefather_J5']![2], 71.06); // the hidden six
    expect(savedStyles, hasLength(13));
    expect(savedStyles.where((s) => s.$2), hasLength(6));
    for (final k in savedAverages.keys) {
      expect(savedPerStyle[k], hasLength(13), reason: k);
    }
    expect(styleNames.keys, containsAll([for (final s in savedStyles) s.$1]));
  });

  testWidgets('saved table: seven judges, the game judges marked', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(const Key('saved-table')), findsOneWidget);
    expect(find.text('الصبي'), findsOneWidget);
    expect(find.text('المعلّم'), findsOneWidget);
    expect(find.text('الكبير'), findsOneWidget);
    expect(find.text('الأعمى (مقياس)'), findsOneWidget);
    expect(find.text('الكود فاذر · في اللعبة'), findsOneWidget);
    expect(find.text('72.9%'), findsWidgets);
  });

  testWidgets('live run: plays the chosen number of matches and says so', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('تجربة حيّة'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live-judge')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الأعمى (مقياس)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('٢٠'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شغّل 20 ماتش'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live-line')), findsOneWidget);
    expect(find.textContaining('من 20 ماتش'), findsOneWidget);
    expect(find.textContaining('الرقم المحفوظ'), findsOneWidget);
  });

  testWidgets('replay: shows the suspicion of every living player', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('ماتش وشك القاضي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شغّل ماتش'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('القاضي: الكود فاذر'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    expect(find.byKey(const Key('day-3')), findsOneWidget);
  });
}
