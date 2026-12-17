// Goal G3: the screens, scenes and sound (DECISIONS "Goal G3 questions").
import 'package:codefather_core/room.dart';
import 'package:codefather_demo/audio/sound.dart';
import 'package:codefather_demo/one_phone/match_screen.dart';
import 'package:codefather_demo/one_phone/widgets.dart';
import 'package:codefather_demo/screens/home.dart';
import 'package:codefather_demo/ui/fx.dart';
import 'package:codefather_demo/ui/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'one_phone_test.dart' show phone, tapText, uiStep, wrap;

/// Plays the match through the engine with a quiet human (no night
/// choice, abstains, never speaks) until [stop] holds or the match ends.
RoomMatch advance(RoomMatch m, bool Function(RoomMatch) stop) {
  var guard = 0;
  while (!m.ended && !stop(m) && guard++ < 3000) {
    final t = m.currentTurn;
    if (t != null) {
      m.startTurn();
      switch (t.kind) {
        case TurnKind.vote:
          m.castVote(null);
        case TurnKind.prison:
          m.castPrison({for (final a in m.accused) a: false});
        default:
          m.endTurn();
      }
    } else if (m.phase == RoomPhase.morning || m.phase == RoomPhase.verdict) {
      m.continueGame();
    } else if (m.phase == RoomPhase.discussion) {
      m.tick(1);
    }
  }
  return m;
}

