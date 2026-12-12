// Goal G4: the online match on the host (OnlineMatch), what each phone
// receives, the player's copy (RemoteMatch), and rebuilding a match from
// its inputs (how another phone takes over when the host drops).
import 'dart:convert';
import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:test/test.dart';

const three = [
  HumanPlayer('أحمد', 4),
  HumanPlayer('سلمى', 2),
  HumanPlayer('نور', 33),
];

/// JSON as it travels through the database (int keys become strings,
/// lists stay lists).
Json wire(Json j) => jsonDecode(jsonEncode(j)) as Json;

/// A phone: the copy of one player, refreshed from the host.
class Phone {
  final int seat;
  late final RemoteMatch m;
  Phone(this.seat, List<OnlineInput> outbox) {
    m = RemoteMatch((k, d) => outbox.add(OnlineInput(seat, k, wire(d))));
  }

  void refresh(OnlineMatch host) {
    m.applyPublic(wire(host.publicState()));
    m.applyPrivate(wire(host.privateState(seat)));
    for (var i = m.feed.length; i < host.feed.length; i++) {
      m.putFeed(i, wire(feedJson(host.feed[i])));
    }
    final log = host.publicLog;
    for (var i = m.publicLog.length; i < log.length; i++) {
      m.putEvent(i, wire(eventJson(log[i])));
    }
  }

  /// Plays like a careless human: acts sometimes, sometimes lets the time
  /// run out, using only what this phone knows.
  void play(Random r) {
    final c = m;
    if (c.ended || c.me == null) return;
    if (c.gateNeed.contains(seat) && !c.acked && r.nextInt(4) == 0) {
      c.ack();
      return;
    }
    final t = c.currentTurn;
    if (t != null && t.seat == seat && c.turnStarted && r.nextInt(6) == 0) {
      switch (t.kind) {
        case TurnKind.night:
          final o = c.nightOptions(seat);
          if (o.isNotEmpty && c.detectiveSawMafia == null && r.nextInt(5) > 0) {
            c.confirmNight(o[r.nextInt(o.length)]);
          }
          c.endTurn();
        case TurnKind.vote:
          final others = c.living.where((s) => s != seat).toList();
          c.castVote(
            r.nextInt(5) == 0 ? null : others[r.nextInt(others.length)],
          );
        case TurnKind.prison:
          c.castPrison({for (final a in c.accused) a: r.nextBool()});
        case TurnKind.roleCard:
          break;
      }
      return;
    }
    if (c.phase == RoomPhase.discussion && c.playing && !c.holding) {
      final roll = r.nextInt(40);
      if (roll == 0) {
        final others = c.living.where((s) => s != seat).toList();
        final target = others[r.nextInt(others.length)];
        final reasons = c.reasonsFor(StatementKind.suspect, seat, target);
        c.speak(
          Statement(
            seat,
            StatementKind.suspect,
            target: target,
            reason: reasons.isEmpty ? null : reasons.first.text,
          ),
        );
      } else if (roll == 1) {
        final ch = c.challengeable(seat);
        if (ch.isNotEmpty) {
          final f = ch.first;
          c.speak(
            Statement(
              seat,
              StatementKind.challenge,
              target: f.speaker,
              quoted: f.statement?.sentence(c.name) ?? f.text,
            ),
          );
        }
      } else if (roll == 2 && c.canAsk) {
        c.askJudge(seat);
      } else if (roll == 3 && !c.isReady) {
        c.endDiscussion();
      }
    }
  }
}

/// Runs an online match with careless phones; returns the host and the
/// applied inputs.
(OnlineMatch, List<(int, OnlineInput)>) runMatch(
  int seed, {
  List<HumanPlayer> humans = three,
  RoomSettings settings = const RoomSettings(),
  int maxSteps = 200000,
  int? stopAt,
  void Function(OnlineMatch host, List<Phone> phones)? each,
}) {
  final host = OnlineMatch(humans, settings: settings, seed: seed);
  final outbox = <OnlineInput>[];
  final phones = [for (final s in host.match.humanSeats) Phone(s, outbox)];
  final log = <(int, OnlineInput)>[];
  final r = Random(seed * 7 + 1);
  while (!host.match.ended && host.steps < maxSteps) {
    if (stopAt != null && host.steps >= stopAt) break;
    for (final p in phones) {
      p.refresh(host);
      p.play(r);
    }
    each?.call(host, phones);
    for (final i in outbox) {
      log.add((host.steps, i));
      host.apply(i);
    }
    outbox.clear();
    host.advance();
  }
  return (host, log);
}

