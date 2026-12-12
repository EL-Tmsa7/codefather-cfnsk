import 'dart:async';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../ui/kit.dart';

/// Building blocks of the one-phone match (G2, restyled in G3 after
/// app_inputs/screens).

String roleName(Role r) => roleLabel(r.name.toUpperCase());

/// What each role does, written without gendered verbs.
String roleHelp(Role r) => switch (r) {
  Role.mafia => 'مهمتك بالليل: اختيار ضحية مع زمايلك. بالنهار: محدش لازم يعرف.',
  Role.doctor => 'مهمتك بالليل: حماية حد غيرك، ومش نفس الشخص ليلتين ورا بعض.',
  Role.detective =>
    'مهمتك بالليل: كشف على حد، والرد بييجي ليك لوحدك: مافيا ولا لأ.',
  Role.citizen => 'ملكش دور بالليل. سلاحك الكلام والصوت بالنهار.',
};

Color roleColor(Role r) => r == Role.mafia ? CfColors.brightRed : CfColors.gold;

/// "was the Doctor" with the verb and the noun matching the character:
/// characters can be women (as in the narrator lines).
String wasRole(Role r, bool female) {
  final noun = switch (r) {
    Role.mafia => 'من المافيا',
    Role.doctor => female ? 'الدكتورة' : 'الدكتور',
    Role.detective => female ? 'المحققة' : 'المحقق',
    Role.citizen => female ? 'مواطنة' : 'مواطن',
  };
  return '${female ? 'كانت' : 'كان'} $noun';
}

/// "was expelled" / "was jailed" for one or more characters.
String leftVerb(List<Character> who, {required bool jailed}) {
  final base = jailed ? 'اتسجن' : 'اتطرد';
  if (who.length > 1) return '$baseوا';
  return who.single.female ? '$baseت' : base;
}

/// A vote count in Arabic: صوت واحد، صوتين، 3 أصوات، 11 صوت.
String votesText(int n) => switch (n) {
  1 => 'صوت واحد',
  2 => 'صوتين',
  >= 3 && <= 10 => '$n أصوات',
  _ => '$n صوت',
};

/// The sign of each role on its card (the three role emojis are reserved,
/// د-2).
String roleEmoji(Role r) => switch (r) {
  Role.mafia => '🔪',
  Role.doctor => '🛡️',
  Role.detective => '🔍',
  Role.citizen => '🏠',
};

class Portrait extends StatelessWidget {
  final Character character;
  final double size;
  final bool dimmed;
  const Portrait(
    this.character, {
    super.key,
    this.size = 48,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: dimmed ? .35 : 1,
    child: ClipOval(
      child: Container(
        color: CfColors.surface,
        width: size,
        height: size,
        child: Image.asset(character.portrait, fit: BoxFit.cover),
      ),
    ),
  );
}

/// A tappable player in a grid (night choice, vote, picker).
class PlayerTile extends StatelessWidget {
  final MatchView match;
  final int seat;
  final bool selected, enabled;
  final String? badge;
  final VoidCallback? onTap;
  const PlayerTile(
    this.match,
    this.seat, {
    super.key,
    this.selected = false,
    this.enabled = true,
    this.badge,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final info = match.seats[seat]!;
    final alive = match.alive.contains(seat);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? CfColors.red : Colors.transparent,
            width: 2,
          ),
          color: selected ? CfColors.red.withValues(alpha: .15) : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Portrait(info.character, size: 52, dimmed: !alive || !enabled),
            const SizedBox(height: 4),
            Text(
              info.character.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: alive ? CfColors.text : CfColors.muted,
                decoration: alive ? null : TextDecoration.lineThrough,
              ),
            ),
            if (badge != null)
              Text(
                badge!,
                style: const TextStyle(fontSize: 11, color: CfColors.gold),
              ),
          ],
        ),
      ),
    );
  }
}

