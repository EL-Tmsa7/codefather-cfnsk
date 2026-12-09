import 'dart:math';

import 'package:codefather_core/judges.dart';
import 'package:codefather_core/playable_levels.dart';
import 'package:codefather_core/room.dart';
import 'package:codefather_core/room/bot_brain.dart';
import 'package:test/test.dart';

const three = [
  HumanPlayer('أحمد', 4),
  HumanPlayer('سلمى', 2),
  HumanPlayer('نور', 33),
];

/// The first seed in [from..] whose match gives the first human [role].
RoomMatch withRole(
  Role role, {
  List<HumanPlayer> humans = three,
  RoomSettings settings = const RoomSettings(),
  int from = 1,
}) {
  for (var seed = from; ; seed++) {
    final m = RoomMatch(humans, settings: settings, seed: seed);
    final first = m.humanSeats.firstWhere(
      (s) => m.seats[s]!.realName == humans.first.realName,
    );
    if (m.roleOf(first) == role) return m;
  }
}

int seatOf(RoomMatch m, String realName) =>
    m.humanSeats.firstWhere((s) => m.seats[s]!.realName == realName);

void passRoleCards(RoomMatch m) {
  while (m.phase == RoomPhase.roleReveal) {
    m.startTurn();
    m.endTurn();
  }
}

/// Plays the current private turn with a random legal choice.
void randomTurn(RoomMatch m, Random r) {
  final t = m.currentTurn!;
  m.startTurn();
  switch (t.kind) {
    case TurnKind.roleCard:
      m.endTurn();
    case TurnKind.night:
      final options = m.nightOptions(t.seat);
      if (options.isNotEmpty && r.nextInt(10) > 0) {
        m.confirmNight(options[r.nextInt(options.length)]);
      }
      m.endTurn();
    case TurnKind.vote:
      final others = m.living.where((s) => s != t.seat).toList();
      m.castVote(r.nextInt(6) == 0 ? null : others[r.nextInt(others.length)]);
    case TurnKind.prison:
      m.castPrison({for (final a in m.accused) a: r.nextBool()});
  }
}

/// Random humans: a few sentences, sometimes the judge, then time runs out
/// or everyone is ready.
void randomDiscussion(RoomMatch m, Random r) {
  var guard = 0;
  while (m.phase == RoomPhase.discussion && guard++ < 400) {
    m.tick(1);
    if (m.phase != RoomPhase.discussion) break;
    final humans = m.livingHumans;
    if (humans.isNotEmpty && r.nextInt(8) == 0) {
      final speaker = humans[r.nextInt(humans.length)];
      final others = m.living.where((s) => s != speaker).toList();
      final kind = StatementKind.values[r.nextInt(StatementKind.values.length)];
      int? target;
      String? quoted;
      if (kind == StatementKind.challenge) {
        final c = m.challengeable(speaker);
        if (c.isEmpty) continue;
        target = c.first.speaker;
        quoted = c.first.text;
      } else if (kind == StatementKind.askWhyVote) {
        final t = m.askWhyTargets(speaker);
        if (t.isEmpty) continue;
        target = t[r.nextInt(t.length)];
      } else if (kind.needsTarget) {
        target = others[r.nextInt(others.length)];
      }
      final reasons = m.reasonsFor(kind, speaker, target);
      m.speak(
        Statement(
          speaker,
          kind,
          target: target,
          quoted: quoted,
          reason: reasons.isEmpty ? null : reasons.first.text,
        ),
      );
    }
    if (m.canAsk && r.nextInt(3) == 0) {
      m.askJudge(humans[r.nextInt(humans.length)]);
    }
    if (m.botsDone && r.nextInt(40) == 0) m.endDiscussion();
  }
}

RoomMatch playOut(RoomMatch m, Random r) {
  var guard = 0;
  while (!m.ended && guard++ < 5000) {
    if (m.currentTurn != null) {
      randomTurn(m, r);
    } else if (m.phase == RoomPhase.morning || m.phase == RoomPhase.verdict) {
      m.continueGame();
    } else if (m.phase == RoomPhase.discussion) {
      randomDiscussion(m, r);
    } else {
      fail('stuck in ${m.phase}');
    }
  }
  expect(m.ended, isTrue);
  return m;
}

