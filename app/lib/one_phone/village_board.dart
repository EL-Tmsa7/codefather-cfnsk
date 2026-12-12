import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../ui/fx.dart';
import '../ui/kit.dart';
import 'widgets.dart';

/// The village seen from above with the players on its 15 chairs (screens
/// C08 night, C10 village, C13 vote). Night choices and votes are made by
/// tapping a player on his chair (DECISIONS "Night and vote by tapping
/// chairs"). The image is fitted to the width so no chair is cut; the
/// controls sit over the empty ground under the chairs.
class VillageBoard extends StatelessWidget {
  final MatchView match;
  final bool night;

  /// Seats that can be tapped now; the other living seats are dimmed.
  /// Null: nothing is being chosen, nobody is dimmed.
  final Set<int>? choices;
  final int? selected;
  final ValueChanged<int>? onTap;

  /// Names shown in red (a Mafia player's teammates, د-2).
  final Set<int> redNames;

  /// A small sign on a chair (the judge's pointing finger, a vote count).
  final Map<int, String> badges;

  /// The last speaker glows.
  final int? speaker;

  /// The last line said, shown in a bubble above (or under) the
  /// speaker's chair until the next one (Ahmed, 12 December).
  final FeedEntry? bubble;

  /// Players drawn as still alive: the night's victim during the night
  /// passing, so the death shows only in the morning (found 12 December).
  final Set<int> hiddenDeaths;

  /// Drawn on top of the selected chair (the knife, the shield).
  final Widget? selectedEffect;

  final Widget? top;
  final Widget? bottom;

  /// Fades from the other time of day: night falling, the village waking.
  final bool dayChange;

  const VillageBoard(
    this.match, {
    super.key,
    this.night = false,
    this.choices,
    this.selected,
    this.onTap,
    this.redNames = const {},
    this.badges = const {},
    this.speaker,
    this.bubble,
    this.hiddenDeaths = const {},
    this.selectedEffect,
    this.top,
    this.bottom,
    this.dayChange = false,
  });

  /// The bonfire in the middle of the village images.
  static const bonfire = Offset(457, 812);

  /// Chair centres in the 916 x 1717 village images, clockwise from the
  /// top, measured on the image. Seat 1 sits on the top chair.
  static const chairs = [
    Offset(455, 435),
    Offset(587, 465),
    Offset(718, 530),
    Offset(815, 668),
    Offset(833, 825),
    Offset(788, 980),
    Offset(678, 1100),
    Offset(540, 1160),
    Offset(375, 1160),
    Offset(235, 1100),
    Offset(128, 980),
    Offset(83, 825),
    Offset(100, 668),
    Offset(190, 530),
    Offset(322, 465),
  ];
  static const imageSize = Size(916, 1717);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final scale = min(w / imageSize.width, h / imageSize.height);
      final imgW = imageSize.width * scale;
      final imgH = imageSize.height * scale;
      final left = (w - imgW) / 2;
      final portrait = max(40.0, 116 * scale);
      final cell = portrait * 1.7;
      return Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: CfColors.black)),
          Positioned(
            left: left,
            top: 0,
            width: imgW,
            height: imgH,
            child: Image.asset(
              night ? Art.villageNight : Art.villageDay,
              fit: BoxFit.fill,
            ),
          ),
          if (dayChange)
            Positioned(
              left: left,
              top: 0,
              width: imgW,
              height: imgH,
              child: DayChange(
                fromImage: night ? Art.villageDay : Art.villageNight,
              ),
            ),
          // At night the bonfire lives: embers, breathing light, a flame.
          if (night) ...[
            Positioned(
              left: left + bonfire.dx * scale - 150 * scale,
              top: bonfire.dy * scale - 400 * scale,
              child: Embers(size: 300 * scale),
            ),
            // The ready-made flame is flat drawing: kept small, warm and
            // half transparent so the painted fire stays the main one.
            Positioned(
              left: left + bonfire.dx * scale - 40 * scale,
              top: bonfire.dy * scale - 95 * scale,
              child: LottieFx(
                Fx.flame,
                repeat: true,
                opacity: .45,
                tint: const Color(0xffffb347),
                width: 80 * scale,
                height: 80 * scale,
              ),
            ),
          ],
          // The ground under the image fades into black for the controls.
          Positioned(
            left: 0,
            right: 0,
            top: imgH * .72,
            bottom: 0,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x000e0a0a), Color(0xff0e0a0a)],
                  stops: [0, .45],
                ),
              ),
            ),
          ),
          // Keyed: a chair keeps its state when something above it in the
          // stack appears or goes (a tap in progress is not lost; found on
          // the host's phone online, 12 December).
          for (var s = 1; s <= 15; s++)
            Positioned(
              key: ValueKey('chair$s'),
              left: left + chairs[s - 1].dx * scale - cell / 2,
              top: chairs[s - 1].dy * scale - portrait * .95,
              width: cell,
              child: _Seat(board: this, seat: s, portrait: portrait),
            ),
          if (bubble?.speaker != null)
            _bubble(bubble!, left, scale, portrait, w, h),
          if (top != null)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(bottom: false, child: top!),
            ),
          if (bottom != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(top: false, child: bottom!),
            ),
        ],
      );
    },
  );
}

