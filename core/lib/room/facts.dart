/// Ready-made reasons (FU-04): short true sentences built from the public
/// log about one player. An accusation picks a reason against the accused;
/// the accused replies with a reason in his favour. Reasons are words for
/// the players only; the judge and the bots never read them.
///
/// Every sentence is gender-neutral (characters can be women): it uses the
/// character's name and the narrator's "the card said ..." form instead of
/// pronouns or verbs that change with gender.
library;

import '../event_labels.dart' show roleLabel;
import '../judge.dart' show Event;

class Fact {
  /// True when the fact makes [about] look suspicious.
  final bool against;
  final int about;
  final String text;

  /// Sequence of the newest event behind the fact (newest reasons first).
  final int seq;
  const Fact(this.about, this.text, this.seq, {required this.against});
}

/// Facts about [seat] from public events, newest first, at most [limit].
/// [name] turns a seat into the character name shown in the match.
List<Fact> factsAbout(
  Iterable<Event> events,
  int seat,
  String Function(int seat) name, {
  required bool against,
  int limit = 4,
}) {
  final public = events.where((e) => e.visibility == 'ALL').toList();
  final revealed = <int, String>{}; // seat -> role, once public
  final revealSeq = <int, int>{};
  final nightVictims = <int>{};
  final hintByRound = <int, int>{};
  final hintPct = <int, String>{};
  for (final e in public) {
    if (e.type == 'ROLE_REVEAL' && e.target != null) {
      revealed[e.target!] = e.result ?? '';
      revealSeq[e.target!] = e.seq;
    }
    if (e.type == 'DEATH_ANNOUNCE' && e.target != null) {
      nightVictims.add(e.target!);
    }
    if (e.type == 'ASK_CODEFATHER' && e.target != null) {
      hintByRound[e.round] = e.target!;
      hintPct[e.round] = e.result ?? '';
    }
  }
  final x = name(seat);
  final found = <Fact>[];
  final seen = <String>{};
  void add(String text, int seq) {
    if (seen.add(text)) found.add(Fact(seat, text, seq, against: against));
  }

  bool isMafia(int s) => revealed[s] == 'MAFIA';
  bool isInnocent(int s) => revealed.containsKey(s) && revealed[s] != 'MAFIA';
  int later(int a, int s) =>
      revealSeq[s] == null || revealSeq[s]! < a ? a : revealSeq[s]!;

  final detectiveClaimants = <int>{
    for (final e in public)
      if ((e.type == 'CLAIM_ROLE' && e.claimedRole == 'DETECTIVE') ||
          e.type == 'CLAIM_CHECK')
        if (e.actor != null) e.actor!,
  };

  for (final e in public) {
    final actor = e.actor, target = e.target;
    switch (e.type) {
      case 'VOTE' when actor == seat:
        if (target == null) {
          if (against) add('امتناع $x عن التصويت يوم ${e.round}', e.seq);
        } else if (against && isInnocent(target)) {
          add(
            'صوت $x راح ضد ${name(target)}، والورقة طلعت ${roleLabel(revealed[target])}',
            later(e.seq, target),
          );
        } else if (!against && isMafia(target)) {
          add(
            'صوت $x راح ضد ${name(target)}، والورقة طلعت مافيا',
            later(e.seq, target),
          );
        }
        final hint = hintByRound[e.round];
        if (hint != null && hint != seat) {
          if (against && target != hint) {
            add('صوت $x راح عكس إشارة القاضي يوم ${e.round}', e.seq);
          } else if (!against && target == hint) {
            add('صوت $x راح مع إشارة القاضي يوم ${e.round}', e.seq);
          }
        }
      case 'CLAIM_CHECK' when target == seat && actor != null:
        if (against && e.result == 'MAFIA') {
          add('ادعاء كشف من ${name(actor)}: $x مافيا', e.seq);
        } else if (!against && e.result == 'NOT_MAFIA') {
          add('ادعاء كشف من ${name(actor)}: $x مش مافيا', e.seq);
        }
      case 'CLAIM_CHECK' when actor == seat && target != null:
        if (e.result == 'MAFIA' && !against && isMafia(target)) {
          add(
            'ادعاء كشف من $x: ${name(target)} مافيا، والورقة طلعت مافيا فعلًا',
            later(e.seq, target),
          );
        } else if (e.result == 'MAFIA' && against && isInnocent(target)) {
          add(
            'ادعاء كشف من $x: ${name(target)} مافيا، والورقة طلعت ${roleLabel(revealed[target])}',
            later(e.seq, target),
          );
        }
      case 'ACCUSE' when actor == seat && target != null:
        if (against && nightVictims.contains(target)) {
          add(
            'شك $x في ${name(target)}، والورقة طلعت ${roleLabel(revealed[target])}',
            later(e.seq, target),
          );
        } else if (!against && isMafia(target)) {
          add(
            'شك $x في ${name(target)}، والورقة طلعت مافيا',
            later(e.seq, target),
          );
        }
      case 'TRUST' when actor == seat && target != null:
        if (against && isMafia(target)) {
          add(
            'ثقة $x في ${name(target)}، والورقة طلعت مافيا',
            later(e.seq, target),
          );
        }
      case 'TRUST' when target == seat && actor != null:
        if (!against) add('ثقة ${name(actor)} في $x', e.seq);
      case 'ASK_CODEFATHER' when target == seat:
        if (against) {
          final pct = hintPct[e.round] ?? '';
          add(
            pct.isEmpty
                ? 'القاضي شاور على $x يوم ${e.round}'
                : 'القاضي شاور على $x يوم ${e.round} ($pct)',
            e.seq,
          );
        }
      default:
        break;
    }
  }
  if (against &&
      detectiveClaimants.contains(seat) &&
      detectiveClaimants.length > 1) {
    final others = detectiveClaimants.where((s) => s != seat).map(name);
    final lastSeq = public
        .where(
          (e) =>
              e.actor != null &&
              detectiveClaimants.contains(e.actor) &&
              (e.type == 'CLAIM_CHECK' || e.type == 'CLAIM_ROLE'),
        )
        .map((e) => e.seq)
        .fold(0, (a, b) => a > b ? a : b);
    add(
      'ادعاء دور المحقق من $x ومن ${others.join(' و')} في نفس الوقت',
      lastSeq,
    );
  }
  found.sort((a, b) => b.seq.compareTo(a.seq));
  return found.take(limit).toList();
}