void main() {
  group('text data', () {
    test('60 characters, 10 different catchphrases each', () {
      expect(characters, hasLength(60));
      for (final c in characters) {
        expect(c.catchphrases.toSet(), hasLength(10), reason: c.name);
      }
      expect(characters.where((c) => c.female), hasLength(21));
    });
    test('narrator and judge lines needed by the match exist', () {
      for (final s in [
        'welcome',
        'night',
        'no_death',
        'death_citizen',
        'death_doctor',
        'death_detective',
        'expel_citizen',
        'expel_doctor',
        'expel_detective',
        'expel_mafia',
        'no_expel',
        'gotcha',
        'jail',
        'no_jail',
        'win_village',
        'win_mafia',
        'draw',
      ]) {
        expect(narratorLines[s], isNotEmpty, reason: s);
      }
      expect(narratorLines['death_citizen']!.every((l) => l.takesName), isTrue);
      for (final g in [
        'hint',
        'claim',
        'after',
        'pre_claim',
        'innocent',
        'guilty',
        'guilty_all',
        'right',
        'wrong',
      ]) {
        expect(judgeLines[g], isNotEmpty, reason: g);
      }
      expect(judgeLines['hint']!.take(6).map((l) => l.code), [
        for (var i = 1; i <= 6; i++) 'judge_hint_0$i',
      ]);
      expect(storyDecided, hasLength(9));
      expect(storyEvents, hasLength(6));
      expect(judgeExplain.every((p) => p.length == 2), isTrue);
    });
  });

  group('setup and role card', () {
    test('humans keep their characters, bots fill 15 seats', () {
      final m = RoomMatch(three, seed: 3);
      expect(m.seats, hasLength(15));
      expect(m.humanSeats, hasLength(3));
      expect(m.seats.values.map((s) => s.character.id).toSet(), hasLength(15));
      expect(m.seats[seatOf(m, 'أحمد')]!.character.id, 4);
      final roles = m.game.roles.values.toList();
      expect(roles.where((r) => r == Role.mafia), hasLength(3));
      expect(roles.where((r) => r == Role.doctor), hasLength(1));
      expect(roles.where((r) => r == Role.detective), hasLength(1));
      expect(m.game.revealRoles, isTrue);
      expect(m.game.humans, m.humanSeats.toSet());
    });
    test('same character twice or the baseline judge are refused', () {
      expect(
        () => RoomMatch(const [HumanPlayer('a', 1), HumanPlayer('b', 1)]),
        throwsArgumentError,
      );
      expect(
        () => RoomMatch(
          three,
          settings: const RoomSettings(judge: JudgeId.blind),
        ),
        throwsArgumentError,
      );
    });
    test('one private role card per human, then the night', () {
      final m = RoomMatch(three, seed: 3);
      expect(m.phase, RoomPhase.roleReveal);
      expect(m.feed.first.kind, FeedKind.narrator); // welcome (د-1)
      final seen = <int>[];
      while (m.phase == RoomPhase.roleReveal) {
        expect(m.currentTurn!.kind, TurnKind.roleCard);
        seen.add(m.currentTurn!.seat);
        m.startTurn();
        m.endTurn();
      }
      expect(seen, m.humanSeats);
      expect(m.phase, RoomPhase.night);
    });
    test('a Mafia player sees exactly the two teammates', () {
      final m = withRole(Role.mafia);
      final me = seatOf(m, 'أحمد');
      final mates = m.mafiaTeammates(me);
      expect(mates, hasLength(2));
      expect(mates.every((s) => m.roleOf(s) == Role.mafia), isTrue);
      final citizen = m.game.roles.keys.firstWhere(
        (s) => m.roleOf(s) == Role.citizen,
      );
      expect(m.mafiaTeammates(citizen), isEmpty);
    });
  });

  group('night', () {
    test('every living human takes a night turn, Citizens too', () {
      final m = withRole(Role.citizen);
      passRoleCards(m);
      final turns = <int>[];
      while (m.phase == RoomPhase.night) {
        turns.add(m.currentTurn!.seat);
        m.startTurn();
        m.endTurn();
      }
      expect(turns, m.humanSeats);
      expect(m.phase, anyOf(RoomPhase.morning, RoomPhase.ended));
    });
    test('illegal choices are refused; the Detective sees the truth', () {
      final m = withRole(
        Role.detective,
        humans: const [HumanPlayer('أحمد', 4)],
      );
      passRoleCards(m);
      final me = m.currentTurn!.seat;
      m.startTurn();
      expect(() => m.confirmNight(me), throwsArgumentError);
      final target = m.nightOptions(me).first;
      m.confirmNight(target);
      expect(m.detectiveSawMafia, m.roleOf(target) == Role.mafia);
      m.endTurn();
      expect(m.phase, isNot(RoomPhase.night));
    });
    test('Mafia cannot target a teammate; Doctor not himself', () {
      final mafia = withRole(
        Role.mafia,
        humans: const [HumanPlayer('أحمد', 4)],
      );
      passRoleCards(mafia);
      final me = mafia.currentTurn!.seat;
      mafia.startTurn();
      expect(
        () => mafia.confirmNight(mafia.mafiaTeammates(me).first),
        throwsArgumentError,
      );
      final doctor = withRole(
        Role.doctor,
        humans: const [HumanPlayer('أحمد', 4)],
      );
      passRoleCards(doctor);
      final d = doctor.currentTurn!.seat;
      doctor.startTurn();
      expect(() => doctor.confirmNight(d), throwsArgumentError);
    });
    test('a missed night turn is an abstention (د-9)', () {
      final m = withRole(Role.doctor, humans: const [HumanPlayer('أحمد', 4)]);
      passRoleCards(m);
      m.startTurn();
      m.tick(61);
      expect(m.phase, isNot(RoomPhase.night));
      final protect = m.game.narrator.firstWhere(
        (e) => e.type == 'DOCTOR_PROTECT',
      );
      expect(protect.target, isNull);
    });
    test('the morning reveals the victim and his role (V01)', () {
      for (var seed = 1; seed < 40; seed++) {
        final m = RoomMatch(const [HumanPlayer('أحمد', 4)], seed: seed);
        passRoleCards(m);
        while (m.phase == RoomPhase.night) {
          m.startTurn();
          m.endTurn();
        }
        final death = m.game.publicEvents
            .where((e) => e.type == 'DEATH_ANNOUNCE')
            .firstOrNull;
        if (death == null) continue;
        final reveal = m.game.publicEvents.firstWhere(
          (e) => e.type == 'ROLE_REVEAL',
        );
        expect(reveal.target, death.target);
        expect(reveal.result, isNot('MAFIA'));
        expect(m.feed.last.text, contains(m.name(death.target!)));
        return;
      }
      fail('no night death in 40 seeds');
    });
  });

  group('bot Mafia beside a human Mafia (Ahmed: «يكون فيه ذكاء»)', () {
    test('they agree with a pick as dangerous as their best', () {
      final d = {1: 0.0, 2: 1.0, 3: 10.0, 4: 9.0};
      expect(BotBrain.agrees(4, 3, d, targetless: 0), isTrue);
      expect(BotBrain.agrees(2, 3, d, targetless: 0), isFalse);
    });
    test('they refuse a skip that loses or that spares a likely Detective', () {
      final calm = {1: 0.0, 2: 1.0};
      expect(BotBrain.agrees(0, 2, calm, targetless: 0), isTrue);
      expect(BotBrain.agrees(0, 2, calm, targetless: 2), isFalse);
      expect(BotBrain.agrees(0, 3, {3: 5.0}, targetless: 0), isFalse);
    });
    test('a player who exposed a real Mafia member is their target', () {
      final m = withRole(Role.mafia, humans: const [HumanPlayer('أحمد', 4)]);
      final me = seatOf(m, 'أحمد');
      final mate = m.mafiaTeammates(me).first;
      final citizens = m.living
          .where((s) => m.roleOf(s) == Role.citizen)
          .toList();
      final exposer = citizens[0], quiet = citizens[1];
      final events = [
        Event(
          1,
          1,
          'DAY',
          'CLAIM_CHECK',
          actor: exposer,
          target: mate,
          result: 'MAFIA',
        ),
      ];
      final brain = BotBrain(1);
      final d = brain.danger(m.game, events);
      expect(brain.bestDanger(d), exposer);
      expect(BotBrain.agrees(quiet, exposer, d, targetless: 0), isFalse);
    });
    test('in a match: bots refuse a quiet pick and outvote it', () {
      const pair = [HumanPlayer('أحمد', 4), HumanPlayer('سلمى', 2)];
      for (var seed = 1; seed < 500; seed++) {
        final m = RoomMatch(pair, seed: seed);
        final me = seatOf(m, 'أحمد'), salma = seatOf(m, 'سلمى');
        if (m.roleOf(me) != Role.mafia || m.roleOf(salma) != Role.citizen) {
          continue;
        }
        final mates = m.mafiaTeammates(me);
        if (mates.any((s) => !m.seats[s]!.isBot)) continue;
        passRoleCards(m);
        while (m.phase == RoomPhase.night) {
          m.startTurn();
          m.confirmNight(0); // no kill on night 1 (Mafia: skip)
          m.endTurn();
        }
        if (m.phase != RoomPhase.morning || !m.game.alive.contains(salma)) {
          continue;
        }
        m.continueGame();
        // Salma publicly names a real Mafia member.
        m.speak(Statement(salma, StatementKind.checkedMafia, target: mates[0]));
        m.endDiscussion();
        while (m.currentTurn != null) {
          m.startTurn();
          m.castVote(null);
        }
        if (m.ended || !m.game.alive.contains(salma)) continue;
        m.continueGame(); // night 2
        // Both bot teammates must still be alive to outvote the human.
        if (mates.any((s) => !m.game.alive.contains(s))) continue;
        while (m.currentTurn!.seat != me) {
          m.startTurn();
          m.endTurn();
        }
        m.startTurn();
        final quiet = m
            .nightOptions(me)
            .firstWhere((s) => s != salma && m.roleOf(s) == Role.citizen);
        expect(m.botsAgreeWith(salma), isTrue);
        expect(m.botsAgreeWith(quiet), isFalse);
        m.confirmNight(quiet);
        final picks = m.mafiaTeamPicks();
        for (final mate in m.mafiaTeammates(me)) {
          if (m.game.alive.contains(mate)) expect(picks[mate], salma);
        }
        m.endTurn();
        while (m.currentTurn != null) {
          m.startTurn();
          m.endTurn();
        }
        final kills = m.game.narrator.where(
          (e) => e.type == 'MAFIA_KILL_CHOICE' && e.round == 2,
        );
        expect(
          kills.where((e) => e.target == salma).length,
          greaterThan(kills.where((e) => e.target == quiet).length),
        );
        return;
      }
      fail('no seed with the needed roles');
    });
  });

  group('discussion', () {
    RoomMatch toDiscussion({
      int seed = 5,
      RoomSettings s = const RoomSettings(),
    }) {
      final m = RoomMatch(three, settings: s, seed: seed);
      final r = Random(seed);
      while (m.phase != RoomPhase.discussion && !m.ended) {
        if (m.currentTurn != null) {
          randomTurn(m, r);
        } else {
          m.continueGame();
        }
      }
      return m;
    }

    test('each living bot says exactly one main sentence per day', () {
      final m = toDiscussion();
      final round = m.game.round;
      for (var i = 0; i < 60 && !m.botsDone; i++) {
        m.tick(1);
      }
      expect(m.botsDone, isTrue);
      final bots = m.living.where((s) => m.seats[s]!.isBot);
      for (final b in bots) {
        final main = m.game.publicEvents.where(
          (e) =>
              e.round == round &&
              e.actor == b &&
              (e.type == 'ACCUSE' || e.type == 'CLAIM_CHECK'),
        );
        expect(main, hasLength(1), reason: 'bot $b');
      }
    });
    test(
      'every sentence carries a catchphrase, not the same twice in a row',
      () {
        final m = toDiscussion();
        final speaker = m.livingHumans.first;
        final phrases = <String>[];
        for (var i = 0; i < 10; i++) {
          m.speak(Statement(speaker, StatementKind.pass));
          phrases.add(m.feed.last.catchphrase!);
        }
        expect(phrases.toSet(), hasLength(10));
        expect(
          m.seats[speaker]!.character.catchphrases.toSet(),
          phrases.toSet(),
        );
      },
    );
    test('an accused bot replies once with a reason', () {
      final m = toDiscussion();
      final human = m.livingHumans.first;
      final bot = m.living.firstWhere((s) => m.seats[s]!.isBot);
      m.speak(Statement(human, StatementKind.suspect, target: bot));
      m.speak(Statement(human, StatementKind.suspect, target: bot));
      for (var i = 0; i < 5; i++) {
        m.tick(1);
      }
      final replies = m.game.publicEvents.where(
        (e) => e.type == 'CLAIM_INNOCENT' && e.actor == bot,
      );
      expect(replies, hasLength(1));
    });
    test('the judge opens after the bots, from day 3 only', () {
      final m = toDiscussion();
      expect(m.game.round, 1);
      for (var i = 0; i < 60; i++) {
        m.tick(1);
      }
      expect(m.canAsk, isFalse); // day 1
      expect(() => m.askJudge(m.livingHumans.first), throwsStateError);
    });
    test('an unused hint stays; after use two full days pass (rule 8)', () {
      // Policy: nobody asks on day 3, the first human asks on day 4.
      Map<int, bool> run(int seed) {
        final m = RoomMatch(three, seed: seed);
        final r = Random(seed);
        final askable = <int, bool>{};
        var guard = 0;
        while (!m.ended && guard++ < 3000) {
          if (m.currentTurn != null) {
            randomTurn(m, r);
          } else if (m.phase == RoomPhase.discussion) {
            while (!m.botsDone) {
              m.tick(1);
            }
            if (m.phase != RoomPhase.discussion) continue;
            if (m.livingHumans.isNotEmpty) askable[m.game.round] = m.canAsk;
            if (m.canAsk && m.game.round == 4) {
              m.askJudge(m.livingHumans.first);
              expect(m.canAsk, isFalse); // once a day
            }
            m.endDiscussion();
          } else {
            m.continueGame();
          }
        }
        return askable;
      }

      for (var seed = 1; seed <= 200; seed++) {
        final askable = run(seed);
        if (!askable.containsKey(7)) continue;
        expect(askable[1], isFalse);
        expect(askable[2], isFalse);
        expect(askable[3], isTrue);
        expect(askable[4], isTrue); // the unused day-3 hint stayed
        expect(askable[5], isFalse); // used on day 4: days 5 and 6 blocked
        expect(askable[6], isFalse);
        expect(askable[7], isTrue);
        return;
      }
      fail('no match reached day 7 with a human alive');
    });
    test('with the judge off there is no hint and no «مسكتكم»', () {
      for (var seed = 1; seed <= 20; seed++) {
        final m = playOut(
          RoomMatch(
            three,
            settings: const RoomSettings(judgeOn: false),
            seed: seed,
          ),
          Random(seed),
        );
        final types = m.game.narrator.map((e) => e.type);
        expect(types, isNot(contains('ASK_CODEFATHER')));
        expect(types, isNot(contains('CODEFATHER_ANNOUNCE')));
        expect(types, isNot(contains('PRISON_BALLOT')));
      }
    });
  });

  group('what the judge reads (T2-F13)', () {
    test('silent players count as speech without a claim', () {
      final events = [
        const Event(1, 1, 'DAY', 'DAY_START'),
        const Event(2, 1, 'DAY', 'TRUST', actor: 2, target: 3),
        const Event(3, 1, 'DAY', 'VOTE', actor: 1, target: 2),
      ];
      final v = judgeView(events, {
        1: {1, 2, 3},
      });
      final speech = v.where((e) => e.type == 'ACCUSE').toList();
      expect(speech.map((e) => e.actor), [1, 2, 3]);
      expect(speech.every((e) => e.target == null), isTrue);
      expect(v.map((e) => e.type), isNot(contains('TRUST')));
      expect(v.indexWhere((e) => e.type == 'VOTE'), greaterThan(3));
    });
    test('one main claim per player per day; late clears do not count', () {
      final events = [
        const Event(
          1,
          2,
          'DAY',
          'CLAIM_CHECK',
          actor: 1,
          target: 5,
          result: 'MAFIA',
        ),
        const Event(
          2,
          2,
          'DAY',
          'CLAIM_CHECK',
          actor: 1,
          target: 6,
          result: 'NOT_MAFIA',
        ),
        const Event(3, 2, 'DAY', 'ACCUSE', actor: 1, target: 7),
        const Event(
          4,
          4,
          'DAY',
          'CLAIM_CHECK',
          actor: 2,
          target: 5,
          result: 'NOT_MAFIA',
        ),
      ];
      final v = judgeView(events, {
        2: {1, 2},
        4: {1, 2},
      });
      final day2 = v.where((e) => e.round == 2 && e.actor == 1).toList();
      expect(day2, hasLength(1));
      expect(day2.single.result, 'MAFIA');
      final day4 = v.where((e) => e.round == 4 && e.actor == 2).single;
      expect(day4.type, 'ACCUSE'); // a clear after day 3 = no claim
    });
    test('on simulator logs the view changes no judge\'s advice', () {
      var states = 0;
      for (final id in [
        JudgeId.rookie,
        JudgeId.mentor,
        JudgeId.boss,
        JudgeId.scout,
        JudgeId.informant,
        JudgeId.codefather,
      ]) {
        for (final seed in [21, 22, 23, 24]) {
          playJudge(
            seed,
            id,
            smartMafia: true,
            onHintState: (game, living, weights, first) {
              final raw = game.narrator;
              final alive = <int, Set<int>>{};
              for (final e in raw) {
                if (e.visibility == 'ALL' &&
                    e.actor != null &&
                    (e.type == 'ACCUSE' || e.type == 'CLAIM_CHECK')) {
                  (alive[e.round] ??= {}).add(e.actor!);
                }
              }
              final a = JudgeAdvisor(
                id,
              ).advise(raw, living, ordinaryWeights: weights);
              final b = JudgeAdvisor(
                id,
              ).advise(judgeView(raw, alive), living, ordinaryWeights: weights);
              expect(b.target, a.target, reason: '${id.name} seed $seed');
              for (final s in living) {
                expect(b.suspicion[s], closeTo(a.suspicion[s]!, 1e-9));
              }
              states++;
            },
          );
        }
      }
      expect(states, greaterThan(20));
    });
  });

  group('vote', () {
    test('no self-vote; a missed vote is an abstention; all shown at once', () {
      final m = RoomMatch(const [HumanPlayer('أحمد', 4)], seed: 2);
      final r = Random(2);
      while (m.phase != RoomPhase.vote && !m.ended) {
        if (m.currentTurn != null) {
          randomTurn(m, r);
        } else if (m.phase == RoomPhase.discussion) {
          m.endDiscussion();
        } else {
          m.continueGame();
        }
      }
      expect(m.ended, isFalse, reason: 'seed 2 reaches the first vote');
      final me = m.currentTurn!.seat;
      m.startTurn();
      expect(() => m.castVote(me), throwsArgumentError);
      m.tick(61);
      expect(m.phase, anyOf(RoomPhase.verdict, RoomPhase.ended));
      expect(m.verdict!.ballots[me], 0);
      expect(m.verdict!.ballots.keys.toSet(), m.discussionAlive[1]);
    });
    test('on a hint day the innocent bots vote with the judge', () {
      var days = 0;
      for (var seed = 1; seed <= 30 && days < 5; seed++) {
        final m = RoomMatch(three, seed: seed);
        final r = Random(seed);
        var guard = 0;
        while (!m.ended && guard++ < 3000) {
          if (m.currentTurn != null) {
            randomTurn(m, r);
          } else if (m.phase == RoomPhase.discussion) {
            while (!m.botsDone) {
              m.tick(1);
            }
            if (m.phase != RoomPhase.discussion) continue;
            if (m.canAsk) m.askJudge(m.livingHumans.first);
            final hint = m.hintTarget;
            final round = m.game.round;
            m.endDiscussion();
            if (hint != null && m.phase == RoomPhase.vote) {
              while (m.currentTurn != null) {
                randomTurn(m, r);
              }
              final votes = m.game.narrator.where(
                (e) => e.type == 'VOTE' && e.round == round,
              );
              for (final v in votes) {
                final bot = m.seats[v.actor!]!.isBot;
                if (bot &&
                    m.roleOf(v.actor!) != Role.mafia &&
                    v.actor != hint) {
                  expect(v.target, hint);
                }
              }
              days++;
            }
          } else {
            m.continueGame();
          }
        }
      }
      expect(days, greaterThan(0));
    });
  });

  group('prison ballot (V05, V06, د-10)', () {
    test('55% of the eligible, abstainers counted, accused excluded', () {
      final m = Match.deal(15, 3, 7);
      m.night = false;
      // 10 alive, 2 accused: 8 eligible. 4 approvals fail, 5 jail.
      final alive = m.alive.toList()..sort();
      for (final s in alive.skip(10)) {
        m.alive.remove(s);
      }
      final a = m.alive.toList()..sort();
      final accused = a.take(2).toList();
      m.resolvePrisonBallot({accused[0]: 4, accused[1]: 5}, 8);
      final jailed = m.narrator
          .where((e) => e.type == 'JAIL')
          .map((e) => e.target)
          .toList();
      expect(jailed, [accused[1]]);
      expect(
        m.narrator.where((e) => e.type == 'ROLE_REVEAL').map((e) => e.target),
        [accused[1]],
      );
    });
    test('the rule compares whole numbers without rounding', () {
      // 11 eligible: 55% is 6.05, so 6 fails and 7 jails.
      for (final (approvals, jailed) in [(6, false), (7, true)]) {
        final m = Match.deal(15, 3, 3)..night = false;
        final seat = m.alive.first;
        m.resolvePrisonBallot({seat: approvals}, 11);
        expect(m.narrator.any((e) => e.type == 'JAIL'), jailed);
      }
    });
    test('in matches: accused never vote, humans counted, once a match', () {
      var ballots = 0;
      for (var seed = 1; seed <= 150 && ballots < 3; seed++) {
        final m = playOut(RoomMatch(three, seed: seed), Random(seed));
        final events = m.game.narrator;
        expect(
          events.where((e) => e.type == 'CODEFATHER_ANNOUNCE').length,
          lessThanOrEqualTo(1),
        );
        final announce = events
            .where((e) => e.type == 'CODEFATHER_ANNOUNCE')
            .firstOrNull;
        if (announce == null) continue;
        ballots++;
        final round = announce.round;
        final accused = m.gotchaAccused;
        final prisonVotes = events.where(
          (e) => e.type == 'PRISON_VOTE' && e.round == round,
        );
        expect(prisonVotes.every((e) => !accused.contains(e.actor)), isTrue);
        expect(
          events.where((e) => e.type == 'VOTE' && e.round == round),
          isEmpty,
        );
        // An ASK of the same day comes before the announcement (item 14).
        final ask = events.where(
          (e) => e.type == 'ASK_CODEFATHER' && e.round == round,
        );
        for (final e in ask) {
          expect(e.seq, lessThan(announce.seq));
        }
        final ballot = events.firstWhere(
          (e) => e.type == 'PRISON_BALLOT' && e.round == round,
        );
        final eligible = discussionEligible(m, round, accused);
        expect(ballot.note, contains('eligible=$eligible'));
      }
      expect(ballots, greaterThan(0), reason: 'no «مسكتكم» in 150 matches');
    });
  });

  group('end of match', () {
    test('real names, every role, story by setting, judge lines rule', () {
      for (final setting in StorySetting.values) {
        final m = playOut(
          RoomMatch(three, settings: RoomSettings(story: setting), seed: 4),
          Random(4),
        );
        final s = m.summary!;
        expect(s.seats, hasLength(15));
        expect(
          s.seats.where((x) => !x.info.isBot).map((x) => x.info.realName),
          containsAll(['أحمد', 'سلمى', 'نور']),
        );
        final reason = s.reason;
        if (setting == StorySetting.none ||
            reason == 'THREE_TARGETLESS_NIGHTS') {
          expect(s.story, isEmpty);
        } else if (setting == StorySetting.short) {
          expect(s.story, hasLength(1));
        } else {
          expect(s.story.length, greaterThan(1));
        }
        expect(s.judge.isEmpty, m.gotchaAccused.isEmpty);
      }
    });
    test('the story only tells what happened', () {
      final m = playOut(RoomMatch(three, seed: 8), Random(8));
      final lines = storyEventLines(m.game, m.name);
      final deaths = m.game.narrator.where((e) => e.type == 'DEATH_ANNOUNCE');
      for (final d in deaths) {
        expect(lines.any((l) => l.contains(m.name(d.target!))), isTrue);
      }
    });
  });

  test('300 full one-phone matches end without an error', () {
    final outcomes = <Outcome, int>{};
    var gotchas = 0, hints = 0, gotchaWithoutAsk = 0;
    for (var seed = 1; seed <= 300; seed++) {
      final humans = three.take(1 + seed % 3).toList();
      final judges = JudgeId.playable;
      final m = playOut(
        RoomMatch(
          humans,
          settings: RoomSettings(judge: judges[seed % judges.length]),
          seed: seed,
        ),
        Random(seed),
      );
      outcomes.update(m.game.outcome!, (n) => n + 1, ifAbsent: () => 1);
      final announce = m.game.narrator
          .where((e) => e.type == 'CODEFATHER_ANNOUNCE')
          .toList();
      expect(announce.length, lessThanOrEqualTo(1));
      if (announce.isNotEmpty) {
        gotchas++;
        final day = announce.single.round;
        if (!m.game.narrator.any(
          (e) => e.type == 'ASK_CODEFATHER' && e.round == day,
        )) {
          gotchaWithoutAsk++;
        }
        expect([
          JudgeId.boss,
          JudgeId.codefather,
        ], contains(judges[seed % judges.length]));
      }
      hints += m.game.narrator.where((e) => e.type == 'ASK_CODEFATHER').length;
      // Export rows: humans are not bots.
      for (final row in m.game.exportRows()) {
        final actor = row['actor'] as int?;
        if (actor != null && row['is_bot'] != null) {
          expect(row['is_bot'], m.seats[actor]!.isBot);
        }
      }
    }
    expect(outcomes.values.fold(0, (a, b) => a + b), 300);
    expect(hints, greaterThan(0));
    // «مسكتكم» is checked every day, not only after a question.
    expect(gotchaWithoutAsk, greaterThan(0));
    // ignore: avoid_print
    print(
      'outcomes $outcomes, gotcha matches $gotchas '
      '($gotchaWithoutAsk without a question that day), hints $hints',
    );
  });
}

/// Living seats on [round] at the ballot minus the accused.
int discussionEligible(RoomMatch m, int round, List<int> accused) {
  final alive = m.discussionAlive[round]!;
  return alive.where((s) => !accused.contains(s)).length;
}
