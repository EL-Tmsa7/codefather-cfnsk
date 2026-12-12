import 'dart:async';

import 'package:codefather_core/room.dart';
import 'package:codefather_online/codefather_online.dart';
import 'package:flutter/material.dart';

import '../one_phone/match_screen.dart';
import '../one_phone/setup_screen.dart';
import '../one_phone/village_board.dart';
import '../online/hub.dart';
import '../theme.dart';
import '../ui/kit.dart';

/// The online rooms (Goal G4): C02 create room, C04 join, C06 consent,
/// C03 lobby, the match on each phone, C19 spectator, C20 connection lost.
/// Room rules: PROJECT "Joining" and "Online match flow"; decisions in
/// DECISIONS "December 12 — Goal G4 questions".

/// The look of the spectator screen, reached from Settings; the real one
/// is the match itself on the phone of a spectator.
class _PreviewBanner extends StatelessWidget {
  const _PreviewBanner();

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
      'عرض للشكل بس: المتفرج الحقيقي بيشوف الماتش نفسه.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, color: CfColors.softGold),
    ),
  );
}

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Opens a room on this phone and goes to its lobby (or straight to the
/// match when it already started).
Future<void> _enter(
  BuildContext context,
  Future<(String id, String code)> Function(Cloud cloud) get, {
  int? character,
  bool replace = true,
}) async {
  final nav = Navigator.of(context);
  final cloud = await Hub.cloud();
  final (id, code) = await get(cloud);
  final room = OnlineRoom(cloud, id);
  await room.open();
  if (character != null && room.status == 'lobby') {
    try {
      await room.pick(character);
    } catch (_) {
      // Taken meanwhile: the lobby asks again.
    }
  }
  // A closed room is not offered again on the home screen.
  final over = room.status == 'cancelled' || room.status == 'ended';
  await Hub.rememberRoom(over ? null : code);
  final page = MaterialPageRoute<void>(
    builder: (_) => LobbyScreen(room: room, code: code),
  );
  if (replace) {
    nav.pushReplacement(page);
  } else {
    nav.push(page);
  }
}

/// Home: back to the last room after a drop or after closing the app (the
/// seat waits, د-9); hidden when there is none.
class RejoinButton extends StatefulWidget {
  const RejoinButton({super.key});

  @override
  State<RejoinButton> createState() => _RejoinButtonState();
}

class _RejoinButtonState extends State<RejoinButton> {
  bool busy = false;
  String? get code => Hub.lastRoomCode.value;

  @override
  void initState() {
    super.initState();
    Hub.lastRoom();
  }

  Future<void> rejoin() async {
    setState(() => busy = true);
    try {
      await _enter(context, (cloud) async {
        // Already a member: the name is not used again.
        return (await cloud.joinRoom(code!, 'لاعب'), code!);
      }, replace: false);
    } catch (e) {
      await Hub.rememberRoom(null);
      if (mounted) _say(context, arabicError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: Hub.lastRoomCode,
    builder: (context, code, _) => code == null
        ? const SizedBox.shrink()
        : CfButton(busy ? 'بيرجع…' : 'ارجع للروم $code', busy ? null : rejoin),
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
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PanelTitle('إنت'),
              TextField(
                key: const ValueKey('hostName'),
                controller: name,
                maxLength: 30,
                decoration: const InputDecoration(
                  labelText: 'اسمك الحقيقي (بيظهر في الآخر)',
                ),
                onChanged: (_) => setState(() {}),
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
          name.text.trim().isEmpty || character == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ConsentScreen(
                      onAgree: (ctx) => _enter(
                        ctx,
                        (cloud) => cloud.createRoom(name.text.trim(), {
                          'judgeOn': judgeOn,
                          'judge': judge.name,
                          'story': story.name,
                        }),
                        character: character,
                      ),
                    ),
                  ),
                ),
        ),
        if (name.text.trim().isEmpty || character == null)
          const Text(
            'اكتب اسمك واختار شخصيتك الأول.',
            textAlign: TextAlign.center,
            style: TextStyle(color: CfColors.muted),
          ),
      ],
    ),
  );
}

/// C04: real name and the six-letter code.
class JoinRoomScreen extends StatefulWidget {
  final String? code;
  const JoinRoomScreen({super.key, this.code});

