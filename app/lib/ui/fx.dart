import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import 'kit.dart';

/// The effects Ahmed chose for a high-level look (DECISIONS "More effects
/// for a high-level look", 11 December): six ready-made Lottie files
/// (assets/lottie, licenses in assets/LICENSES.md) and effects drawn in code
/// on our own art (embers, flickering light, light rays, night and day
/// falling). Never-ending effects stop in widget tests ([Pulse.loops]).

class Fx {
  static const gateDust = 'assets/lottie/gate_dust.json';
  static const fog = 'assets/lottie/gotcha_fog.json';
  static const blood = 'assets/lottie/blood_splatter.json';
  static const flame = 'assets/lottie/fire_flame.json';
  static const redSparks = 'assets/lottie/red_sparks.json';
  static const fireworks = 'assets/lottie/fireworks.json';
}

/// A ready-made animation, optionally tinted to the art's colours (the
/// grey smoke and fog become warm or dark red). [until] plays only the
/// start of a file once (the blood file is a full-screen wipe; its first
/// part is one splash), and [round] cuts it to a circle.
class LottieFx extends StatefulWidget {
  final String asset;
  final bool repeat;
  final Color? tint;
  final double opacity;
  final BoxFit fit;
  final double? width, height;
  final double until;
  final bool round;
  const LottieFx(
    this.asset, {
    super.key,
    this.repeat = false,
    this.tint,
    this.opacity = 1,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.until = 1,
    this.round = false,
  });

  @override
  State<LottieFx> createState() => _LottieFxState();
}

class _LottieFxState extends State<LottieFx>
    with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this);

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _loaded(LottieComposition comp) {
    c.duration = comp.duration * widget.until;
    if (widget.repeat && Pulse.loops) {
      c.repeat(max: widget.until);
    } else {
      c.animateTo(widget.until, duration: comp.duration * widget.until);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget w = Lottie.asset(
      widget.asset,
      controller: c,
      onLoaded: _loaded,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      // A broken file never breaks a screen.
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    if (widget.round) w = ClipOval(child: w);
    if (widget.tint != null) {
      w = ColorFiltered(
        colorFilter: ColorFilter.mode(widget.tint!, BlendMode.modulate),
        child: w,
      );
    }
    if (widget.opacity < 1) w = Opacity(opacity: widget.opacity, child: w);
    return IgnorePointer(child: w);
  }
}

/// Embers rising from the bonfire, with a warm light that breathes.
class Embers extends StatefulWidget {
  final double size;
  const Embers({super.key, required this.size});

  @override
  State<Embers> createState() => _EmbersState();
}

class _EmbersState extends State<Embers> with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  final seeds = List.generate(26, (i) => Random(i * 7919).nextDouble());

  @override
  void initState() {
    super.initState();
    if (Pulse.loops) {
      c.repeat();
    } else {
      c.value = .5;
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: c,
      builder: (_, _) => CustomPaint(
        size: Size(widget.size, widget.size * 1.6),
        painter: _EmberPainter(c.value, seeds),
      ),
    ),
  );
}

class _EmberPainter extends CustomPainter {
  final double t;
  final List<double> seeds;
  _EmberPainter(this.t, this.seeds);

  @override
  void paint(Canvas canvas, Size size) {
    final base = Offset(size.width / 2, size.height * .8);
    // The warm light on the ground, breathing.
    final flicker = .75 + .25 * sin(t * 2 * pi * 5) * sin(t * 2 * pi * 3.3);
    canvas.drawCircle(
      base,
      size.width * .55,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.fromRGBO(255, 150, 60, .32 * flicker),
            const Color(0x00ff8030),
          ],
        ).createShader(Rect.fromCircle(center: base, radius: size.width * .55)),
    );
    for (var i = 0; i < seeds.length; i++) {
      final s = seeds[i];
      final life = (t + s) % 1.0;
      final x =
          base.dx +
          (s - .5) * size.width * .35 +
          sin((life * 3 + s * 10) * pi) * size.width * .08;
      final y = base.dy - life * size.height * .85;
      final alpha = (1 - life) * (life < .1 ? life * 10 : 1);
      final r = 1.2 + 2.2 * (1 - life) * (.5 + s);
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..color = Color.lerp(
            const Color(0xffffe08a),
            const Color(0xffff4a10),
            life,
          )!.withValues(alpha: alpha.clamp(0.0, 1.0))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
      );
    }
  }

  @override
  bool shouldRepaint(_EmberPainter old) => old.t != t;
}

/// Golden rays turning slowly behind the judge.
class LightRays extends StatefulWidget {
  final double size;
  final Color color;
  const LightRays({
    super.key,
    required this.size,
    this.color = const Color(0xffffc966),
  });

  @override
  State<LightRays> createState() => _LightRaysState();
}

class _LightRaysState extends State<LightRays>
    with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  @override
  void initState() {
    super.initState();
    if (Pulse.loops) c.repeat();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RotationTransition(
      turns: c,
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _RaysPainter(widget.color),
      ),
    ),
  );
}

class _RaysPainter extends CustomPainter {
  final Color color;
  _RaysPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color.withValues(alpha: .55), color.withValues(alpha: 0)],
      ).createShader(rect);
    const n = 14;
    for (var i = 0; i < n; i++) {
      final a = i / n * 2 * pi;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + cos(a - .07) * r, c.dy + sin(a - .07) * r)
        ..lineTo(c.dx + cos(a + .07) * r, c.dy + sin(a + .07) * r)
        ..close();
      canvas.drawPath(path, paint);
    }
    canvas.drawCircle(
      c,
      r * .45,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: .35), color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: c, radius: r * .45)),
    );
  }

  @override
  bool shouldRepaint(_RaysPainter old) => old.color != color;
}

/// The other time of day fades away over the new one: night falls, or the
/// village wakes up slowly instead of the picture changing at once.
class DayChange extends StatelessWidget {
  final String fromImage;
  final Duration duration;
  const DayChange({
    super.key,
    required this.fromImage,
    this.duration = const Duration(milliseconds: 2600),
  });

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: duration,
      curve: Curves.easeInOut,
      builder: (_, t, child) =>
          t <= 0 ? const SizedBox.shrink() : Opacity(opacity: t, child: child),
      child: Image.asset(fromImage, fit: BoxFit.fill),
    ),
  );
}
