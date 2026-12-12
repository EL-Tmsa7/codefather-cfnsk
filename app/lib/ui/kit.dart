import 'dart:math';

import 'package:flutter/material.dart';

import '../audio/sound.dart';
import '../theme.dart';

/// Shared building blocks of the G3 look (Stitch designs in
/// app_inputs/screens): an art background, dark panels, red buttons, the
/// sound button and the hourglass with the setting sun (FU-17).

class Art {
  static const gate = 'assets/images/gate.jpg';
  static const villageNight = 'assets/images/village_top.jpg';
  static const villageDay = 'assets/images/village_top_day.jpg';
  static const logo = 'assets/images/logo.png';
  static const judgeCalm = 'assets/images/codefather_calm.png';
  static const judgeAnswer = 'assets/images/codefather_answer.png';
  static const judgeAnnounce = 'assets/images/codefather_announce.png';
  static const narrator = 'assets/images/narrator_gatekeeper.png';
}

/// The pace of the match (Ahmed, 12 December: «التطبيق يستنى الراوي»).
/// Off in widget tests, which move time themselves.
class Pace {
  static bool enabled = true;

  /// How long a line needs on screen when it cannot be heard (sound off):
  /// about 13 letters a second, never under 2.5 seconds.
  static Duration toRead(String text) => Duration(
    milliseconds: (800 + text.length * 1000 / 13).round().clamp(2500, 15000),
  );
}

/// A full-screen art background, darkened by [dim].
class Backdrop extends StatelessWidget {
  final String image;
  final double dim;
  final Widget child;
  final Alignment alignment;
  const Backdrop({
    super.key,
    required this.image,
    required this.child,
    this.dim = .55,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: CfColors.black),
      Image.asset(image, fit: BoxFit.cover, alignment: alignment),
      ColoredBox(color: Colors.black.withValues(alpha: dim)),
      child,
    ],
  );
}

/// A page with an art background, the sound button and an optional back
/// arrow. Used by every screen outside the village board.
class CfPage extends StatelessWidget {
  final String image;
  final double dim;
  final Widget child;
  final String? title;
  final bool back;
  const CfPage({
    super.key,
    required this.child,
    this.image = Art.villageNight,
    this.dim = .6,
    this.title,
    this.back = true,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Backdrop(
      image: image,
      dim: dim,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  if (back && Navigator.of(context).canPop())
                    IconButton(
                      tooltip: 'رجوع',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_forward, size: 26),
                    )
                  else
                    const SizedBox(width: 48),
                  Expanded(
                    child: title == null
                        ? const SizedBox()
                        : Text(
                            title!,
                            textAlign: TextAlign.center,
                            style: titleStyle(size: 30),
                          ),
                  ),
                  const MuteButton(),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

/// The one sound button: mutes or unmutes everything, remembered.
class MuteButton extends StatelessWidget {
  const MuteButton({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Sound.instance,
    builder: (context, _) {
      final muted = Sound.instance.muted;
      return IconButton(
        key: const ValueKey('mute'),
        tooltip: muted ? 'شغّل الصوت' : 'اقفل الصوت',
        style: IconButton.styleFrom(
          backgroundColor: const Color(0x990e0a0a),
          side: const BorderSide(color: CfColors.edge),
        ),
        onPressed: () => Sound.instance.setMuted(!muted),
        icon: Icon(
          muted ? Icons.volume_off : Icons.volume_up,
          color: muted ? CfColors.muted : CfColors.softGold,
          size: 22,
        ),
      );
    },
  );
}

/// A dark translucent card with a thin warm edge.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? border;
  final Color color;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.border,
    this.color = CfColors.panel,
  });

  @override
  // A Material (not a coloured box) so switches and list tiles inside
  // still show their ink.
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border ?? CfColors.edge, width: 1.2),
      ),
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// A small section title inside a panel.
class PanelTitle extends StatelessWidget {
  final String text;
  final Color color;
  const PanelTitle(this.text, {super.key, this.color = CfColors.softGold});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: CfFonts.title,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}