  @override
  State<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends State<JoinRoomScreen> {
  final name = TextEditingController();
  late final code = TextEditingController(text: widget.code ?? '');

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
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('guestName'),
                controller: name,
                maxLength: 30,
                decoration: const InputDecoration(labelText: 'اسمك الحقيقي'),
                onChanged: (_) => setState(() {}),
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
            code.text.length < 6 || name.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ConsentScreen(
                        onAgree: (ctx) => _enter(ctx, (cloud) async {
                          final c = code.text.toUpperCase();
                          return (await cloud.joinRoom(c, name.text.trim()), c);
                        }),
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
class ConsentScreen extends StatefulWidget {
  final Future<void> Function(BuildContext context) onAgree;
  const ConsentScreen({super.key, required this.onAgree});

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool busy = false;

  Future<void> agree() async {
    setState(() => busy = true);
    try {
      await widget.onAgree(context);
    } catch (e) {
      if (mounted) _say(context, arabicError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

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
        if (busy)
          const Center(child: CircularProgressIndicator(color: CfColors.gold))
        else ...[
          CfButton('موافق', agree),
          CfButton(
            'مش موافق',
            () => Navigator.of(context).pop(),
            outlined: true,
          ),
        ],
      ],
    ),
  );
}

/// C03: the big code, who joined (real names; which character each picked
/// stays secret), each player's character, bots fill the free seats, only
/// the host starts.
class LobbyScreen extends StatefulWidget {
  final OnlineRoom room;
  final String code;
  const LobbyScreen({super.key, required this.room, required this.code});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  StreamSubscription<void>? sub;
  bool starting = false, left = false;
  OnlineRoom get room => widget.room;

  @override
  void initState() {
    super.initState();
    sub = room.changes.listen((_) {
      if (!mounted) return;
      if (room.status == 'playing' || room.status == 'ended') {
        _toMatch();
      } else {
        setState(() {});
      }
    });
    if (room.status == 'playing' || room.status == 'ended') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toMatch());
    }
  }

  bool moved = false;
  void _toMatch() {
    if (moved || !mounted) return;
    moved = true;
    sub?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => OnlineMatchScreen(room: room)),
    );
  }

  @override
  void dispose() {
    sub?.cancel();
    if (!moved && !left) room.close();
    super.dispose();
  }

  Future<void> start() async {
    setState(() => starting = true);
    try {
      await room.start(seed: Hub.testSeed == 0 ? null : Hub.testSeed);
      _toMatch();
    } catch (e) {
      if (mounted) _say(context, arabicError(e));
    } finally {
      if (mounted) setState(() => starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (room.status == 'cancelled') {
      // Closed in the lobby by the host, or a started match that everyone
      // left (ز-5; the default message).
      return ConnectionLostScreen(
        cancelled: true,
        message: room.info?.startedAt == null ? 'المضيف قفل الروم.' : null,
      );
    }
    final players = room.players.where((p) => !p.late).toList();
    final allPicked = players.isNotEmpty && players.every((p) => p.picked);
    final mine = room.myPick;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !moved) {
          left = true;
          room.leave();
          Hub.rememberRoom(null);
        }
      },
      child: CfPage(
        title: 'الروم',
        child: Column(
          children: [
            Panel(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  const Text('كود الروم', style: TextStyle(fontSize: 16)),
                  SelectableText(
                    widget.code,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontFamily: CfFonts.latin,
                      fontSize: 52,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 4,
                    ),
                  ),
                  if (!room.connected)
                    const Text(
                      'بنتصل بالسيرفر…',
                      style: TextStyle(color: CfColors.brightRed),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                '${players.length} / 15 لاعيبة',
                style: const TextStyle(fontSize: 17),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CharacterButton(
                character: mine,
                taken: {...room.taken}..remove(mine),
                onPicked: (id) async {
                  try {
                    await room.pick(id);
                  } catch (e) {
                    if (context.mounted) _say(context, arabicError(e));
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: GridView.count(
                crossAxisCount: 3,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.45,
                children: [
                  for (final p in players)
                    _LobbySeat(
                      name: p.uid == room.info?.host
                          ? '${p.name} · المضيف'
                          : p.name,
                      picked: p.picked,
                      me: p.uid == room.me,
                      online: room.online.containsKey(p.uid),
                    ),
                  for (var i = players.length; i < 15; i++) const _LobbySeat(),
                ],
              ),
            ),
            const Text('البوتات بتكمّل الكراسي الفاضية'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: room.isHost
                  ? CfButton(
                      starting
                          ? 'بيبدأ…'
                          : allPicked
                          ? 'ابدأ الماتش'
                          : 'مستنيين الكل يختار شخصيته',
                      !starting && allPicked ? start : null,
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
      ),
    );
  }
}

class _LobbySeat extends StatelessWidget {
  final String? name;
  final bool picked, me, online;
  const _LobbySeat({
    this.name,
    this.picked = false,
    this.me = false,
    this.online = true,
  });

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: name == null ? const Color(0x660e0a0a) : const Color(0xcc1a1212),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: name == null
            ? const Color(0x33ffffff)
            : me
            ? CfColors.gold
            : CfColors.edge,
      ),
    ),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(4),
    child: name == null
        ? const Text(
            'فاضي',
            style: TextStyle(color: CfColors.muted, fontSize: 16),
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                online ? Icons.person : Icons.wifi_off,
                size: 30,
                color: online ? CfColors.text : CfColors.muted,
              ),
              Text(name!, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                picked ? '✔ اختار شخصيته' : 'بيختار…',
                style: TextStyle(
                  fontSize: 11,
                  color: picked ? CfColors.softGold : CfColors.muted,
                ),
              ),
            ],
          ),
  );
}

