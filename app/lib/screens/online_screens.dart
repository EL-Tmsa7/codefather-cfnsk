import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../one_phone/setup_screen.dart';
import '../one_phone/village_board.dart';
import '../theme.dart';
import '../ui/kit.dart';

/// The look of the online-room screens (C02 create room, C03 lobby, C04
/// join, C06 consent, C19 spectator, C20 connection lost). Ahmed asked for
/// all screens now (DECISIONS "Goal G3 questions"); they work for real in
/// Goal G4, so each one says plainly that online play is not ready.

const _notYet = 'اللعب الأونلاين لسه بيتعمل في المرحلة الجاية.';

class _NotYetBanner extends StatelessWidget {
  const _NotYetBanner();

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xcc3a2a10),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: CfColors.gold),
    ),
    child: const Text(
      'شكل بس: $_notYet',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, color: CfColors.softGold),
    ),
  );
}

/// C02: the host's real name and character, and the room settings.
class CreateRoomScreen extends StatefulWidget {
  const CreateRoomScreen({super.key});

  @override
  State<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends State<CreateRoomScreen> {
  final name = TextEditingController();
  int? character;
  var judgeOn = true;
  var judge = JudgeId.codefather;
  var story = StorySetting.short;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CfPage(
    title: 'اعمل روم',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _NotYetBanner(),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PanelTitle('إنت'),
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'اسمك الحقيقي (بيظهر في الآخر)',
                ),
              ),
              const SizedBox(height: 10),
              CharacterButton(
                character: character,
                onPicked: (id) => setState(() => character = id),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        RoomSettingsPanel(
          judgeOn: judgeOn,
          judge: judge,
          story: story,
          onJudgeOn: (v) => setState(() => judgeOn = v),
          onJudge: (v) => setState(() => judge = v),
          onStory: (v) => setState(() => story = v),
        ),
        const SizedBox(height: 12),
        CfButton(
          'اعمل الروم',
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ConsentScreen(
                next: LobbyScreen(
                  host: true,
                  code: _code(),
                  me: name.text.trim().isEmpty ? 'إنت' : name.text.trim(),
                  character: character,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  static String _code() {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    final r = Random();
    return List.generate(6, (_) => letters[r.nextInt(letters.length)]).join();
  }
}

/// C04: real name and the six-letter code.
class JoinRoomScreen extends StatefulWidget {
  const JoinRoomScreen({super.key});

  @override
  State<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends State<JoinRoomScreen> {
  final name = TextEditingController();
  final code = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CfPage(
    title: 'ادخل روم',
    image: Art.gate,
    dim: .55,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _NotYetBanner(),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'اسمك الحقيقي'),
              ),
              const SizedBox(height: 16),
              const Text(
                'كود الروم',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17),
              ),
              const SizedBox(height: 8),
              _CodeBoxes(code),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: code,
          builder: (context, _) => CfButton(
            'ادخل',
            code.text.length < 6
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ConsentScreen(
                        next: LobbyScreen(
                          host: false,
                          code: code.text,
                          me: name.text.trim().isEmpty
                              ? 'إنت'
                              : name.text.trim(),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    ),
  );
}

/// Six letter boxes over one hidden text field.
class _CodeBoxes extends StatelessWidget {
  final TextEditingController code;
  const _CodeBoxes(this.code);

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: [
        ListenableBuilder(
          listenable: code,
          builder: (context, _) => Row(
            children: [
              for (var i = 0; i < 6; i++)
                Expanded(
                  child: Container(
                    height: 56,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: CfColors.card,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: i == code.text.length
                            ? CfColors.gold
                            : CfColors.edge,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      i < code.text.length ? code.text[i] : '',
                      style: const TextStyle(
                        fontFamily: CfFonts.latin,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              key: const ValueKey('roomCode'),
              controller: code,
              maxLength: 6,
              textCapitalization: TextCapitalization.characters,
              onChanged: (v) {
                final up = v.toUpperCase().replaceAll(RegExp('[^A-Z]'), '');
                if (up != v) {
                  code.value = TextEditingValue(
                    text: up,
                    selection: TextSelection.collapsed(offset: up.length),
                  );
                }
              },
            ),
          ),
        ),
      ],
    ),
  );
}

/// C06: before a real match, the player agrees to the recording (ط-1,
/// ط-3).
class ConsentScreen extends StatelessWidget {
  final Widget next;
  const ConsentScreen({super.key, required this.next});

  @override
  Widget build(BuildContext context) => CfPage(
    title: 'قبل ما نبدأ',
    child: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Image.asset(Art.narrator, height: 170),
        const Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PanelTitle('الماتش ده بيتسجل'),
              Text(
                '• الماتش بيتسجل عشان تجربة مشروع الجامعة.\n'
                '• اسمك الحقيقي بيتخزن مع الماتش.\n'
                '• التسجيل بيتمسح بعد مناقشة المشروع.\n'
                '• القاضي بيخمّن وممكن يغلط.',
                style: TextStyle(fontSize: 16, height: 1.8),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        CfButton(
          'موافق',
          () => Navigator.of(
            context,
          ).pushReplacement(MaterialPageRoute(builder: (_) => next)),
        ),
        CfButton('مش موافق', () => Navigator.of(context).pop(), outlined: true),
      ],
    ),
  );
}

/// C03: the big code, 15 seats, bots fill the free ones, only the host
/// starts.
class LobbyScreen extends StatelessWidget {
  final bool host;
  final String code;
  final String me;
  final int? character;
  const LobbyScreen({
    super.key,
    required this.host,
    required this.code,
    required this.me,
    this.character,
  });

  @override
  Widget build(BuildContext context) => CfPage(
    title: 'الروم',
    child: Column(
      children: [
        const _NotYetBanner(),
        Panel(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              const Text('كود الروم', style: TextStyle(fontSize: 16)),
              Text(
                code,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontFamily: CfFonts.latin,
                  fontSize: 52,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4,
                ),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text('1 / 15 لاعيبة', style: TextStyle(fontSize: 17)),
        ),
        Expanded(
          child: GridView.count(
            crossAxisCount: 3,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.45,
            children: [
              _LobbySeat(
                name: host ? '$me · المضيف' : me,
                portrait: character == null
                    ? null
                    : characterById(character!).portrait,
              ),
              for (var i = 1; i < 15; i++) const _LobbySeat(),
            ],
          ),
        ),
        const Text('البوتات بتكمّل الكراسي الفاضية'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: host
              ? CfButton(
                  'ابدأ الماتش',
                  () => ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text(_notYet))),
                )
              : const CfButton('مستني المضيف يبدأ…', null),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'المضيف بس هو اللي يبدأ',
            style: TextStyle(color: CfColors.muted),
          ),
        ),
      ],
    ),
  );
}

class _LobbySeat extends StatelessWidget {
  final String? name;
  final String? portrait;
  const _LobbySeat({this.name, this.portrait});

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: name == null ? const Color(0x660e0a0a) : const Color(0xcc1a1212),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: name == null ? const Color(0x33ffffff) : CfColors.edge,
      ),
    ),
    alignment: Alignment.center,
    child: name == null
        ? const Text(
            'فاضي',
            style: TextStyle(color: CfColors.muted, fontSize: 16),
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (portrait != null)
                Image.asset(portrait!, height: 42)
              else
                const Icon(Icons.person, size: 36),
              Text(name!, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
  );
}