/// Full-width red button; [outlined] gives the dark one with a red edge.
class CfButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool outlined;
  final double height;
  final IconData? icon;
  const CfButton(
    this.label,
    this.onPressed, {
    super.key,
    this.outlined = false,
    this.height = 52,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final text = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
        Flexible(
          child: Text(label, overflow: TextOverflow.ellipsis, maxLines: 1),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: outlined
            ? OutlinedButton(onPressed: onPressed, child: text)
            : FilledButton(onPressed: onPressed, child: text),
      ),
    );
  }
}

/// A pill at the top of the village (day label, title).
class Pill extends StatelessWidget {
  final Widget child;
  const Pill({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xd90e0a0a),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0x33ffffff)),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
      child: child,
    ),
  );
}

/// The hourglass with a sun that sets as the time runs out (د-7, FU-17).
class SunTimer extends StatelessWidget {
  final double left, total;
  const SunTimer({super.key, required this.left, required this.total});

  @override
  Widget build(BuildContext context) {
    final secs = left.ceil().clamp(0, 5999);
    final mm = (secs ~/ 60).toString().padLeft(2, '0');
    final ss = (secs % 60).toString().padLeft(2, '0');
    final low = secs <= 10;
    return Pill(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 30,
            height: 26,
            child: CustomPaint(
              painter: _SunsetPainter(
                total <= 0 ? 0 : (1 - left / total).clamp(0.0, 1.0),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$mm:$ss',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              color: low ? CfColors.brightRed : CfColors.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 4),
          const Text('⏳'),
        ],
      ),
    );
  }
}

class _SunsetPainter extends CustomPainter {
  final double t; // 0 = noon, 1 = sunset
  _SunsetPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final horizon = size.height * .78;
    final sky = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(const Color(0xff3d6e9e), const Color(0xff3a1530), t)!,
          Color.lerp(const Color(0xffe8c47a), const Color(0xffd9541e), t)!,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, horizon));
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, horizon),
      const Radius.circular(4),
    );
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, horizon), sky);
    final y = size.height * .2 + t * (horizon - size.height * .2 + 6);
    final x = size.width * (.3 + .4 * t);
    canvas.drawCircle(
      Offset(x, y),
      size.height * .2,
      Paint()
        ..color = Color.lerp(
          const Color(0xffffe08a),
          const Color(0xffff6a2a),
          t,
        )!,
    );
    canvas.restore();
    canvas.drawLine(
      Offset(0, horizon),
      Offset(size.width, horizon),
      Paint()
        ..color = CfColors.softGold
        ..strokeWidth = 1.5,
    );
    // Little hills under the horizon.
    final hills = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, horizon + 2)
      ..quadraticBezierTo(
        size.width * .3,
        horizon - 2,
        size.width * .55,
        horizon + 2,
      )
      ..quadraticBezierTo(size.width * .8, horizon + 5, size.width, horizon + 1)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(hills, Paint()..color = const Color(0xff3a2418));
  }

  @override
  bool shouldRepaint(_SunsetPainter old) => old.t != t;
}

/// Grey-scale filter for the dead and the expelled.
const greyscale = ColorFilter.matrix([
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
]);

/// A gentle repeating glow (for the speaker and the selected chair).
class Pulse extends StatefulWidget {
  /// Off in widget tests, where a never-ending animation would keep
  /// `pumpAndSettle` waiting.
  static bool loops = true;

  final Widget child;
  final bool on;
  const Pulse({super.key, required this.child, this.on = true});

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.on && Pulse.loops) c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(Pulse old) {
    super.didUpdateWidget(old);
    if (widget.on && Pulse.loops && !c.isAnimating) c.repeat(reverse: true);
    if (!widget.on && c.isAnimating) c.stop();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (_, child) => Transform.scale(
      scale: widget.on ? 1 + .06 * sin(c.value * pi) : 1,
      child: child,
    ),
    child: widget.child,
  );
}
