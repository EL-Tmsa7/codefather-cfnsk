import 'dart:async';
import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../audio/sound.dart';
import '../theme.dart';
import '../ui/fx.dart';
import '../ui/kit.dart';
import 'widgets.dart';

/// The scenes of G3, built in code on our own art (role flip, knife,
/// shield, blood, the gate, «مسكتكم»). Ready-made animations are added
/// file by file after Ahmed's OK (DECISIONS "Goal G3 questions").

/// The role card turns over once when it opens (د-2, A05).
class RoleFlipCard extends StatefulWidget {
  final Role role;
  const RoleFlipCard(this.role, {super.key});

  @override
  State<RoleFlipCard> createState() => _RoleFlipCardState();
}

class _RoleFlipCardState extends State<RoleFlipCard>
    with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 350), () {
      if (mounted) c.forward();
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (_, _) {
      final t = Curves.easeInOutBack.transform(c.value).clamp(0.0, 1.0);
      final angle = t * pi;
      final front = angle > pi / 2;
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0012)
          ..rotateY(angle),
        child: front
            ? Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()..rotateY(pi),
                child: _front(),
              )
            : _back(),
      );
    },
  );

  Widget _frame(Widget child, Color edge) => Container(
    height: 280,
    width: double.infinity,
    decoration: BoxDecoration(
      color: const Color(0xe6140e0e),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: edge, width: 2),
      boxShadow: [
        BoxShadow(color: edge.withValues(alpha: .35), blurRadius: 18),
      ],
    ),
    child: child,
  );

  Widget _back() =>
      _frame(Center(child: Image.asset(Art.logo, height: 170)), CfColors.gold);

  Widget _front() {
    final r = widget.role;
    return _frame(
      Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(roleEmoji(r), style: const TextStyle(fontSize: 64)),
            Text(roleName(r), style: titleStyle(size: 52, color: roleColor(r))),
            const SizedBox(height: 6),
            Text(
              roleHelp(r),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, height: 1.5),
            ),
          ],
        ),
      ),
      r == Role.mafia ? CfColors.red : CfColors.gold,
    );
  }
}

/// A knife flies from under the screen to the chosen chair (night, Mafia
/// only, seen only by the player holding the phone: no sound, د-3).
class KnifeFlight extends StatelessWidget {
  final int seat;
  const KnifeFlight(this.seat, {super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey('knife$seat'),
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 650),
    curve: Curves.easeOutCubic,
    builder: (_, t, child) => Transform.translate(
      offset: Offset(0, (1 - t) * 420),
      child: Transform.rotate(
        angle: (1 - t) * 6 * pi - pi / 4,
        child: Opacity(opacity: t.clamp(0, 1), child: child),
      ),
    ),
    child: const Text('🔪', style: TextStyle(fontSize: 34)),
  );
}

/// A shield grows on the chair the Doctor chose (د-3).
class ShieldPop extends StatelessWidget {
  final int seat;
  const ShieldPop(this.seat, {super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey('shield$seat'),
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 550),
    curve: Curves.elasticOut,
    builder: (_, t, child) => Transform.scale(scale: t, child: child),
    child: Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.lightBlueAccent.withValues(alpha: .6),
            blurRadius: 22,
          ),
        ],
      ),
      child: const Text('🛡️', style: TextStyle(fontSize: 40)),
    ),
  );
}

/// The Detective's magnifier on the checked chair.
class LensPop extends StatelessWidget {
  final int seat;
  const LensPop(this.seat, {super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey('lens$seat'),
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 500),
    curve: Curves.easeOutBack,
    builder: (_, t, child) => Transform.scale(scale: t, child: child),
    child: const Text('🔍', style: TextStyle(fontSize: 36)),
  );
}

/// Blood on the victim's chair in the morning (د-3, V01); the knife sound
/// and the vibration go with it (د-13).
class BloodSplash extends StatefulWidget {
  final int seat;
  const BloodSplash(this.seat, {super.key});

  @override
  State<BloodSplash> createState() => _BloodSplashState();
}

