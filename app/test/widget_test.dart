import 'package:codefather_demo/audio/sound.dart';
import 'package:codefather_demo/main.dart';
import 'package:codefather_demo/screens/experiments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => Sound.instance = Sound.silent());

  testWidgets('home opens in Arabic, right to left', (tester) async {
    await tester.pumpWidget(const CodefatherApp());
    expect(find.text('CODEFATHER'), findsOneWidget);
    expect(find.text('التجارب'), findsOneWidget);
    final dir = Directionality.of(tester.element(find.text('التجارب')));
    expect(dir, TextDirection.rtl);
  });

  testWidgets('experiments: replay names its judge and clears on change', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ExperimentsScreen()));
    await tester.tap(find.text('ماتش وشك القاضي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شغّل ماتش'));
    await tester.pumpAndSettle();
    expect(find.textContaining('القاضي: الكود فاذر'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('replay-seed')), '43');
    await tester.pump();
    expect(find.text('اختار القاضي وشغّل ماتش'), findsOneWidget);
  });
}