String snapshot(OnlineMatch o) => jsonEncode({
  'pub': o.publicState(),
  'priv': [for (final s in o.match.humanSeats) o.privateState(s)],
  'feed': [for (final f in o.feed) feedJson(f)],
  'log': [for (final e in o.publicLog) eventJson(e)],
});

void main() {
  test('the one-phone settings stay off-line', () {
    final m = RoomMatch(three, seed: 3);
    expect(m.settings.online, isFalse);
    expect(m.holding, isFalse);
    expect(m.currentTurn!.kind, TurnKind.roleCard);
  });

  test('the role card waits for every human, then the night falling', () {
    final o = OnlineMatch(three, seed: 5);
    final m = o.match;
    expect(m.phase, RoomPhase.roleReveal);
    expect(m.holding, isTrue);
    expect(o.gateNeed, m.humanSeats);
    expect(o.apply(OnlineInput(m.humanSeats[0], 'ack')), isTrue);
    expect(o.apply(OnlineInput(m.humanSeats[0], 'ack')), isFalse);
    final bot = m.allSeats.firstWhere((s) => m.seats[s]!.isBot);
    expect(o.apply(OnlineInput(bot, 'ack')), isFalse);
    expect(m.phase, RoomPhase.roleReveal);
    o.apply(OnlineInput(m.humanSeats[1], 'ack'));
    o.apply(OnlineInput(m.humanSeats[2], 'ack'));
    // Night falls and waits again (its narrator moment).
    expect(m.phase, RoomPhase.night);
    expect(m.holding, isTrue);
    expect(m.nightOpen, isFalse);
  });

  test('a held moment opens by itself after 45 seconds', () {
    final o = OnlineMatch(three, seed: 5);
    final steps = (OnlineMatch.gateSeconds / OnlineMatch.step).round();
    for (var i = 0; i < steps - 1; i++) {
      o.advance();
    }
    expect(o.match.phase, RoomPhase.roleReveal);
    o.advance();
    expect(o.match.phase, RoomPhase.night);
  });

  // DECISIONS "The online night becomes one shared time of 90 seconds".
  test('the night is one shared time of 90 seconds for everyone', () {
    final o = OnlineMatch(three, seed: 9);
    final m = o.match;
    for (var k = 0; k < 2; k++) {
      for (final s in m.humanSeats) {
        o.apply(OnlineInput(s, 'ack'));
      }
    }
    expect(m.holding, isFalse);
    expect(m.nightOpen, isTrue);
    expect(m.currentTurn, isNull);
    expect(m.nightWaiting, m.humanSeats.toSet());
    var t = 0.0;
    while (m.phase == RoomPhase.night) {
      o.advance();
      t += OnlineMatch.step;
    }
    expect(t, 90);
    expect(m.phase, RoomPhase.morning);
  });

  test('the night ends early when every human has finished, and each '
      'human acts only for himself', () {
    final o = OnlineMatch(three, seed: 9);
    final m = o.match;
    for (var k = 0; k < 2; k++) {
      for (final s in m.humanSeats) {
        o.apply(OnlineInput(s, 'ack'));
      }
    }
    final bot = m.allSeats.firstWhere((s) => m.seats[s]!.isBot);
    expect(o.apply(OnlineInput(bot, 'done')), isFalse);
    expect(o.apply(OnlineInput(m.humanSeats.first, 'vote', {'t': 1})), isFalse);
    // Choices at the same time, in any order.
    for (final s in m.humanSeats.reversed) {
      final opts = m.nightOptions(s);
      if (opts.isNotEmpty) {
        expect(o.apply(OnlineInput(s, 'night', {'t': opts.first})), isTrue);
      }
    }
    expect(m.phase, RoomPhase.night);
    for (final s in m.humanSeats) {
      expect(o.apply(OnlineInput(s, 'done')), isTrue);
      expect(o.apply(OnlineInput(s, 'done')), isFalse); // only once
    }
    expect(m.phase, RoomPhase.morning);
  });

  test('a vote input is accepted only from the player whose turn it is', () {
    final o = OnlineMatch(three, seed: 9);
    final m = o.match;
    while (m.phase != RoomPhase.vote) {
      for (final s in m.humanSeats) {
        if (o.gateNeed.contains(s)) o.apply(OnlineInput(s, 'ack'));
        if (m.nightWaiting.contains(s)) o.apply(OnlineInput(s, 'done'));
        if (m.phase == RoomPhase.discussion) o.apply(OnlineInput(s, 'ready'));
      }
      o.advance();
    }
    while (m.seats[m.currentTurn!.seat]!.isBot) {
      // Nobody may act in a bot's turn.
      for (final s in m.humanSeats) {
        expect(o.apply(OnlineInput(s, 'vote', {'t': null})), isFalse);
      }
      o.advance();
    }
    final me = m.currentTurn!.seat;
    final other = m.livingHumans.firstWhere((s) => s != me);
    expect(o.apply(OnlineInput(other, 'vote', {'t': null})), isFalse);
    expect(o.apply(OnlineInput(me, 'done')), isFalse);
    expect(o.apply(OnlineInput(me, 'vote', {'t': null})), isTrue);
    expect(m.currentTurn?.seat, isNot(me));
  });

  // DECISIONS "Vote turns: a bot 5 seconds, a human 15".
  test('in the vote a bot turn lasts 5 seconds, a human one 15, and a '
      'human who does not vote abstains', () {
    final o = OnlineMatch(three, seed: 9);
    final m = o.match;
    while (m.phase != RoomPhase.vote) {
      for (final s in m.humanSeats) {
        if (o.gateNeed.contains(s)) o.apply(OnlineInput(s, 'ack'));
        if (m.nightWaiting.contains(s)) o.apply(OnlineInput(s, 'done'));
        if (m.phase == RoomPhase.discussion) o.apply(OnlineInput(s, 'ready'));
      }
      o.advance();
    }
    final lengths = <int, double>{};
    PrivateTurn? last;
    var at = 0.0;
    while (m.phase == RoomPhase.vote) {
      final t = m.currentTurn!;
      if (!identical(t, last)) {
        if (last != null) lengths[last.seat] = at;
        last = t;
        at = 0;
      }
      o.advance();
      at += OnlineMatch.step;
    }
    lengths[last!.seat] = at;
    for (final e in lengths.entries) {
      // The vote starts inside a time step: allow one step (0.25 s).
      expect(
        e.value,
        closeTo(m.seats[e.key]!.isBot ? 5 : 15, OnlineMatch.step),
        reason: 'seat ${e.key}',
      );
    }
    final ballots = m.verdict!.ballots;
    for (final h in m.humanSeats.where(lengths.containsKey)) {
      expect(ballots[h], 0, reason: 'a silent human abstains');
    }
  });

  // DECISIONS "A 10-second wait between a player's sentences".
  test('a player waits 10 seconds between sentences, but answers an '
      'accusation at once', () {
    final o = OnlineMatch(three, seed: 11);
    final m = o.match;
    while (m.phase != RoomPhase.discussion) {
      for (final s in m.humanSeats) {
        if (o.gateNeed.contains(s)) o.apply(OnlineInput(s, 'ack'));
        if (m.nightWaiting.contains(s)) o.apply(OnlineInput(s, 'done'));
      }
      o.advance();
    }
    final a = m.livingHumans[0], b = m.livingHumans[1];
    Json say(int seat, StatementKind k, [int? t]) => {
      'st': statementJson(Statement(seat, k, target: t)),
    };
    expect(o.apply(OnlineInput(a, 'say', say(a, StatementKind.pass))), isTrue);
    expect(m.talkWait(a), 10);
    expect(o.apply(OnlineInput(a, 'say', say(a, StatementKind.pass))), isFalse);
    // B accuses A; A answers at once (once), B waits.
    expect(
      o.apply(OnlineInput(b, 'say', say(b, StatementKind.suspect, a))),
      isTrue,
    );
    expect(m.owesReply(a), isTrue);
    expect(
      o.apply(OnlineInput(a, 'say', say(a, StatementKind.innocent))),
      isTrue,
    );
    expect(m.owesReply(a), isFalse);
    expect(o.apply(OnlineInput(a, 'say', say(a, StatementKind.pass))), isFalse);
    expect(o.apply(OnlineInput(b, 'say', say(b, StatementKind.pass))), isFalse);
    for (var i = 0; i < 40; i++) {
      o.advance(); // 10 seconds
    }
    expect(m.talkWait(a), 0);
    expect(o.apply(OnlineInput(a, 'say', say(a, StatementKind.pass))), isTrue);
    // The player's copy shows the wait and the reply right.
    final copy = RemoteMatch((_, _) {})
      ..applyPublic(wire(o.publicState()))
      ..applyPrivate(wire(o.privateState(a)));
    expect(copy.talkWait(a), 10);
    expect(copy.owesReply(a), isFalse);
  });

  test('the one-phone discussion has no wait', () {
    final m = RoomMatch(three, seed: 11);
    expect(m.settings.online, isFalse);
    expect(m.talkWait(1), 0);
  });

  test('votes stay hidden until everyone has voted', () {
    var checked = 0;
    for (var seed = 1; seed <= 12; seed++) {
      runMatch(
        seed,
        each: (host, phones) {
          final m = host.match;
          if (m.phase != RoomPhase.vote) return;
          final pub = host.publicState();
          // Today's ballots are nowhere in what the phones receive.
          expect(
            host.publicLog.where((e) => e.type == 'VOTE' && e.round == m.round),
            isEmpty,
          );
          final v = pub['verdict'] as Json?;
          if (v != null) expect(v['b'], isNot(isEmpty)); // yesterday's
          // Only "who already voted".
          expect(pub['done'], m.doneTurns);
          checked++;
        },
      );
    }
    expect(checked, greaterThan(100));
  });

  test('no phone receives a hidden role or another player\'s night choice', () {
    for (var seed = 1; seed <= 10; seed++) {
      runMatch(
        seed,
        humans: const [
          HumanPlayer('أ', 1),
          HumanPlayer('ب', 2),
          HumanPlayer('ج', 3),
          HumanPlayer('د', 4),
          HumanPlayer('هـ', 5),
          HumanPlayer('و', 6),
        ],
        each: (host, phones) {
          final m = host.match;
          if (m.ended) return;
          final pub = host.publicState();
          for (final p in (pub['revealed'] as List)) {
            expect(m.alive.contains((p as List)[0]), isFalse);
          }
          expect(jsonEncode(pub), isNot(contains('"role"')));
          for (final s in m.humanSeats) {
            final priv = host.privateState(s);
            final mafia = m.roleOf(s) == Role.mafia;
            expect(
              priv.containsKey('picks'),
              mafia && m.phase == RoomPhase.night,
            );
            expect(priv['mates'], mafia ? isNotEmpty : isEmpty);
            if (m.roleOf(s) != Role.doctor) {
              expect(priv.containsKey('prev'), isFalse);
            }
            // Night options and the Detective's answer only to their own
            // player, only while his night is open.
            if (!(m.nightOpen && m.nightWaiting.contains(s))) {
              expect(priv['opts'], isEmpty);
              expect(priv.containsKey('saw'), isFalse);
            }
            if (m.roleOf(s) != Role.detective) {
              expect(priv.containsKey('saw'), isFalse);
            }
          }
          // The copies know exactly what their phone may know.
          for (final p in phones) {
            for (final x in m.allSeats) {
              final may =
                  x == p.seat ||
                  !m.alive.contains(x) ||
                  (m.roleOf(p.seat) == Role.mafia && m.roleOf(x) == Role.mafia);
              if (may) {
                expect(p.m.roleOf(x), m.roleOf(x));
              } else {
                expect(() => p.m.roleOf(x), throwsStateError);
              }
            }
          }
        },
      );
    }
  });

  test('a player\'s copy shows what the host\'s match shows', () {
    var compared = 0;
    for (var seed = 20; seed < 26; seed++) {
      runMatch(
        seed,
        each: (host, phones) {
          final m = host.match;
          for (final p in phones) {
            final c = p.m;
            expect(c.phase, m.phase);
            expect(c.round, m.round);
            expect(c.living, m.living);
            expect(c.livingHumans, m.livingHumans);
            expect(c.feed.map((e) => e.text), m.feed.map((e) => e.text));
            expect(c.publicLog.length, m.publicLog.length);
            if (m.nightOpen) {
              // The shared night: a phone shows its own night until done.
              final mine = m.nightWaiting.contains(p.seat);
              expect(c.currentTurn?.seat, mine ? p.seat : null);
              expect(c.turnLeft, mine ? m.nightLeft : 0);
            } else {
              expect(c.currentTurn?.seat, m.currentTurn?.seat);
              expect(c.turnLeft, m.turnLeft);
            }
            expect(c.hintTarget, m.hintTarget);
            expect(c.accused, m.accused);
            expect(c.verdict?.out, m.verdict?.out);
            expect(c.verdict?.ballots, m.verdict?.ballots);
            // An unchanged verdict keeps its identity across updates.
            final before = c.verdict;
            p.refresh(host);
            expect(identical(c.verdict, before), isTrue);
            expect(c.roleOf(p.seat), m.roleOf(p.seat));
            if (m.publicLog.any((e) => e.type.endsWith('DEATH_ANNOUNCE'))) {
              expect(c.nightVictim, m.nightVictim);
            }
            if (m.phase == RoomPhase.discussion) {
              expect(
                c.challengeable(p.seat).map((e) => e.text),
                m.challengeable(p.seat).map((e) => e.text),
              );
              expect(c.askWhyTargets(p.seat), m.askWhyTargets(p.seat));
              for (final x in m.living) {
                for (final k in [StatementKind.suspect, StatementKind.trust]) {
                  expect(
                    c.reasonsFor(k, p.seat, x).map((f) => f.text),
                    m.reasonsFor(k, p.seat, x).map((f) => f.text),
                  );
                }
              }
              compared++;
            }
            if (m.nightOpen && m.nightWaiting.contains(p.seat)) {
              expect(c.nightOptions(p.seat), m.nightOptions(p.seat));
              expect(c.detectiveSawMafia, m.sawOf(p.seat));
              if (m.roleOf(p.seat) == Role.mafia) {
                expect(c.mafiaTeamPicks(), m.mafiaTeamPicks());
                for (final o in c.nightOptions(p.seat)) {
                  expect(c.botsAgreeWith(o), m.botsAgreeWith(o));
                }
              }
            }
          }
          if (m.ended) {
            for (final p in phones) {
              expect(p.m.summary!.outcome, m.summary!.outcome);
              expect(
                p.m.summary!.seats.map((s) => s.info.realName),
                m.summary!.seats.map((s) => s.info.realName),
              );
            }
          }
        },
      );
    }
    expect(compared, greaterThan(500));
  });

  test(
    'a match is rebuilt exactly from its seed and inputs (host hand-over)',
    () {
      for (var seed = 1; seed <= 8; seed++) {
        final (host, log) = runMatch(seed);
        expect(host.match.ended, isTrue);
        final again = OnlineMatch.replay(
          three,
          const RoomSettings(),
          seed,
          log,
          host.steps,
        );
        expect(snapshot(again), snapshot(host), reason: 'seed $seed');
      }
    },
  );

  test('a match rebuilt halfway continues exactly like the original', () {
    for (var seed = 30; seed <= 35; seed++) {
      final (full, fullLog) = runMatch(seed);
      final half = full.steps ~/ 2;
      final (part, partLog) = runMatch(seed, stopAt: half);
      final rebuilt = OnlineMatch.replay(
        three,
        const RoomSettings(),
        seed,
        partLog,
        part.steps,
      );
      expect(snapshot(rebuilt), snapshot(part));
      // Continue the rebuilt match with the rest of the original inputs.
      for (final (step, input) in fullLog.where((e) => e.$1 >= half)) {
        while (rebuilt.steps < step) {
          rebuilt.advance();
        }
        rebuilt.apply(input);
      }
      while (rebuilt.steps < full.steps) {
        rebuilt.advance();
      }
      expect(snapshot(rebuilt), snapshot(full), reason: 'seed $seed');
    }
  });

  test('a sentence may only carry a reason or quote taken from the match', () {
    final (host, _) = runMatch(7, stopAt: 1);
    final o = OnlineMatch(three, seed: 7);
    expect(host.match.phase, o.match.phase);
    // Reach the first discussion with everyone acknowledging at once.
    while (o.match.phase != RoomPhase.discussion) {
      for (final s in o.match.humanSeats) {
        o.apply(OnlineInput(s, 'ack'));
      }
      o.advance();
    }
    final me = o.match.livingHumans.first;
    final target = o.match.living.firstWhere((s) => s != me);
    final bad = Statement(
      me,
      StatementKind.suspect,
      target: target,
      reason: 'كلام من عندي',
    );
    expect(
      o.apply(OnlineInput(me, 'say', {'st': statementJson(bad)})),
      isFalse,
    );
    final other = o.match.livingHumans.last;
    final asOther = Statement(other, StatementKind.innocent);
    expect(
      o.apply(OnlineInput(me, 'say', {'st': statementJson(asOther)})),
      isFalse,
    );
    final good = Statement(me, StatementKind.suspect, target: target);
    expect(
      o.apply(OnlineInput(me, 'say', {'st': statementJson(good)})),
      isTrue,
    );
    expect(o.match.feed.last.speaker, me);
    final quoteBad = Statement(
      me,
      StatementKind.challenge,
      target: target,
      quoted: 'جملة محدش قالها',
    );
    expect(
      o.apply(OnlineInput(me, 'say', {'st': statementJson(quoteBad)})),
      isFalse,
    );
  });

  // DECISIONS "Bots are ready to vote too".
  test('the discussion ends when every human and every bot is ready; a '
      'human can take it back', () {
    final o = OnlineMatch(three, seed: 11);
    final m = o.match;
    while (m.phase != RoomPhase.discussion) {
      for (final s in m.humanSeats) {
        o.apply(OnlineInput(s, 'ack'));
        if (m.nightWaiting.contains(s)) o.apply(OnlineInput(s, 'done'));
      }
      o.advance();
    }
    final humans = m.livingHumans;
    expect(m.botsQuiet, isFalse); // the bots have not spoken yet
    for (final s in humans) {
      o.apply(OnlineInput(s, 'ready'));
    }
    expect(m.phase, RoomPhase.discussion, reason: 'the bots still talk');
    expect(
      o.publicState()['readyBots'],
      lessThan(m.living.length - humans.length),
    );
    // Taken back by mistake.
    expect(o.apply(OnlineInput(humans.first, 'ready', {'on': false})), isTrue);
    while (!m.botsQuiet) {
      o.advance();
    }
    o.advance();
    expect(m.phase, RoomPhase.discussion, reason: 'one human is not ready');
    expect(
      o.publicState()['readyBots'],
      m.living.where((x) => m.seats[x]!.isBot).length,
    );
    o.apply(OnlineInput(humans.first, 'ready'));
    expect(m.phase, isNot(RoomPhase.discussion));
  });

  test('one phone: ready waits for the bots, and is taken back', () {
    final m = RoomMatch(three, seed: 11);
    while (m.phase != RoomPhase.discussion) {
      final t = m.currentTurn;
      if (t != null) {
        m.startTurn();
        if (t.kind == TurnKind.vote) {
          m.castVote(null);
        } else {
          m.endTurn();
        }
      } else {
        m.continueGame();
      }
    }
    m.toggleReady();
    expect(m.phase, RoomPhase.discussion);
    m.toggleReady();
    expect(m.readyPressed, isFalse);
    for (var i = 0; i < 400 && !m.botsQuiet; i++) {
      m.tick(1);
    }
    expect(m.phase, RoomPhase.discussion);
    m.toggleReady();
    expect(m.phase, isNot(RoomPhase.discussion));
  });

  test('200 online matches with careless players end without an error', () {
    final outcomes = <Outcome, int>{};
    var minutes = 0.0;
    for (var seed = 100; seed < 300; seed++) {
      final n = 1 + seed % 5;
      final humans = [
        for (var i = 0; i < n; i++)
          HumanPlayer('لاعب $i', 1 + (seed + i * 7) % 60),
      ];
      if (humans.map((h) => h.characterId).toSet().length != n) continue;
      final (host, _) = runMatch(seed, humans: humans);
      expect(host.match.ended, isTrue, reason: 'seed $seed');
      outcomes.update(
        host.match.game.outcome!,
        (v) => v + 1,
        ifAbsent: () => 1,
      );
      minutes += host.steps * OnlineMatch.step / 60;
    }
    // ignore: avoid_print
    print(
      'online outcomes $outcomes, mean length '
      '${(minutes / outcomes.values.reduce((a, b) => a + b)).toStringAsFixed(1)} minutes',
    );
  });
}