class _BloodSplashState extends State<BloodSplash> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      Sound.instance.effect(Sound.instance.knife());
      Sound.instance.vibrate();
    });
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 1400),
    builder: (_, t, _) {
      final hit = ((t - .5) * 2).clamp(0.0, 1.0);
      return Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (hit > 0)
            const LottieFx(
              Fx.blood,
              width: 84,
              height: 84,
              until: .3,
              round: true,
              tint: Color(0xffa01018),
            ),
          if (t < .55)
            Transform.translate(
              offset: Offset(0, (1 - t / .55) * -260),
              child: const Text('🔪', style: TextStyle(fontSize: 30)),
            ),
        ],
      );
    },
  );
}

/// The expelled or jailed player walks to the two-lantern gate, the doors
/// close, and the role is revealed with a look per role (A07, V01, C14).
class GateScene extends StatefulWidget {
  final List<Character> people;
  final List<Role> roles;
  final bool jailed;
  final VoidCallback onDone;
  const GateScene({
    super.key,
    required this.people,
    required this.roles,
    required this.jailed,
    required this.onDone,
  });

  @override
  State<GateScene> createState() => _GateSceneState();
}

class _GateSceneState extends State<GateScene>
    with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );
  var gateSounded = false;

  @override
  void initState() {
    super.initState();
    c.addListener(() {
      if (!gateSounded && c.value > .42) {
        gateSounded = true;
        Sound.instance.effect(Sound.gate);
      }
    });
    c.forward();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: c.isCompleted ? null : () => c.value = 1,
    child: Scaffold(
      body: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final v = c.value;
          final walk = Curves.easeIn.transform((v / .42).clamp(0.0, 1.0));
          final doors = Curves.easeOutCubic.transform(
            ((v - .3) / .15).clamp(0.0, 1.0),
          );
          final reveal = Curves.easeOutBack.transform(
            ((v - .55) / .2).clamp(0.0, 1.0),
          );
          final shake = v > .42 && v < .5 ? sin(v * 400) * 4 : 0.0;
          return Transform.translate(
            offset: Offset(shake, 0),
            child: Backdrop(
              image: Art.gate,
              dim: .25 + .3 * reveal,
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth, h = box.maxHeight;
                  return Stack(
                    children: [
                      // Warm light of the open doorway, closing.
                      Positioned(
                        left: w / 2 - w * .17 * (1 - doors),
                        width: w * .34 * (1 - doors),
                        top: h * .34,
                        height: h * .3,
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: RadialGradient(
                              colors: [Color(0xffffd28a), Color(0x00ffa040)],
                            ),
                          ),
                        ),
                      ),
                      // The people walking to the door, getting smaller.
                      if (walk < 1)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: h * (.72 - .26 * walk),
                          child: Opacity(
                            opacity: 1 - walk * .8,
                            child: Transform.scale(
                              scale: 1 - .65 * walk,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (final p in widget.people)
                                    Image.asset(p.portrait, height: 130),
                                ],
                              ),
                            ),
                          ),
                        ),
                      // Dust rises when the doors slam.
                      if (doors >= 1)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: h * .45,
                          height: h * .3,
                          child: const LottieFx(
                            Fx.gateDust,
                            tint: Color(0xffc8a27a),
                            opacity: .85,
                            fit: BoxFit.cover,
                          ),
                        ),
                      if (reveal > 0)
                        Positioned.fill(
                          child: Center(
                            child: Transform.scale(
                              scale: reveal,
                              child: _reveal(),
                            ),
                          ),
                        ),
                      Positioned(
                        bottom: 24,
                        left: 24,
                        right: 24,
                        child: SafeArea(
                          child: c.isCompleted
                              ? CfButton('كمّل', widget.onDone)
                              : const Text(
                                  'دوس عشان تسرّع',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: CfColors.muted),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _reveal() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          leftVerb(widget.people, jailed: widget.jailed),
          style: titleStyle(size: 44, color: CfColors.brightRed),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < widget.people.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: _RoleStamp(widget.people[i], widget.roles[i]),
          ),
      ],
    ),
  );
}

/// The revealed role, with a different look for each role (V01).
class _RoleStamp extends StatelessWidget {
  final Character who;
  final Role role;
  const _RoleStamp(this.who, this.role);

