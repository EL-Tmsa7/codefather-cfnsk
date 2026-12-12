import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../audio/sound.dart';
import '../one_phone/setup_screen.dart';
import '../theme.dart';
import '../ui/kit.dart';
import 'experiments.dart';
import 'online_screens.dart';
import 'settings.dart';

/// C01 home: the gate at night, the judge's mask, the name in English
/// (the only English word kept), and the four ways in. The narrator
/// speaks when the app opens; a special line only the very first time
/// (DECISIONS "Narrator voice moments").
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static var _welcomed = false;

  @override
  void initState() {
    super.initState();
    Sound.instance.background(
      Sound.village,
      volume: Sound.volumeOf(Sound.village),
    );
    if (!_welcomed) {
      _welcomed = true;
      _welcome();
    }
  }

  Future<void> _welcome() async {
    final first = await Sound.instance.firstOpening();
    final lines = narratorLines[first ? 'app_first' : 'app_open']!;
    final line = lines[Random().nextInt(lines.length)];
    Sound.instance.say([line.audio]);
  }

  void _go(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Backdrop(
      image: Art.gate,
      dim: .35,
      alignment: Alignment.topCenter,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'الإعدادات',
                    onPressed: () => _go(const SettingsScreen()),
                    icon: const Icon(
                      Icons.settings,
                      color: CfColors.softGold,
                      size: 28,
                    ),
                  ),
                  const Spacer(),
                  const MuteButton(),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          children: [
                            Image.asset(
                              Art.logo,
                              height: min(220, box.maxHeight * .3),
                            ),
                            // One line on every phone width (on Ahmed's
                            // phone the R fell to a second line).
                            const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'CODEFATHER',
                                maxLines: 1,
                                softWrap: false,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontFamily: CfFonts.latin,
                                  fontSize: 44,
                                  fontWeight: FontWeight.w700,
                                  color: CfColors.text,
                                  letterSpacing: 1.5,
                                  shadows: [
                                    Shadow(blurRadius: 12, color: Colors.black),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 24, bottom: 16),
                          child: Column(
                            children: [
                              const RejoinButton(),
                              CfButton(
                                'اعمل روم',
                                () => _go(const CreateRoomScreen()),
                              ),
                              CfButton(
                                'ادخل روم',
                                () => _go(const JoinRoomScreen()),
                                outlined: true,
                              ),
                              CfButton(
                                'العب على موبايل واحد',
                                () => _go(const SetupScreen()),
                                outlined: true,
                              ),
                              CfButton(
                                'التجارب',
                                () => _go(const ExperimentsScreen()),
                                outlined: true,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