/// The speech bubble of [VillageBoard.bubble]: above the chair for the
/// lower chairs, under it for the top ones, kept inside the screen.
Widget _bubble(
  FeedEntry e,
  double left,
  double scale,
  double portrait,
  double w,
  double h,
) {
  final chair = VillageBoard.chairs[e.speaker! - 1];
  const width = 230.0;
  final cx = left + chair.dx * scale;
  final x = (cx - width / 2).clamp(8.0, max(8.0, w - width - 8)).toDouble();
  final top = chair.dy < 700;
  final card = TweenAnimationBuilder<double>(
    key: ValueKey(e),
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutBack,
    builder: (_, t, child) => Transform.scale(
      scale: .6 + .4 * t,
      alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
      child: Opacity(opacity: t.clamp(0, 1), child: child),
    ),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xf2fff4e0),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CfColors.gold, width: 1.5),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            e.text,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff2a1414),
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (e.catchphrase != null)
            Text(
              '«${e.catchphrase}»',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xff7a4a2a),
                fontSize: 12,
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    ),
  );
  return top
      ? Positioned(
          left: x,
          width: width,
          top: chair.dy * scale + portrait * .55,
          child: IgnorePointer(key: const ValueKey('bubble'), child: card),
        )
      : Positioned(
          left: x,
          width: width,
          bottom: h - (chair.dy * scale - portrait * .9),
          child: IgnorePointer(key: const ValueKey('bubble'), child: card),
        );
}

class _Seat extends StatelessWidget {
  final VillageBoard board;
  final int seat;
  final double portrait;
  const _Seat({
    required this.board,
    required this.seat,
    required this.portrait,
  });

  @override
  Widget build(BuildContext context) {
    final m = board.match;
    final info = m.seats[seat]!;
    final alive = m.alive.contains(seat) || board.hiddenDeaths.contains(seat);
    final canTap = board.choices?.contains(seat) ?? false;
    final dimmed = alive && board.choices != null && !canTap;
    final isSelected = board.selected == seat;
    final red = board.redNames.contains(seat);
    Widget face = Image.asset(
      info.character.portrait,
      width: portrait,
      height: portrait,
      fit: BoxFit.contain,
    );
    if (!alive) {
      face = Opacity(
        opacity: .5,
        child: ColorFiltered(colorFilter: greyscale, child: face),
      );
    } else if (dimmed) {
      face = Opacity(opacity: .55, child: face);
    }
    final ring = isSelected
        ? CfColors.brightRed
        : board.speaker == seat
        ? CfColors.softGold
        : null;
    Widget top = SizedBox(
      width: portrait * 1.18,
      height: portrait * 1.18,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (ring != null)
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ring, width: 3),
                color: ring.withValues(alpha: .12),
                boxShadow: [
                  BoxShadow(color: ring.withValues(alpha: .5), blurRadius: 12),
                ],
              ),
            ),
          face,
          if (!alive)
            Icon(
              Icons.close,
              color: CfColors.brightRed.withValues(alpha: .85),
              size: portrait * .7,
            ),
          if (board.badges[seat] != null)
            PositionedDirectional(
              top: -2,
              end: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: CfColors.black,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: CfColors.gold),
                ),
                child: Text(
                  board.badges[seat]!,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          if (isSelected && board.selectedEffect != null) board.selectedEffect!,
        ],
      ),
    );
    if (board.speaker == seat) top = Pulse(child: top);
    final chip = Container(
      margin: EdgeInsets.only(top: max(0, portrait * -.05)),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xe60e0a0a),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isSelected ? CfColors.brightRed : const Color(0x55ffffff),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            info.character.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.25,
              fontWeight: FontWeight.w700,
              color: !alive
                  ? CfColors.muted
                  : red
                  ? CfColors.brightRed
                  : CfColors.text,
              decoration: alive ? null : TextDecoration.lineThrough,
            ),
          ),
          // The role of the dead and the expelled is always revealed (V01).
          if (!alive)
            Text(
              roleName(m.roleOf(seat)),
              style: TextStyle(
                fontSize: 10,
                height: 1.2,
                color: roleColor(m.roleOf(seat)),
              ),
            ),
        ],
      ),
    );
    return Semantics(
      button: canTap,
      label: info.character.name,
      child: GestureDetector(
        key: ValueKey('seat$seat'),
        behavior: HitTestBehavior.opaque,
        onTap: canTap ? () => board.onTap?.call(seat) : null,
        child: Column(mainAxisSize: MainAxisSize.min, children: [top, chip]),
      ),
    );
  }
}