  @override
  Widget build(BuildContext context) {
    final was = wasRole(role, who.female);
    final line = switch (role) {
      Role.mafia => '$was!',
      Role.doctor => '$was… القرية خسرت حمايتها',
      Role.detective => '$was… القرية خسرت عينها',
      Role.citizen => '$was ${who.female ? 'بريئة' : 'بريء'}',
    };
    final color = roleColor(role);
    return Panel(
      border: color,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(who.portrait, height: 64),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  who.name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${roleEmoji(role)} ${roleName(role)}',
                  style: titleStyle(size: 26, color: color),
                ),
                Text(
                  line,
                  style: const TextStyle(color: CfColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// «مسكتكم»: the title lands and the judge rises from his chair (V04,
/// V05). The sting and the vibration play once when it opens (د-13).
class GotchaHeader extends StatefulWidget {
  const GotchaHeader({super.key});

  @override
  State<GotchaHeader> createState() => _GotchaHeaderState();
}

class _GotchaHeaderState extends State<GotchaHeader>
    with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    Sound.instance.effect(Sound.gotcha);
    Sound.instance.vibrate();
    c.forward();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (_, _) {
      final title = Curves.elasticOut.transform((c.value / .6).clamp(0.0, 1.0));
      final rise = Curves.easeOutCubic.transform(
        ((c.value - .15) / .85).clamp(0.0, 1.0),
      );
      return Column(
        children: [
          Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              const Positioned(
                width: 320,
                height: 240,
                child: LottieFx(Fx.redSparks),
              ),
              Transform.scale(
                scale: .4 + .6 * title,
                child: Text(
                  'مسكتكم',
                  style: titleStyle(size: 64, color: CfColors.brightRed)
                      .copyWith(
                        shadows: const [
                          Shadow(blurRadius: 18, color: Color(0xaaff0000)),
                          Shadow(blurRadius: 4, color: Colors.black),
                        ],
                      ),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 270,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Opacity(opacity: rise, child: const LightRays(size: 360)),
                Positioned(
                  left: -40,
                  right: -40,
                  bottom: -20,
                  height: 200,
                  child: Opacity(
                    opacity: rise,
                    child: const LottieFx(
                      Fx.fog,
                      repeat: true,
                      tint: Color(0xff8a2a2a),
                      opacity: .7,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                Transform.translate(
                  offset: Offset(0, (1 - rise) * 80),
                  child: Opacity(
                    opacity: rise,
                    child: Image.asset(Art.judgeAnnounce, height: 250),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// A narrator (or judge) moment on its own screen: his picture, his words
/// written big while he speaks, and the button only when he has finished
/// (Ahmed, 12 December: «التطبيق يستنى الراوي»).
class NarratorMoment extends StatelessWidget {
  final String background;
  final String? title;
  final List<String> lines;
  final String button;
  final VoidCallback? onPressed;
  final bool waiting;
  const NarratorMoment({
    super.key,
    required this.background,
    required this.lines,
    required this.button,
    required this.onPressed,
    required this.waiting,
    this.title,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Backdrop(
      image: background,
      dim: .55,
      child: SafeArea(
        child: Column(
          children: [
            const Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(padding: EdgeInsets.all(8), child: MuteButton()),
            ),
            if (title != null) Text(title!, style: titleStyle(size: 40)),
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const LightRays(size: 340, color: Color(0xffffb060)),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOut,
                    builder: (_, t, child) => Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(0, (1 - t) * 30),
                        child: child,
                      ),
                    ),
                    child: Image.asset(Art.narrator, height: 260),
                  ),
                ],
              ),
            ),
            Panel(
              margin: const EdgeInsets.symmetric(horizontal: 18),
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PanelTitle('الراوي'),
                  for (final l in lines)
                    Text(l, style: const TextStyle(fontSize: 20, height: 1.55)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: Column(
                children: [
                  SizedBox(
                    height: 22,
                    child: waiting
                        ? const Text(
                            'الراوي بيتكلم…',
                            style: TextStyle(color: CfColors.muted),
                          )
                        : null,
                  ),
                  CfButton(button, waiting ? null : onPressed),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A short pause between two phases that moves on by itself: the night
/// passing, the votes being counted.
class Interlude extends StatefulWidget {
  final Duration duration;
  final VoidCallback onDone;
  final Widget child;
  const Interlude({
    super.key,
    required this.duration,
    required this.onDone,
    required this.child,
  });

  @override
  State<Interlude> createState() => _InterludeState();
}

class _InterludeState extends State<Interlude> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer(widget.duration, widget.onDone);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
