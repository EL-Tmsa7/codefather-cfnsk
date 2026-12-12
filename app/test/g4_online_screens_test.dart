// Goal G4: the match screen of one phone in an online room, without a
// server. The test runs the host's match itself (OnlineMatch), feeds this
// phone's copy (RemoteMatch) like the room would, and plays this phone
// through the screens only; a second human plays through inputs.
import 'dart:async';
import 'dart:convert';

import 'package:codefather_core/room.dart';
import 'package:codefather_demo/audio/sound.dart';
import 'package:codefather_demo/one_phone/match_screen.dart';
import 'package:codefather_demo/ui/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'one_phone_test.dart' show phone, tapText, wrap;

Json wire(Json j) => jsonDecode(jsonEncode(j)) as Json;

void main() {
  setUp(() {
    Sound.instance = Sound.silent();
    Pulse.loops = false;
    Pace.enabled = false;
  });

  testWidgets('an online match on one phone: own turns only, waiting for '
      'the others, hidden votes, to the end', (tester) async {
    phone(tester);
    const settings = RoomSettings(
      turnSeconds: 8,
      botTurnSeconds: .5,
      discussionSeconds: 20,
    );
    final host = OnlineMatch(
      const [HumanPlayer('أحمد', 4), HumanPlayer('سلمى', 33)],
      settings: settings,
      seed: 12,
    );
    final m = host.match;
    final me = m.humanSeats.firstWhere((s) => m.seats[s]!.realName == 'أحمد');
    final other = m.humanSeats.firstWhere((s) => s != me);
    final updates = StreamController<void>.broadcast();
    final copy = RemoteMatch((kind, data) {
      host.apply(OnlineInput(me, kind, wire(data)));
    });

    void sync() {
      copy.applyPublic(wire(host.publicState()));
      copy.applyPrivate(wire(host.privateState(me)));
      for (var i = copy.feed.length; i < host.feed.length; i++) {
        copy.putFeed(i, wire(feedJson(host.feed[i])));
      }
      final log = host.publicLog;
      for (var i = copy.publicLog.length; i < log.length; i++) {
        copy.putEvent(i, wire(eventJson(log[i])));
      }
      updates.add(null);
    }

    /// The other human acts at once, abstaining.
    void otherPlays() {
      if (host.gateNeed.contains(other) && !host.acks.contains(other)) {
        host.apply(OnlineInput(other, 'ack'));
      }
      if (m.nightWaiting.contains(other)) {
        host.apply(OnlineInput(other, 'done'));
      }
      final t = m.currentTurn;
      if (t != null && t.seat == other && m.turnStarted) {
        host.apply(switch (t.kind) {
          TurnKind.vote => OnlineInput(other, 'vote', {'t': null}),
          TurnKind.prison => OnlineInput(other, 'prison', {'a': []}),
          _ => OnlineInput(other, 'done'),
        });
      }
      if (m.phase == RoomPhase.discussion && m.livingHumans.contains(other)) {
        host.apply(OnlineInput(other, 'ready'));
      }
    }

    bool mineToDo() {
      if (m.ended) return true;
      if (host.gateNeed.contains(me) && !host.acks.contains(me)) return true;
      final t = m.currentTurn;
      if (t != null && t.seat == me && m.turnStarted) return true;
      if (m.nightWaiting.contains(me)) return true;
      return m.phase == RoomPhase.discussion &&
          m.livingHumans.contains(me) &&
          !host.ready.contains(me);
    }

    sync();
    await tester.pumpWidget(wrap(MatchScreen(copy, updates: updates.stream)));
    await tester.pumpAndSettle();

    var sawOtherTurn = false, sawHiddenVotes = false, sawWaiting = false;
    var sawNightIntro = false, sawTalkWait = false;
    var spoke = <int>{};
    for (var guard = 0; guard < 400 && !copy.ended; guard++) {
      // Time runs until this phone has something to do; on the way the
      // screen shows the others' turns.
      for (var i = 0; i < 4000 && !mineToDo(); i++) {
        otherPlays();
        host.advance();
        final t = m.currentTurn;
        if (t != null && t.seat != me && m.turnStarted && i % 3 == 0) {
          sync();
          await tester.pump();
          if (find
              .textContaining('دور ${m.name(t.seat)}')
              .evaluate()
              .isNotEmpty) {
            sawOtherTurn = true;
          }
          if (t.kind == TurnKind.vote &&
              find
                  .text('الأصوات مخفية لحد ما الكل يخلّص (✔ = خلّص).')
                  .evaluate()
                  .isNotEmpty) {
            sawHiddenVotes = true;
          }
        }
      }
      sync();
      await tester.pumpAndSettle();
      if (copy.ended) break;
      if (find.textContaining('مستنيين الباقيين').evaluate().isNotEmpty) {
        sawWaiting = true;
      }
      final t = copy.currentTurn;
      if (find.text('يلا على صندوق السجن').evaluate().isNotEmpty) {
        await tapText(tester, 'يلا على صندوق السجن');
      } else if (find.text('دوس عشان تسرّع').evaluate().isNotEmpty) {
        await tester.tap(find.text('دوس عشان تسرّع'));
        await tester.pumpAndSettle();
      } else if (find.text('دورك').evaluate().isNotEmpty) {
        await tapText(tester, 'تمام');
      } else if (copy.holding) {
        await tapText(tester, 'كمّل');
        sawNightIntro |= copy.phase == RoomPhase.night;
      } else if (t != null && t.seat == me && copy.turnStarted) {
        switch (t.kind) {
          case TurnKind.night:
            final role = copy.roleOf(me);
            if (role == Role.citizen) {
              await tapText(tester, 'تمام');
            } else if (copy.detectiveSawMafia != null) {
              await tapText(tester, 'تمام');
            } else {
              final seat = copy.nightOptions(me).first;
              await tester.tap(find.byKey(ValueKey('seat$seat')));
              await tester.pumpAndSettle();
              await tapText(tester, role == Role.detective ? 'اكشف' : 'تأكيد');
            }
          case TurnKind.vote:
            await tapText(tester, 'امتناع');
          case TurnKind.prison:
            await tapText(tester, 'تأكيد');
          case TurnKind.roleCard:
            fail('no role card turns online');
        }
      } else if (copy.phase == RoomPhase.morning) {
        await tapText(tester, 'يلا نتناقش');
      } else if (copy.phase == RoomPhase.verdict) {
        await tapText(tester, 'كمّل');
      } else if (copy.phase == RoomPhase.discussion) {
        if (spoke.add(copy.round)) {
          final reply = copy.owesReply(me);
          await tapText(tester, reply ? 'رُد على الاتهام' : 'اتكلم');
          await tapText(tester, StatementKind.pass.label);
          await tapText(tester, 'ابعت');
          sync();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          // After a sentence (not a reply) the player waits 10 seconds.
          if (!reply) {
            expect(find.textContaining('استنى'), findsOneWidget);
            sawTalkWait = true;
          }
        }
        await tester.tap(find.textContaining('جاهز للتصويت'));
        await tester.pumpAndSettle();
      }
      sync();
      await tester.pumpAndSettle();
    }
    expect(copy.ended, isTrue);
    expect(sawOtherTurn, isTrue);
    expect(sawHiddenVotes, isTrue);
    expect(sawWaiting, isTrue);
    expect(sawNightIntro, isTrue);
    expect(sawTalkWait, isTrue);
    // The end: the real names behind the characters, and back home only.
    await tester.pumpAndSettle();
    // The last walk to the gate, if the match ended on an expulsion.
    if (find.text('دوس عشان تسرّع').evaluate().isNotEmpty) {
      await tester.tap(find.text('دوس عشان تسرّع'));
      await tester.pumpAndSettle();
    }
    if (find.text('كمّل').evaluate().isNotEmpty) await tapText(tester, 'كمّل');
    expect(find.text('الرئيسية'), findsOneWidget);
    for (final t in ['مين كان مين', 'أحمد', 'سلمى']) {
      await tester.scrollUntilVisible(
        find.text(t),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text('ماتش جديد'), findsNothing);
    await updates.close();
  });
}
