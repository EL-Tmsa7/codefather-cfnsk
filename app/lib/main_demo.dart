import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'audio/sound.dart';
import 'one_phone/match_screen.dart';
import 'theme.dart';

/// Evidence build only (not the app): `flutter build apk -t
/// lib/main_demo.dart`. Plays a one-phone match through the engine with a
/// quiet human (no night choice, abstains, never speaks) until the
/// «مسكتكم» prison ballot, then opens the normal match screen there. Used
/// to photograph the rare «مسكتكم» screens on the emulator (Goal G3).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Sound.instance.init();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: codefatherTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: MatchScreen(_gotchaMatch()),
    ),
  );
}

RoomMatch _gotchaMatch() {
  for (var seed = 1; ; seed++) {
    final m = RoomMatch(const [HumanPlayer('أحمد', 4)], seed: seed);
    var guard = 0;
    while (!m.ended && m.phase != RoomPhase.prisonBallot && guard++ < 3000) {
      final t = m.currentTurn;
      if (t != null) {
        m.startTurn();
        if (t.kind == TurnKind.vote) {
          m.castVote(null);
        } else {
          m.endTurn();
        }
      } else if (m.phase == RoomPhase.morning || m.phase == RoomPhase.verdict) {
        m.continueGame();
      } else if (m.phase == RoomPhase.discussion) {
        m.tick(1);
      }
    }
    if (m.phase == RoomPhase.prisonBallot && m.currentTurn != null) return m;
  }
}