/// C19: an expelled player or a late joiner sees public events only and
/// may send an emoji to everyone, aimed at nobody (د-6, د-11).
class SpectatorScreen extends StatefulWidget {
  const SpectatorScreen({super.key});

  @override
  State<SpectatorScreen> createState() => _SpectatorScreenState();
}

class _SpectatorScreenState extends State<SpectatorScreen> {
  // A sample village for the look; the online room supplies the real one.
  final match = RoomMatch(const [HumanPlayer('ضيف', 1)], seed: 7);
  final flying = <(int, String)>[];
  var next = 0;

  void react(String e) {
    final id = next++;
    setState(() => flying.add((id, e)));
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => flying.removeWhere((f) => f.$1 == id));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        VillageBoard(
          match,
          top: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'رجوع',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_forward),
                ),
                const SizedBox(width: 6),
                const Pill(child: Text('👁️ بتتفرج')),
                const Spacer(),
                const MuteButton(),
              ],
            ),
          ),
          bottom: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _NotYetBanner(),
                const Panel(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'إنت بتشوف الأحداث العامة بس. متقدرش تتكلم ولا تصوّت، بس تقدر تبعت إيموجي للكل.',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final e in const ['😂', '😱', '👏', '🔥', '🤔', '😢'])
                      InkWell(
                        borderRadius: BorderRadius.circular(24),
                        onTap: () => react(e),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: CfColors.card,
                            border: Border.all(color: CfColors.edge),
                          ),
                          child: Text(e, style: const TextStyle(fontSize: 26)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        for (final f in flying)
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(f.$1),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 1600),
                builder: (_, t, child) => Align(
                  alignment: Alignment(
                    ((f.$1 * 37) % 100) / 60 - .8,
                    .7 - 1.4 * t,
                  ),
                  child: Opacity(opacity: 1 - t, child: child),
                ),
                child: Text(f.$2, style: const TextStyle(fontSize: 42)),
              ),
            ),
          ),
      ],
    ),
  );
}

/// C20: the connection dropped (the seat waits, د-9), or everyone dropped
/// and the match is cancelled (ز-5).
class ConnectionLostScreen extends StatelessWidget {
  final bool cancelled;
  const ConnectionLostScreen({super.key, this.cancelled = false});

  @override
  Widget build(BuildContext context) => CfPage(
    image: Art.gate,
    dim: .6,
    child: Center(
      child: Panel(
        margin: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              cancelled ? Icons.cancel : Icons.wifi_off,
              size: 64,
              color: CfColors.brightRed,
            ),
            Text(
              cancelled ? 'الماتش اتلغى' : 'النت فصل',
              style: titleStyle(size: 40, color: CfColors.brightRed),
            ),
            const SizedBox(height: 6),
            Text(
              cancelled
                  ? 'كل اللاعيبة فصلوا، فالماتش اتلغى.'
                  : 'كرسيك مستنيك ومحدش بيلعب مكانك. بنحاول نرجّعك…',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            if (!cancelled) ...[
              const SizedBox(height: 14),
              const CircularProgressIndicator(color: CfColors.gold),
            ],
            const SizedBox(height: 14),
            CfButton(
              'ارجع للرئيسية',
              () => Navigator.of(context).popUntil((r) => r.isFirst),
              outlined: !cancelled,
            ),
          ],
        ),
      ),
    ),
  );
}
