import 'package:codefather_core/room.dart';
import 'package:codefather_demo/one_phone/match_screen.dart';
import 'package:codefather_demo/one_phone/setup_screen.dart';
import 'package:codefather_demo/one_phone/widgets.dart';
import 'package:codefather_demo/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget wrap(Widget child) => MaterialApp(
  theme: codefatherTheme(),
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: child,
);

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.ensureVisible(f.first);
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

Future<void> tapFirstPlayer(WidgetTester tester) async {
  await tester.tap(find.byType(PlayerTile).first);
  await tester.pumpAndSettle();
}

/// One step of a match through the screens only, like a player would.
Future<void> uiStep(WidgetTester tester, RoomMatch m) async {
  final t = m.currentTurn;
  if (m.phase == RoomPhase.prisonBallot &&
      find.text('يلا على صندوق السجن').evaluate().isNotEmpty) {
    await tapText(tester, 'يلا على صندوق السجن');
  } else if (t != null && !m.turnStarted) {
    await tapText(tester, 'أنا ${m.name(t.seat)}');
  } else if (t != null) {
    switch (t.kind) {
      case TurnKind.roleCard:
        await tapText(tester, 'تمام');
      case TurnKind.night:
        switch (m.roleOf(t.seat)) {
          case Role.citizen:
            await tapText(tester, 'تمام');
          case Role.mafia:
            await tapFirstPlayer(tester);
            await tapText(tester, 'تأكيد');
          case Role.doctor:
            await tapFirstPlayer(tester);
            await tapText(tester, 'تأكيد');
          case Role.detective:
            await tapFirstPlayer(tester);
            await tapText(tester, 'اكشف');
            expect(find.textContaining('مافيا'), findsWidgets);
            await tapText(tester, 'تمام');
        }
      case TurnKind.vote:
        await tapText(tester, 'امتناع');
      case TurnKind.prison:
        await tapText(tester, 'تأكيد');
    }
  } else {
    switch (m.phase) {
      case RoomPhase.morning:
        await tapText(tester, 'يلا نتناقش');
      case RoomPhase.discussion:
        if (m.livingHumans.isNotEmpty &&
            m.feed.where((f) => f.kind == FeedKind.statement).isEmpty) {
          // Say one sentence through the compose sheet.
          await tapText(tester, 'اتكلم');
          if (find.text('مين بيتكلم؟').evaluate().isNotEmpty) {
            await tester.tap(find.text(m.name(m.livingHumans.first)).last);
            await tester.pumpAndSettle();
          }
          await tapText(tester, StatementKind.pass.label);
          await tapText(tester, 'ابعت');
          expect(find.text(StatementKind.pass.label), findsNothing);
        }
        await tapText(tester, 'كلنا جاهزين للتصويت');
      case RoomPhase.verdict:
        await tapText(tester, 'كمّل');
      default:
        fail('unexpected ${m.phase}');
    }
  }
}

void main() {
  testWidgets('setup asks for a name and a character, then starts', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(wrap(const SetupScreen()));
    await tapText(tester, 'ابدأ الماتش');
    expect(find.text('اكتب اسم كل لاعب.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('name0')), 'أحمد');
    await tester.tap(find.byKey(const ValueKey('pick0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('char4')));
    await tester.pumpAndSettle();
    expect(find.text('شيكو'), findsWidgets);
    await tapText(tester, 'ابدأ الماتش');
    // The first private turn: give the phone to the chosen character.
    expect(find.text('ادّي الموبايل لـ'), findsOneWidget);
    expect(find.text('أنا شيكو'), findsOneWidget);
    // Stop the match clock before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a full one-phone match plays through the screens', (
    tester,
  ) async {
    phone(tester);
    final m = RoomMatch(const [
      HumanPlayer('أحمد', 4),
      HumanPlayer('سلمى', 2),
    ], seed: 12);
    await tester.pumpWidget(wrap(MatchScreen(m, runClock: false)));
    var steps = 0;
    while (!m.ended && steps++ < 400) {
      await uiStep(tester, m);
    }
    expect(m.ended, isTrue);
    await tester.pumpAndSettle();
    final title = switch (m.summary!.outcome) {
      Outcome.village => 'القرية كسبت',
      Outcome.mafia => 'المافيا كسبت',
      Outcome.draw => 'تعادل',
    };
    expect(find.text(title), findsOneWidget);
    // Real names are revealed at the end.
    await tester.scrollUntilVisible(find.text('سلمى'), 200);
    expect(find.text('سلمى'), findsOneWidget);
  });

  testWidgets('a Mafia player sees teammates and the bots\' opinion', (
    tester,
  ) async {
    phone(tester);
    RoomMatch? m;
    for (var seed = 1; m == null; seed++) {
      final c = RoomMatch(const [HumanPlayer('أحمد', 4)], seed: seed);
      if (c.roleOf(c.humanSeats.single) == Role.mafia) m = c;
    }
    final match = m;
    await tester.pumpWidget(wrap(MatchScreen(match, runClock: false)));
    await tapText(tester, 'أنا شيكو');
    expect(find.text('زمايلك في المافيا:'), findsOneWidget);
    for (final s in match.mafiaTeammates(match.humanSeats.single)) {
      expect(find.text(match.name(s)), findsOneWidget);
    }
    await tapText(tester, 'تمام');
    await tapText(tester, 'أنا شيكو');
    expect(find.text('اختاروا الضحية'), findsOneWidget);
    await tapFirstPlayer(tester);
    expect(find.textContaining('زمايلك البوتات'), findsOneWidget);
    // The corner button shows the role only while held (FU-03).
    expect(find.text('دوسة مطوّلة: دورك'), findsOneWidget);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('دوسة مطوّلة: دورك')),
    );
    await tester.pump();
    expect(find.text('مافيا'), findsWidgets);
    await gesture.up();
    await tester.pump();
    expect(find.text('دوسة مطوّلة: دورك'), findsOneWidget);
  });
}
