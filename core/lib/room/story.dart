/// The end of a room match: the narrator's story (V02, host setting short /
/// full / none) and the judge's end lines, said only after a «مسكتكم»
/// moment (December 8 decision). Everything comes from real events.
library;

import 'dart:math';

import '../data/judge_lines.dart';
import '../data/narrator_lines.dart';
import '../event_labels.dart' show roleLabel;
import '../match.dart';
import 'facts.dart';

enum StorySetting {
  short('قصيرة'),
  full('كاملة'),
  none('من غير حكاية');

  final String arabic;
  const StorySetting(this.arabic);
}

/// One line said at the end, with the audio clips that go with it.
class EndLine {
  final String speaker; // 'narrator' or 'judge'
  final String text;
  final List<String> clips;
  const EndLine(this.speaker, this.text, [this.clips = const []]);
}

String _fill(String template, Map<String, Object> values) {
  var s = template;
  values.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

/// Which "how it was decided" sentence fits the match (codes of
/// `storyDecided`), or null when no story is told (a Mafia loss after
/// three targetless nights, Task 1 rule 7).
String? storyCase(Match game, List<int> accused) {
  final events = game.narrator;
  final reason = events.lastWhere((e) => e.type == 'GAME_END').note;
  if (reason == 'THREE_TARGETLESS_NIGHTS') return null;
  bool mafia(int s) => game.roles[s] == Role.mafia;
  final jailed = [
    for (final e in events)
      if (e.type == 'JAIL') e.target!,
  ];
  final expelled = [
    for (final e in events)
      if (e.type == 'ELIMINATE') e.target!,
  ];
  switch (game.outcome!) {
    case Outcome.draw:
      return 'draw';
    case Outcome.village:
      if (jailed.any(mafia)) return 'village_by_judge';
      final detective = game.roles.keys.firstWhere(
        (s) => game.roles[s] == Role.detective,
      );
      final named = {
        for (final e in events)
          if (e.type == 'CLAIM_CHECK' &&
              e.actor == detective &&
              e.result == 'MAFIA')
            e.target,
      };
      final mafiaOut = expelled.where(mafia).toList();
      if (mafiaOut.isNotEmpty && mafiaOut.every(named.contains)) {
        return 'village_by_detective';
      }
      return 'village_by_vote';
    case Outcome.mafia:
      if (accused.isNotEmpty) {
        if (accused.every(mafia) && !accused.every(jailed.contains)) {
          return 'mafia_judge_ignored';
        }
        if (jailed.any((s) => !mafia(s))) return 'mafia_judge_wrong';
      }
      final innocentsOut = [
        ...expelled,
        ...jailed,
      ].where((s) => !mafia(s)).length;
      if (innocentsOut >= 2) return 'mafia_innocents_expelled';
      final detectiveGone = events.any(
        (e) =>
            (e.type == 'ROLE_REVEAL' && e.result == 'DETECTIVE') &&
            e.round <= 2,
      );
      if (detectiveGone) return 'mafia_detective_lost_early';
      return 'mafia_other';
  }
}

/// The narrator's ending story for [setting].
List<EndLine> narratorStory(
  Match game,
  StorySetting setting,
  String Function(int seat) name,
  List<int> accused,
) {
  if (setting == StorySetting.none) return const [];
  final code = storyCase(game, accused);
  if (code == null) return const [];
  final events = game.narrator;
  bool mafia(int s) => game.roles[s] == Role.mafia;
  final jailedMafia = [
    for (final e in events)
      if (e.type == 'JAIL' && mafia(e.target!)) e.target!,
  ];
  final innocentsOut = events
      .where(
        (e) => (e.type == 'ELIMINATE' || e.type == 'JAIL') && !mafia(e.target!),
      )
      .length;
  final reason = () {
    final claimed = events.any(
      (e) =>
          e.type == 'CLAIM_CHECK' &&
          e.result == 'MAFIA' &&
          jailedMafia.contains(e.target),
    );
    if (claimed) return 'ادعاءات الكشف';
    final votedInnocents = events.any(
      (e) =>
          e.type == 'VOTE' &&
          jailedMafia.contains(e.actor) &&
          e.target != null &&
          !mafia(e.target!),
    );
    return votedInnocents ? 'أصواتهم ضد الأبرياء' : 'كلامهم وأصواتهم';
  }();
  final lines = [
    EndLine(
      'narrator',
      _fill(storyDecided[code]!, {'reason': reason, 'count': innocentsOut}),
    ),
  ];
  if (setting == StorySetting.full) {
    lines.addAll(
      storyEventLines(game, name).map((t) => EndLine('narrator', t)),
    );
  }
  return lines;
}

/// The full story's event sentences, in the order they happened.
List<String> storyEventLines(Match game, String Function(int seat) name) {
  final events = game.narrator;
  final out = <String>[];
  final voteDays = <int>{};
  var firstMafiaDone = false;
  final found = <int>{};
  final kills = <int, Map<int, int>>{};
  final protects = <int, int?>{};
  void firstMafia(int seat, int day) {
    if (!firstMafiaDone && game.roles[seat] == Role.mafia) {
      firstMafiaDone = true;
      out.add(_fill(storyEvents[5], {'name': name(seat), 'day': day}));
    }
  }

  for (final e in events) {
    switch (e.type) {
      case 'MAFIA_KILL_CHOICE':
        (kills[e.round] ??= {})[e.actor!] = e.target ?? 0;
      case 'DOCTOR_PROTECT':
        protects[e.round] = e.target;
      case 'DETECTIVE_RESULT' when e.result == 'MAFIA' && e.target != null:
        if (found.add(e.target!)) {
          out.add(
            _fill(storyEvents[3], {'day': e.round, 'name': name(e.target!)}),
          );
        }
      case 'DEATH_ANNOUNCE':
        out.add(
          _fill(storyEvents[0], {'night': e.round, 'name': name(e.target!)}),
        );
      case 'NO_DEATH_ANNOUNCE':
        final target = uniqueLeader(kills[e.round]?.values ?? const []);
        if (target != null && protects[e.round] == target) {
          out.add(
            _fill(storyEvents[4], {'night': e.round, 'name': name(target)}),
          );
        }
      case 'ELIMINATE':
        voteDays.add(e.round);
        final count = events
            .where(
              (v) =>
                  v.type == 'VOTE' &&
                  v.round == e.round &&
                  v.target == e.target,
            )
            .length;
        out.add(
          _fill(storyEvents[1], {
            'day': e.round,
            'count': count,
            'name': name(e.target!),
            'role': roleLabel(game.roles[e.target!]!.name.toUpperCase()),
          }),
        );
        firstMafia(e.target!, e.round);
      case 'JAIL':
        voteDays.add(e.round);
        final count = events
            .where(
              (v) =>
                  v.type == 'PRISON_VOTE' &&
                  v.round == e.round &&
                  v.target == e.target &&
                  v.result == 'YES',
            )
            .length;
        out.add(
          _fill(storyEvents[1], {
            'day': e.round,
            'count': count,
            'name': name(e.target!),
            'role': roleLabel(game.roles[e.target!]!.name.toUpperCase()),
          }),
        );
        firstMafia(e.target!, e.round);
      case 'VOTE_TIE' || 'NO_VOTES' || 'NO_JAIL':
        voteDays.add(e.round);
    }
  }
  for (final s in game.members(Role.mafia)..sort()) {
    out.add(_fill(storyEvents[2], {'name': name(s), 'days': voteDays.length}));
  }
  return out;
}

/// The judge's end lines: only after a «مسكتكم» moment, and never after a
/// Mafia loss for three targetless nights.
List<EndLine> judgeEndLines(
  Match game,
  List<int> accused,
  String Function(int seat) name,
  bool Function(int seat) female,
  Random random,
) {
  if (accused.isEmpty) return const [];
  final reason = game.narrator.lastWhere((e) => e.type == 'GAME_END').note;
  if (reason == 'THREE_TARGETLESS_NIGHTS') return const [];
  T pick<T>(List<T> l) => l[random.nextInt(l.length)];
  String evidence(int seat, {required bool against}) {
    final facts = factsAbout(game.narrator, seat, name, against: against);
    return facts.isEmpty ? 'الكلام والأصوات' : facts.first.text;
  }

  final out = <EndLine>[];
  bool mafia(int s) => game.roles[s] == Role.mafia;
  for (final a in accused) {
    final line = pick(judgeLines[mafia(a) ? 'guilty' : 'innocent']!);
    out.add(EndLine('judge', line.text, [line.audio]));
    final template = judgeExplain[mafia(a) ? 2 : 0][female(a) ? 1 : 0];
    out.add(
      EndLine(
        'judge',
        _fill(template, {
          'name': name(a),
          'evidence': evidence(a, against: true),
        }),
      ),
    );
  }
  if (accused.every(mafia)) {
    final line = pick(judgeLines['guilty_all']!);
    out.add(EndLine('judge', line.text, [line.audio]));
  }
  for (final m in game.members(Role.mafia)..sort()) {
    if (accused.contains(m)) continue;
    out.add(
      EndLine(
        'judge',
        _fill(judgeExplain[1][female(m) ? 1 : 0], {
          'name': name(m),
          'evidence': evidence(m, against: false),
        }),
      ),
    );
  }
  final last = pick(judgeLines[accused.every(mafia) ? 'right' : 'wrong']!);
  out.add(EndLine('judge', last.text, [last.audio]));
  return out;
}