class PlayerGrid extends StatelessWidget {
  final MatchView match;
  final List<int> seats;
  final int? selected;
  final ValueChanged<int>? onTap;
  final String? Function(int seat)? badge;
  const PlayerGrid(
    this.match,
    this.seats, {
    super.key,
    this.selected,
    this.onTap,
    this.badge,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 4,
    runSpacing: 4,
    children: [
      for (final s in seats)
        SizedBox(
          width: 84,
          child: PlayerTile(
            match,
            s,
            selected: s == selected,
            badge: badge?.call(s),
            onTap: onTap == null ? null : () => onTap!(s),
          ),
        ),
    ],
  );
}

/// The small corner button: hold to see your role, release to hide it
/// (FU-03). Shown only during the player's own private turn.
class HoldToSeeRole extends StatefulWidget {
  final Role role;
  const HoldToSeeRole(this.role, {super.key});

  @override
  State<HoldToSeeRole> createState() => _HoldToSeeRoleState();
}

class _HoldToSeeRoleState extends State<HoldToSeeRole> {
  var showing = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTapDown: (_) => setState(() => showing = true),
    onTapUp: (_) => setState(() => showing = false),
    onTapCancel: () => setState(() => showing = false),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xd90e0a0a),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CfColors.red, width: 1.4),
      ),
      child: Text(
        showing
            ? '${roleEmoji(widget.role)} ${roleName(widget.role)}'
            : '👁️ دوسة مطوّلة: دورك',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: showing ? roleColor(widget.role) : CfColors.text,
        ),
      ),
    ),
  );
}

class TimeLeft extends StatelessWidget {
  final double seconds;
  const TimeLeft(this.seconds, {super.key});

  @override
  Widget build(BuildContext context) => Text(
    '⏳ ${seconds.ceil().clamp(0, 999)} ثانية',
    style: TextStyle(
      color: seconds <= 10 ? CfColors.red : CfColors.muted,
      fontSize: 14,
    ),
  );
}

class BigButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const BigButton(this.label, this.onPressed, {super.key});

  @override
  Widget build(BuildContext context) => CfButton(label, onPressed);
}

/// One line of the public feed.
class FeedLine extends StatelessWidget {
  final MatchView match;
  final FeedEntry entry;
  const FeedLine(this.match, this.entry, {super.key});

  @override
  Widget build(BuildContext context) {
    final e = entry;
    switch (e.kind) {
      case FeedKind.statement:
        final c = match.seats[e.speaker!]!.character;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Portrait(c, size: 32),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: CfColors.softGold,
                      ),
                    ),
                    Text(e.text),
                    if (e.catchphrase != null)
                      Text(
                        '«${e.catchphrase}»',
                        style: const TextStyle(
                          fontSize: 12,
                          color: CfColors.muted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      case FeedKind.narrator:
        return _box('الراوي', e.text, CfColors.softGold);
      case FeedKind.judge:
        return _box('القاضي', e.text, CfColors.red);
      case FeedKind.system:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            e.text,
            style: const TextStyle(fontSize: 13, color: CfColors.gold),
          ),
        );
    }
  }

  Widget _box(String who, String text, Color color) => Container(
    margin: const EdgeInsets.symmetric(vertical: 4),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xcc1a1212),
      borderRadius: BorderRadius.circular(10),
      border: BorderDirectional(start: BorderSide(color: color, width: 3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(who, style: TextStyle(fontSize: 12, color: color)),
        Text(text),
      ],
    ),
  );
}

/// Shows its children one after another (online votes are revealed one by
/// one after everyone has voted; Ahmed: «مخفي لحد الآخر»).
class OneByOne extends StatefulWidget {
  final List<Widget> children;
  final Duration every;
  const OneByOne({
    super.key,
    required this.children,
    this.every = const Duration(milliseconds: 700),
  });

  @override
  State<OneByOne> createState() => _OneByOneState();
}

class _OneByOneState extends State<OneByOne> {
  int shown = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(widget.every, (t) {
      if (shown >= widget.children.length) {
        t.cancel();
        return;
      }
      setState(() => shown++);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final c in widget.children.take(shown))
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 400),
          builder: (_, t, child) => Opacity(opacity: t, child: child),
          child: c,
        ),
    ],
  );
}