/// The match on this phone (online): the same screens as one phone, plus
/// emoji reactions to everyone (د-6, د-11), the "connection lost" screen
/// while the phone is offline (its seat waits, د-9) and the cancelled
/// match when everyone dropped (ز-5).
class OnlineMatchScreen extends StatefulWidget {
  final OnlineRoom room;
  const OnlineMatchScreen({super.key, required this.room});

  @override
  State<OnlineMatchScreen> createState() => _OnlineMatchScreenState();
}

class _OnlineMatchScreenState extends State<OnlineMatchScreen> {
  StreamSubscription<void>? sub;
  StreamSubscription<String>? reactions;
  final flying = <(int, String)>[];
  var next = 0;
  DateTime? lostAt;
  bool picker = false;
  OnlineRoom get room => widget.room;

  @override
  void initState() {
    super.initState();
    sub = room.changes.listen((_) {
      if (!mounted) return;
      if (room.connected) {
        lostAt = null;
      } else {
        lostAt ??= DateTime.now();
      }
      if (room.status == 'ended' || room.status == 'cancelled') {
        Hub.rememberRoom(null);
      }
      setState(() {});
    });
    reactions = room.reactions.listen(_fly);
  }

  @override
  void dispose() {
    sub?.cancel();
    reactions?.cancel();
    room.close();
    super.dispose();
  }

  void _fly(String e) {
    if (!mounted) return;
    final id = next++;
    setState(() => flying.add((id, e)));
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => flying.removeWhere((f) => f.$1 == id));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (room.status == 'cancelled') {
      return const ConnectionLostScreen(cancelled: true);
    }
    final m = room.match;
    final lost =
        lostAt != null &&
        DateTime.now().difference(lostAt!) > const Duration(seconds: 3);
    return Stack(
      children: [
        if (m == null)
          const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: CfColors.gold),
            ),
          )
        else
          MatchScreen(m, key: ValueKey(room.id), updates: room.changes),
        if (lost) const ConnectionLostScreen(),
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
        if (m != null && !lost)
          // Under the top rows, on the side away from the titles.
          PositionedDirectional(
            end: 8,
            top: MediaQuery.of(context).padding.top + 104,
            child: Material(
              color: Colors.transparent,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _EmojiButton(
                    picker ? '✖' : '😀',
                    () => setState(() => picker = !picker),
                  ),
                  if (picker)
                    for (final e in reactionEmoji)
                      _EmojiButton(e, () {
                        setState(() => picker = false);
                        room.react(e);
                      }),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The emoji of quick reactions (the database accepts only these).
const reactionEmoji = ['😂', '😱', '👏', '🔥', '🤔', '😢'];

class _EmojiButton extends StatelessWidget {
  final String emoji;
  final VoidCallback onTap;
  const _EmojiButton(this.emoji, this.onTap);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, right: 4),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: CfColors.card,
          border: Border.all(color: CfColors.edge),
        ),
        child: Text(emoji, style: const TextStyle(fontSize: 20)),
      ),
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
                const _PreviewBanner(),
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
                    for (final e in reactionEmoji)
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
  final String? message;
  const ConnectionLostScreen({super.key, this.cancelled = false, this.message});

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
              message ??
                  (cancelled
                      ? 'كل اللاعيبة فصلوا، فالماتش اتلغى.'
                      : 'كرسيك مستنيك ومحدش بيلعب مكانك. بنحاول نرجّعك…'),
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
