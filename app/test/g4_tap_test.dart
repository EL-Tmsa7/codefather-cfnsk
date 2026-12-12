import 'dart:async';
import 'dart:convert';

import 'package:codefather_core/room.dart';
import 'package:codefather_demo/audio/sound.dart';
import 'package:codefather_demo/one_phone/match_screen.dart';
import 'package:codefather_demo/ui/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'one_phone_test.dart' show phone, wrap;

Json wire(Json j) => jsonDecode(jsonEncode(j)) as Json;

void main() {
  // Found on the host's phone (12 December): an update from the match
  // arriving between finger down and up lost the tap on a chair.
  testWidgets('a chair tap survives an update in the middle (online)', (
    tester,
  ) async {
    Sound.instance = Sound.silent();
    Pulse.loops = false;
    Pace.enabled = false;
    phone(tester);
    late OnlineMatch host;
    late int me;
    for (var seed = 1; ; seed++) {
      host = OnlineMatch(const [HumanPlayer('أحمد', 4)], seed: seed);
      me = host.match.humanSeats.single;
      if (host.match.roleOf(me) == Role.mafia) break;
    }
    final updates = StreamController<void>.broadcast();
    final copy = RemoteMatch((k, d) => host.apply(OnlineInput(me, k, wire(d))));
    void sync() {
      copy.applyPublic(wire(host.publicState()));
      copy.applyPrivate(wire(host.privateState(me)));
      for (var i = copy.feed.length; i < host.feed.length; i++) {
        copy.putFeed(i, wire(feedJson(host.feed[i])));
      }
      updates.add(null);
    }

    while (!(host.match.currentTurn?.seat == me && host.match.turnStarted)) {
      if (host.gateNeed.contains(me)) host.apply(OnlineInput(me, 'ack'));
      host.advance();
    }
    sync();
    await tester.pumpWidget(wrap(MatchScreen(copy, updates: updates.stream)));
    await tester.pumpAndSettle();
    // The role card stays until this phone presses (round 1).
    expect(find.text('دورك'), findsOneWidget);
    await tester.tap(find.text('تمام'));
    await tester.pumpAndSettle();
    final seat = copy.nightOptions(me).first;
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(ValueKey('seat$seat'))),
    );
    await tester.pump(const Duration(milliseconds: 40));
    host.advance();
    sync();
    await tester.pump(const Duration(milliseconds: 40));
    await g.up();
    await tester.pump();
    expect(find.textContaining('اختيارك'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      host.advance();
      sync();
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.textContaining('اختيارك'), findsOneWidget);
    await updates.close();
  });
}