void main() {
  late Sound sound;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sound = Sound.instance = Sound.silent();
    Pulse.loops = false;
    Pace.enabled = false;
  });

  testWidgets('a morning death: rooster, knife, vibration, line + name', (
    tester,
  ) async {
    phone(tester);
    RoomMatch? found;
    for (var seed = 1; found == null; seed++) {
      final m = advance(
        RoomMatch(const [HumanPlayer('أحمد', 4)], seed: seed),
        (m) => m.phase == RoomPhase.morning,
      );
      final death = m.game.narrator.lastWhere(
        (e) => e.type == 'DEATH_ANNOUNCE' || e.type == 'NO_DEATH_ANNOUNCE',
        orElse: () => m.game.narrator.first,
      );
      if (!m.ended && death.type == 'DEATH_ANNOUNCE') found = m;
    }
    final m = found;
    await tester.pumpWidget(wrap(MatchScreen(m, runClock: false)));
    await tester.pumpAndSettle();
    expect(find.text('يلا نتناقش'), findsOneWidget);
    expect(sound.effects, contains(Sound.rooster));
    expect(sound.effects.any(Sound.knives.contains), isTrue);
    expect(sound.vibrations, 1);
    // The death line is followed by the victim's name clip (D2).
    final victim = m.game.narrator
        .lastWhere((e) => e.type == 'DEATH_ANNOUNCE')
        .target!;
    final nameClip = m.seats[victim]!.character.nameClip;
    final i = sound.said.indexOf(nameClip);
    expect(i, greaterThan(0));
    expect(sound.said[i - 1], contains('/death_'));
    // The victim's role shows on the morning panel.
    expect(find.textContaining(m.name(victim)), findsWidgets);
  });

  testWidgets('«مسكتكم»: sting, vibration, reasons, then the prison ballot', (
    tester,
  ) async {
    phone(tester);
    RoomMatch? found;
    for (var seed = 1; found == null && seed < 400; seed++) {
      final m = advance(
        RoomMatch(const [HumanPlayer('أحمد', 4)], seed: seed),
        (m) => m.phase == RoomPhase.prisonBallot,
      );
      if (m.phase == RoomPhase.prisonBallot && m.currentTurn != null) {
        found = m;
      }
    }
    expect(found, isNotNull, reason: 'no seed with a human prison ballot');
    final m = found!;
    await tester.pumpWidget(wrap(MatchScreen(m, runClock: false)));
    await tester.pumpAndSettle();
    expect(find.text('مسكتكم'), findsOneWidget);
    expect(sound.effects, contains(Sound.gotcha));
    expect(sound.vibrations, greaterThanOrEqualTo(1));
    for (final a in m.accused) {
      await tester.scrollUntilVisible(find.text(m.name(a)), 200);
      expect(find.text(m.name(a)), findsOneWidget);
    }
    await tapText(tester, 'يلا على صندوق السجن');
    await tapText(tester, 'أنا ${m.name(m.currentTurn!.seat)}');
    expect(find.text('صندوق السجن'), findsOneWidget);
    final first = m.accused.first;
    await tester.tap(find.byKey(ValueKey('approve$first')));
    await tester.pumpAndSettle();
    expect(find.text('موافق ✔'), findsOneWidget);
    await tapText(tester, 'تأكيد');
    expect(m.phase, isNot(RoomPhase.prisonBallot));
  });

  testWidgets('a window open when the discussion ends closes by itself', (
    tester,
  ) async {
    phone(tester);
    final m = advance(
      RoomMatch(const [HumanPlayer('أحمد', 4)], seed: 3),
      (m) => m.phase == RoomPhase.discussion,
    );
    expect(m.phase, RoomPhase.discussion);
    await tester.pumpWidget(wrap(MatchScreen(m)));
    await tester.pump();
    await tester.tap(find.text('دوس هنا عشان تشوف كل الكلام'));
    await tester.pumpAndSettle();
    expect(find.textContaining('كلام اليوم'), findsOneWidget);
    // The real clock runs: the 5-minute discussion ends the day.
    for (var i = 0; i < 310; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(m.phase, isNot(RoomPhase.discussion));
    expect(find.textContaining('كلام اليوم'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'bots talk every 5 seconds; the last line shows above the chair',
    (tester) async {
      phone(tester);
      final m = advance(
        RoomMatch(const [HumanPlayer('أحمد', 4)], seed: 3),
        (m) => m.phase == RoomPhase.discussion,
      );
      expect(m.settings.discussionSeconds, 300);
      int said() => m.feed
          .skip(m.phaseFeed)
          .where(
            (f) => f.kind == FeedKind.statement && m.seats[f.speaker!]!.isBot,
          )
          .length;
      expect(m.settings.botTalkGap, 5);
      expect(said(), 0);
      m.tick(2.5); // the first bot speaks 2 seconds in
      expect(said(), 1);
      await tester.pumpWidget(wrap(MatchScreen(m, runClock: false)));
      await tester.pumpAndSettle();
      final last = m.feed.lastWhere((f) => f.kind == FeedKind.statement);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('bubble')),
          matching: find.text(last.text),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('night falls on the first night turn only, then it is dark', (
    tester,
  ) async {
    phone(tester);
    final m = RoomMatch(const [
      HumanPlayer('أحمد', 4),
      HumanPlayer('سلمى', 2),
    ], seed: 5);
    while (m.phase == RoomPhase.roleReveal) {
      m.startTurn();
      m.endTurn();
    }
    expect(m.phase, RoomPhase.night);
    await tester.pumpWidget(wrap(MatchScreen(m, runClock: false)));
    await tester.pumpAndSettle();
    final first = m.currentTurn!;
    await tapText(tester, 'أنا ${m.name(first.seat)}');
    // pumpAndSettle in tapText lets the fade end; it was there on the way.
    expect(find.byType(DayChange), findsOneWidget);
    await uiStep(tester, m); // the first human plays the night
    expect(m.currentTurn!.seat, isNot(first.seat));
    await tapText(tester, 'أنا ${m.name(m.currentTurn!.seat)}');
    expect(find.byType(DayChange), findsNothing);
  });

  testWidgets(
    'pace: the night passes, then the button waits for the narrator',
    (tester) async {
      phone(tester);
      Pace.enabled = true;
      final m = advance(
        RoomMatch(const [HumanPlayer('أحمد', 4)], seed: 1),
        (m) => m.phase == RoomPhase.morning,
      );
      expect(m.phase, RoomPhase.morning);
      await tester.pumpWidget(wrap(MatchScreen(m, runClock: false)));
      await tester.pump();
      expect(find.text('🌙 القرية نايمة… والليل بيعدّي'), findsOneWidget);
      expect(sound.effects, isNot(contains(Sound.rooster)));
      // Nobody learns the victim before the morning: no role on the chair.
      final victim = m.game.narrator
          .lastWhere(
            (e) => e.type == 'DEATH_ANNOUNCE' || e.type == 'NO_DEATH_ANNOUNCE',
          )
          .target;
      if (victim != null) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('seat$victim')),
            matching: find.text(roleName(m.roleOf(victim))),
          ),
          findsNothing,
        );
      }
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 800));
      // Morning: the rooster, and the button waits while the line is read.
      expect(sound.effects, contains(Sound.rooster));
      FilledButton go() => tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('يلا نتناقش'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(go().onPressed, isNull);
      expect(find.text('الراوي بيتكلم…'), findsOneWidget);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(go().onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the sound button mutes everything and is remembered', (
    tester,
  ) async {
    await sound.init();
    await tester.pumpWidget(wrap(const HomeScreen()));
    await tester.pumpAndSettle();
    expect(sound.muted, isFalse);
    await tester.tap(find.byKey(const ValueKey('mute')));
    await tester.pumpAndSettle();
    expect(sound.muted, isTrue);
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('muted'), isTrue);
    // A new start of the app reads the saved choice.
    final again = Sound.silent();
    await again.init();
    expect(again.muted, isTrue);
  });

  testWidgets('every screen can be reached from the home screen', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(wrap(const HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('CODEFATHER'), findsOneWidget);

    Future<void> back() async {
      await tester.tap(find.byTooltip('رجوع').last);
      await tester.pumpAndSettle();
    }

    // Create room: needs a name and a character, then goes straight to the
    // room: no consent screen, nothing is recorded (18 December). The
    // lobby itself needs the server: test/g4_online_screens_test.dart and
    // the live test of the online package.
    await tapText(tester, 'اعمل روم');
    expect(find.text('إعدادات الروم'), findsOneWidget);
    expect(find.text('اكتب اسمك واختار شخصيتك الأول.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('hostName')), 'أحمد');
    await tester.pumpAndSettle();
    await tapText(tester, 'اختار شخصية');
    await tester.tap(find.byKey(const ValueKey('char5')));
    await tester.pumpAndSettle();
    expect(find.text('اسمك في اللعبة (بيظهر في الآخر)'), findsOneWidget);
    expect(find.textContaining('الحقيقي'), findsNothing);
    // The button goes to the server at once, with no consent screen in
    // between (no server in this test, so it stops at the connection
    // message and stays on the same screen).
    await tapText(tester, 'اعمل الروم');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(find.text('الماتش ده بيتسجل'), findsNothing);
    expect(find.text('موافق'), findsNothing);
    expect(find.text('حصلت مشكلة في الاتصال. جرّب تاني.'), findsOneWidget);
    expect(find.text('إعدادات الروم'), findsOneWidget);
    await back();

    // Join with a code: straight in too.
    await tapText(tester, 'ادخل روم');
    expect(find.text('اسمك في اللعبة'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('guestName')), 'سلمى');
    await tester.enterText(find.byKey(const ValueKey('roomCode')), 'kxqmtr');
    await tester.pumpAndSettle();
    expect(find.text('K'), findsOneWidget);
    await tapText(tester, 'ادخل');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(find.text('الماتش ده بيتسجل'), findsNothing);
    expect(find.text('كود الروم'), findsOneWidget);
    await back();
    // The connection message would cover the buttons below.
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .clearSnackBars();
    await tester.pumpAndSettle();

    // One phone setup.
    await tapText(tester, 'العب على موبايل واحد');
    expect(find.text('اللاعيبة'), findsOneWidget);
    await back();

    // Experiments.
    await tapText(tester, 'التجارب');
    expect(find.text('الأرقام المحفوظة'), findsOneWidget);
    await back();

    // Settings → spectator and the connection screens.
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await tapText(tester, 'المتفرج');
    expect(find.text('👁️ بتتفرج'), findsOneWidget);
    await tester.tap(find.text('😂'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('😂'), findsNWidgets(2));
    await tester.pumpAndSettle();
    await back();
    await tester.ensureVisible(find.text('النت فصل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('النت فصل'));
    // A spinner turns forever on this screen: pump, do not settle.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('النت فصل'), findsWidgets);
    expect(find.text('ارجع للرئيسية'), findsOneWidget);
    await tester.tap(find.text('ارجع للرئيسية'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('CODEFATHER'), findsOneWidget);
  });
}
