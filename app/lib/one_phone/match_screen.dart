import 'dart:async';

import 'package:clock/clock.dart' as wall;
import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../audio/sound.dart';
import '../theme.dart';
import '../ui/fx.dart';
import '../ui/kit.dart';
import 'compose_sheet.dart';
import 'scenes.dart';
import 'setup_screen.dart';
import 'village_board.dart';
import 'widgets.dart';

/// Plays a [RoomMatch] on one phone. G2 built the logic; G3 gives every
/// step its screen from app_inputs/screens, the scenes and the sound.
/// Anything secret happens on a "give the phone to X" screen followed by
/// X's own turn; secret turns make no sound, so nobody near the phone
/// learns a role from it.
///
/// Online (G4) the same screens show this phone's copy of the match
/// ([RemoteMatch]): no phone is passed, the player sees only his own
/// turns, and every "continue" waits for the others.
class MatchScreen extends StatefulWidget {
  final MatchView match;

  /// Off in widget tests that move time themselves.
  final bool runClock;

  /// Online: fires whenever this phone's copy of the match changed (the
  /// room's updates); null on one phone.
  final Stream<void>? updates;
  const MatchScreen(
    this.match, {
    super.key,
    this.runClock = true,
    this.updates,
  });

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  static const step = .25;
  Timer? clock;
  int? gotchaSeenRound;
  Verdict? sceneSeen;
  int? selected;
  final prison = <int, bool>{};

  // Sound: how much of the feed was voiced, and the last phase heard.
  int voiced = 0;
  RoomPhase? heardPhase;

  // Pace (Ahmed, 12 December: «التطبيق يستنى الراوي»): the welcome and the
  // night falling are narrator moments; the night passing and the vote
  // count are short pauses; buttons wait until the voice has finished.
  bool welcomeSeen = false;
  int? nightIntroRound, passingRound;
  Verdict? countedVerdict;
  DateTime holdUntil = DateTime(0), speakCap = DateTime(0);
  Timer? holdTimer;

  bool get _paced => Pace.enabled;

  /// Waiting for the narrator or the judge to finish (or, with the sound
  /// off, for enough time to read). A voice that never reports its end
  /// cannot block the match past [speakCap].
  bool get _held {
    if (!_paced) return false;
    final now = wall.clock.now();
    return now.isBefore(holdUntil) ||
        (sound.speaking && now.isBefore(speakCap));
  }

  /// A pause is on screen: its voice and sounds wait for the next screen.
  bool get _interlude {
    if (!_paced) return false;
    final v = m.verdict;
    if (m.phase == RoomPhase.morning && passingRound != m.round) {
      return true;
    }
    return v != null &&
        countedVerdict != v &&
        (m.phase == RoomPhase.verdict || m.ended);
  }

  /// A button that waits for the narrator.
  Widget _pacedButton(
    String label,
    VoidCallback onPressed, {
    bool outlined = false,
  }) {
    final wait = _held;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (wait)
          const Text(
            'الراوي بيتكلم…',
            style: TextStyle(fontSize: 12, color: CfColors.muted),
          ),
        CfButton(label, wait ? null : onPressed, outlined: outlined),
      ],
    );
  }

  MatchView get m => widget.match;
  Sound get sound => Sound.instance;

  // Online (G4).
  bool get online => widget.updates != null;
  RemoteMatch get rm => m as RemoteMatch;

  /// This phone's seat online (null: a spectator who joined late).
  int? get me => online ? rm.me : null;

  /// Online and not playing: a late spectator, or a dead or expelled
  /// player watching (د-11, 26).
  bool get watching => online && !rm.playing;
  StreamSubscription<void>? changes;
  int? hintShownRound;

  /// Online: this phone has seen its role card. The card stays until the
  /// player presses, even if the others went on (found 12 December: the
  /// card vanished when the waiting time ran out).
  bool roleSeen = false;

  void _roleOk() {
    if (!online) {
      act(m.endTurn);
      return;
    }
    setState(() => roleSeen = true);
    if (rm.gateNeed.contains(me) && !rm.acked) rm.ack();
  }

  @override
  void initState() {
    super.initState();
    if (online) {
      changes = widget.updates!.listen((_) => act(_onlineUpdate));
    } else if (widget.runClock) {
      clock = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => act(() => m.tick(step)),
      );
    }
    _soundtrack();
  }

  @override
  void dispose() {
    changes?.cancel();
    clock?.cancel();
    holdTimer?.cancel();
    sound.hush();
    sound.background(Sound.village, volume: Sound.volumeOf(Sound.village));
    super.dispose();
  }

  void act(VoidCallback f) {
    final before = (m.currentTurn, m.phase, m.turnStarted);
    f();
    final after = (m.currentTurn, m.phase, m.turnStarted);
    if (before != after) {
      selected = null;
      prison.clear();
    }
    _soundtrack();
    _closeStaleWindows();
    if (mounted) setState(() {});
  }

  /// Windows opened during the discussion (who speaks, the sentence, the
  /// judge's answer, the log). Seen on the emulator: when the 120 seconds
  /// ended with the judge's answer open, it stayed over the next private
  /// turn. They close by themselves when the discussion ends.
  int openWindows = 0;

  Future<T?> _window<T>(Future<T?> Function() open) async {
    openWindows++;
    try {
      return await open();
    } finally {
      openWindows--;
    }
  }

  void _closeStaleWindows() {
    if (openWindows == 0 || m.phase == RoomPhase.discussion || !mounted) {
      return;
    }
    final page = ModalRoute.of(context);
    Navigator.of(context).popUntil((r) => r == page);
  }

  /// Voices new narrator and judge lines (sentence + name joined) and
  /// changes the background when the phase changes.
  void _soundtrack() {
    if (_interlude) return;
    for (; voiced < m.feed.length; voiced++) {
      final e = m.feed[voiced];
      if (e.kind == FeedKind.narrator || e.kind == FeedKind.judge) {
        sound.say(e.clips);
        final now = wall.clock.now();
        final from = holdUntil.isAfter(now) ? holdUntil : now;
        final read = Pace.toRead(e.text);
        // Heard: the voice itself is waited for, plus a short breath.
        // Not heard: enough time to read the line.
        holdUntil = from.add(
          sound.muted || sound.silent ? read : const Duration(seconds: 1),
        );
        speakCap = from.add(read * 3 + const Duration(seconds: 4));
        holdTimer?.cancel();
        holdTimer = Timer(
          holdUntil.difference(now) + const Duration(milliseconds: 60),
          () {
            if (mounted) setState(() {});
          },
        );
      }
    }
    if (m.phase == heardPhase) return;
    heardPhase = m.phase;
    switch (m.phase) {
      case RoomPhase.night:
        final loop = sound.nightLoop();
        sound.background(loop, volume: Sound.volumeOf(loop));
      case RoomPhase.morning:
        sound.background(Sound.village, volume: Sound.volumeOf(Sound.village));
        sound.effect(Sound.rooster, volume: .7);
      case RoomPhase.verdict:
        sound.effect(Sound.voteReveal, volume: .8);
      case RoomPhase.roleReveal:
      case RoomPhase.discussion:
      case RoomPhase.vote:
      case RoomPhase.prisonBallot:
      case RoomPhase.ended:
        sound.background(Sound.village, volume: Sound.volumeOf(Sound.village));
    }
  }

  /// Who died in the night that just ended (null when nobody died).
  int? _nightVictim() => m.nightVictim;

  /// Online: the judge's answer shows on every phone when someone asks.
  void _onlineUpdate() {
    if (m.phase == RoomPhase.discussion &&
        m.askedToday &&
        m.hintTarget != null &&
        hintShownRound != m.round) {
      hintShownRound = m.round;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showHint();
      });
    }
  }

  /// Online: "continue" waits for every living player; the button says how
  /// many are ready.
  Widget _continue(String label, VoidCallback onePhone) {
    if (!online) return _pacedButton(label, onePhone);
    if (watching || me == null || !rm.gateNeed.contains(me)) {
      return CfButton('بتتفرج… مستنيين اللاعيبة', null);
    }
    if (rm.acked) {
      return CfButton(
        'مستنيين الباقيين (${rm.gateAcked.length} من ${rm.gateNeed.length})',
        null,
      );
    }
    return _pacedButton(label, rm.ack);
  }

  /// The narrator moments and the pauses, before the normal screens.
  Widget? _pause() {
    final t = m.currentTurn;
    if (m.phase == RoomPhase.roleReveal && !welcomeSeen) {
      return NarratorMoment(
        background: Art.gate,
        title: 'أهلًا بيكم',
        lines: [m.feed.first.text],
        button: 'ادخلوا القرية',
        waiting: _held,
        onPressed: () => setState(() => welcomeSeen = true),
      );
    }
    // The night falling: on one phone before the first turn; online
    // while the night waits for the humans (the shared night, G4).
    final nightFalling = online
        ? m.holding && rm.gateNeed.contains(me) && !rm.acked
        : t != null && !m.turnStarted;
    if (m.phase == RoomPhase.night &&
        nightFalling &&
        nightIntroRound != m.round) {
      return NarratorMoment(
        key: ValueKey('night${m.round}'),
        background: Art.villageNight,
        title: 'الليل',
        lines: [m.feed.lastWhere((e) => e.kind == FeedKind.narrator).text],
        button: 'كمّل',
        waiting: _held,
        onPressed: () => setState(() {
          nightIntroRound = m.round;
          if (online && rm.gateNeed.contains(me) && !rm.acked) rm.ack();
        }),
      );
    }
    if (m.phase == RoomPhase.morning && passingRound != m.round) {
      return Interlude(
        key: ValueKey('passing${m.round}'),
        duration: const Duration(milliseconds: 3800),
        onDone: () => act(() => passingRound = m.round),
        child: Scaffold(
          body: VillageBoard(
            m,
            night: true,
            hiddenDeaths: {?_nightVictim()},
            bottom: _bottomPanel([
              const Panel(
                child: Text(
                  '🌙 القرية نايمة… والليل بيعدّي',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20),
                ),
              ),
            ]),
          ),
        ),
      );
    }
    final v = m.verdict;
    if (v != null &&
        countedVerdict != v &&
        (m.phase == RoomPhase.verdict || m.ended)) {
      return Interlude(
        key: ValueKey(v),
        duration: const Duration(milliseconds: 2600),
        onDone: () => act(() => countedVerdict = v),
        child: Scaffold(
          body: Backdrop(
            image: Art.villageDay,
            dim: .65,
            child: Center(
              child: Panel(
                margin: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      v.prison ? 'بنعدّ الموافقات…' : 'بنعدّ الأصوات…',
                      style: titleStyle(size: 36),
                    ),
                    const SizedBox(height: 12),
                    const CircularProgressIndicator(color: CfColors.gold),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (online && !rm.loaded) return _waiting('بنجهّز الماتش…');
    final t = m.currentTurn;
    final v = m.verdict;
    if (_paced) {
      final paused = _pause();
      if (paused != null) return paused;
    }
    if (m.ended && v != null && v.out.isNotEmpty && sceneSeen != v) {
      return _gate(v);
    }
    if (m.ended) return _end();
    if (m.phase == RoomPhase.prisonBallot && gotchaSeenRound != m.round) {
      return _gotcha();
    }
    if (online) return _buildOnline(t, v);
    if (t != null && !m.turnStarted) return _passPhone(t);
    if (t != null) return _turn(t);
    return switch (m.phase) {
      RoomPhase.morning => _morning(),
      RoomPhase.discussion => _discussion(),
      RoomPhase.verdict =>
        v != null && v.out.isNotEmpty && sceneSeen != v ? _gate(v) : _verdict(),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }

  String n(int seat) => m.name(seat);

  // ------------------------------------------------------------- online

  Widget _buildOnline(PrivateTurn? t, Verdict? v) {
    if (me != null &&
        !roleSeen &&
        m.round == 1 &&
        (m.phase == RoomPhase.roleReveal || m.phase == RoomPhase.night)) {
      return _roleCard(me!, m.roleOf(me!));
    }
    if (m.phase == RoomPhase.roleReveal) {
      return _waiting('الكل بيشوف دوره…');
    }
    if (m.holding) {
      return _waiting(
        m.phase == RoomPhase.night ? 'الليل نازل…' : 'صندوق السجن جاي…',
      );
    }
    if (t != null) {
      if (t.seat == me && m.turnStarted) return _turn(t);
      return _otherTurn(t);
    }
    return switch (m.phase) {
      RoomPhase.morning => _morning(),
      RoomPhase.discussion => _discussion(),
      RoomPhase.verdict =>
        v != null && v.out.isNotEmpty && sceneSeen != v ? _gate(v) : _verdict(),
      RoomPhase.night when m.nightOpen => _nightWait(),
      _ => _waiting('لحظة…'),
    };
  }

  /// Online: this phone finished its night (or watches); the shared night
  /// runs for the others.
  Widget _nightWait() => Scaffold(
    body: VillageBoard(
      m,
      night: true,
      top: _topBar(
        start: const Pill(child: Text('الليل')),
        end: SunTimer(left: m.nightLeft, total: m.settings.nightSeconds),
      ),
      bottom: _bottomPanel([
        Panel(
          child: Column(
            children: [
              Text(
                watching
                    ? '👁️ الليل… الكل بيختار'
                    : '🌙 خلّصت. الباقيين بيخلّصوا… استنى الصبح.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17),
              ),
              if (me != null && m.alive.contains(me))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: HoldToSeeRole(m.roleOf(me!)),
                ),
            ],
          ),
        ),
      ]),
    ),
  );

  /// A moment that waits for everyone (online).
  Widget _waiting(String title) {
    final night = m.phase == RoomPhase.night;
    return Scaffold(
      body: !online || !rm.loaded
          ? Backdrop(
              image: Art.gate,
              dim: .5,
              child: Center(
                child: Panel(
                  margin: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: titleStyle(size: 30)),
                      const SizedBox(height: 12),
                      const CircularProgressIndicator(color: CfColors.gold),
                    ],
                  ),
                ),
              ),
            )
          : VillageBoard(
              m,
              night: night,
              top: _topBar(
                start: Pill(child: Text(title)),
                end: me != null && m.alive.contains(me)
                    ? HoldToSeeRole(m.roleOf(me!))
                    : null,
              ),
              bottom: _bottomPanel([
                Panel(
                  child: Text(
                    rm.gateNeed.isEmpty
                        ? 'لحظة…'
                        : 'مستنيين الباقيين: ${rm.gateAcked.length} من '
                              '${rm.gateNeed.length} جاهزين',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17),
                  ),
                ),
                // Not pressed yet (the narrator moment was skipped, or the
                // sound is off and the moment went by).
                if (me != null && rm.gateNeed.contains(me) && !rm.acked)
                  _pacedButton('كمّل', () => act(rm.ack)),
              ]),
            ),
    );
  }

  /// Someone else's turn (online): everyone waits and sees whose turn it is
  /// and the time; a vote shows only who already voted, never for whom.
  Widget _otherTurn(PrivateTurn t) {
    final total = m.settings.secondsFor(t.kind, bot: t.bot);
    final what = switch (t.kind) {
      TurnKind.night => 'الليل: دور ${n(t.seat)}',
      TurnKind.vote => 'التصويت: دور ${n(t.seat)}',
      TurnKind.prison => 'صندوق السجن: دور ${n(t.seat)}',
      TurnKind.roleCard => 'دور ${n(t.seat)}',
    };
    final voting = t.kind != TurnKind.night;
    return Scaffold(
      body: VillageBoard(
        m,
        night: m.phase == RoomPhase.night,
        speaker: t.seat,
        badges: voting ? {for (final s in m.doneTurns) s: '✔'} : const {},
        top: _topBar(
          start: Pill(child: Text(what, overflow: TextOverflow.ellipsis)),
          end: SunTimer(left: m.turnLeft, total: total),
        ),
        bottom: _bottomPanel([
          Panel(
            child: Column(
              children: [
                Text(
                  t.kind == TurnKind.night
                      ? '🌙 كل واحد بياخد دوره في الليل… استنى دورك.'
                      : voting
                      ? 'الأصوات مخفية لحد ما الكل يخلّص (✔ = خلّص).'
                      : '',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
                if (watching)
                  const Text(
                    '👁️ بتتفرج: الأحداث العامة بس',
                    style: TextStyle(color: CfColors.muted),
                  )
                else if (me != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: HoldToSeeRole(m.roleOf(me!)),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------ shared

  List<FeedEntry> get _phaseEntries => m.feed.skip(m.phaseFeed).toList();

  /// The dark panel at the bottom of the village board.
  Widget _bottomPanel(List<Widget> children) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
    child: Column(mainAxisSize: MainAxisSize.min, children: children),
  );

  Widget _topBar({required Widget start, Widget? end}) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: start,
          ),
        ),
        const SizedBox(width: 6),
        ?end,
        const SizedBox(width: 6),
        const MuteButton(),
      ],
    ),
  );

  // ------------------------------------------------------- pass phone

  /// C17: no game information, the gate stays clearly visible.
  Widget _passPhone(PrivateTurn t) {
    final c = m.seats[t.seat]!.character;
    final what = switch (t.kind) {
      TurnKind.roleCard => 'عشان تشوف دورك',
      TurnKind.night => 'دورك في الليل',
      TurnKind.vote => 'دورك في التصويت',
      TurnKind.prison => 'دورك في صندوق السجن',
    };
    return Scaffold(
      body: Backdrop(
        image: Art.gate,
        dim: .45,
        child: SafeArea(
          child: Column(
            children: [
              const Align(
                alignment: AlignmentDirectional.topEnd,
                child: Padding(padding: EdgeInsets.all(8), child: MuteButton()),
              ),
              const Spacer(),
              Panel(
                margin: const EdgeInsets.symmetric(horizontal: 24),
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                child: Column(
                  children: [
                    const Icon(
                      Icons.visibility_off,
                      size: 44,
                      color: CfColors.softGold,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'ادّي الموبايل لـ',
                      style: TextStyle(fontSize: 18),
                    ),
                    const SizedBox(height: 8),
                    Image.asset(c.portrait, height: 120),
                    Text(c.name, style: titleStyle(size: 40)),
                    Text(what, style: const TextStyle(color: CfColors.muted)),
                    const SizedBox(height: 16),
                    CfButton('أنا ${c.name}', () => act(m.startTurn)),
                    const Text(
                      'محدش يبص غير صاحب الدور',
                      style: TextStyle(fontSize: 12, color: CfColors.muted),
                    ),
                  ],
                ),
              ),
              const Spacer(flex: 2),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------- private turns

  /// Night falls (the day picture fading into the night one) only on the
  /// first night turn of a round. Ahmed saw the Mafia's kill screen look
  /// like morning (12 December): the fade started from the day picture on
  /// every player's turn.
  int? nightFadeRound;
  PrivateTurn? nightFadeTurn;
  bool _nightFalls(PrivateTurn t) {
    if (nightFadeRound != m.round) {
      nightFadeRound = m.round;
      nightFadeTurn = t;
    }
    return identical(nightFadeTurn, t);
  }

  Widget _turn(PrivateTurn t) {
    final me = t.seat;
    final role = m.roleOf(me);
    return switch (t.kind) {
      TurnKind.roleCard => _roleCard(me, role),
      TurnKind.night => _night(me, role),
      TurnKind.vote => _vote(me, role),
      TurnKind.prison => _prison(me, role),
    };
  }

  Widget _who(int me) => Pill(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(m.seats[me]!.character.portrait, height: 26),
        const SizedBox(width: 6),
        Flexible(child: Text(n(me), overflow: TextOverflow.ellipsis)),
      ],
    ),
  );

  /// C07: the card flips, Mafia see their teammates in red.
  Widget _roleCard(int me, Role role) => Scaffold(
    body: Backdrop(
      image: Art.villageNight,
      dim: .55,
      child: SafeArea(
        child: Column(
          children: [
            _topBar(
              start: _who(me),
              end: !online
                  ? SunTimer(left: m.turnLeft, total: m.settings.turnSeconds)
                  : m.phase == RoomPhase.roleReveal
                  ? SunTimer(left: rm.gateLeft, total: OnlineMatch.gateSeconds)
                  : null,
            ),
            Text('دورك', style: titleStyle(size: 38)),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                children: [
                  RoleFlipCard(role),
                  if (role == Role.mafia) ...[
                    const SizedBox(height: 14),
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const PanelTitle(
                            'زمايلك في المافيا:',
                            color: CfColors.text,
                          ),
                          for (final s in m.mafiaTeammates(me))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Image.asset(
                                    m.seats[s]!.character.portrait,
                                    height: 40,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    n(s),
                                    style: const TextStyle(
                                      color: CfColors.brightRed,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Text(
              'خلّي الشاشة بعيد عن العيون',
              style: TextStyle(color: CfColors.muted),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: CfButton('تمام', _roleOk),
            ),
          ],
        ),
      ),
    ),
  );

  /// The turn's header: who, time, then the title and the hold-to-see
  /// button on one row, so neither covers the top chairs.
  Widget _turnTop(int me, Role role, String title) => Column(
    children: [
      _topBar(
        start: _who(me),
        end: SunTimer(
          left: m.turnLeft,
          total: !online
              ? m.settings.turnSeconds
              : m.phase == RoomPhase.night
              ? m.settings.nightSeconds
              : m.settings.secondsFor(m.currentTurn!.kind, bot: false),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Pill(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17),
                ),
              ),
            ),
            const SizedBox(width: 8),
            HoldToSeeRole(role),
          ],
        ),
      ),
    ],
  );

  /// C08: night choices by tapping a player on his chair.
  Widget _night(int me, Role role) {
    if (role == Role.citizen) {
      return Scaffold(
        body: VillageBoard(
          m,
          night: true,
          dayChange: _nightFalls(m.currentTurn!),
          top: _turnTop(me, role, 'الليل'),
          bottom: _bottomPanel([
            Panel(
              child: Column(
                children: [
                  const Text('🌙', style: TextStyle(fontSize: 40)),
                  const Text(
                    'القرية نايمة… استنى الصبح.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18),
                  ),
                  const SizedBox(height: 8),
                  CfButton('تمام', () => act(m.endTurn)),
                ],
              ),
            ),
          ]),
        ),
      );
    }
    final options = m.nightOptions(me).toSet();
    if (role == Role.detective && m.detectiveSawMafia != null) {
      final target = selected!;
      final mafia = m.detectiveSawMafia!;
      return Scaffold(
        body: VillageBoard(
          m,
          night: true,
          selected: target,
          selectedEffect: LensPop(target),
          top: _turnTop(me, role, 'نتيجة الكشف'),
          bottom: _bottomPanel([
            Panel(
              border: mafia ? CfColors.red : CfColors.gold,
              child: Column(
                children: [
                  Image.asset(m.seats[target]!.character.portrait, height: 80),
                  Text(
                    mafia ? '${n(target)}: مافيا' : '${n(target)}: مش مافيا',
                    textAlign: TextAlign.center,
                    style: titleStyle(
                      size: 32,
                      color: mafia ? CfColors.brightRed : CfColors.gold,
                    ),
                  ),
                  CfButton('تمام', () => act(m.endTurn)),
                ],
              ),
            ),
          ]),
        ),
      );
    }
    final title = switch (role) {
      Role.mafia => 'اختاروا الضحية',
      Role.doctor => 'هتحمي مين؟',
      _ => 'هتكشف على مين؟',
    };
    final mates = role == Role.mafia ? m.mafiaTeamPicks() : const <int, int>{};
    final botMates = m
        .mafiaTeammates(me)
        .where((s) => m.seats[s]!.isBot && m.alive.contains(s));
    final picked = <int, String>{
      for (final e in mates.entries)
        if (e.value != 0) e.value: '🔪',
    };
    final sel = selected;
    return Scaffold(
      body: VillageBoard(
        m,
        night: true,
        dayChange: _nightFalls(m.currentTurn!),
        choices: options,
        selected: sel,
        onTap: (s) => setState(() => selected = s),
        redNames: role == Role.mafia ? m.mafiaTeammates(me).toSet() : const {},
        badges: picked,
        selectedEffect: sel == null
            ? null
            : switch (role) {
                Role.mafia => KnifeFlight(sel),
                Role.doctor => ShieldPop(sel),
                _ => LensPop(sel),
              },
        top: _turnTop(me, role, title),
        bottom: _bottomPanel([
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (role == Role.mafia && m.targetless == 2)
                  const Text(
                    'تحذير: ليلتين من غير قتل. لو الليلة دي كمان من غير قتل، المافيا تخسر.',
                    style: TextStyle(color: CfColors.brightRed),
                  ),
                if (role == Role.mafia)
                  for (final e in mates.entries)
                    Text(
                      '${n(e.key)}${m.seats[e.key]!.isBot ? ' (بوت)' : ''}: '
                      '${e.value == 0 ? 'من غير قتل' : n(e.value)}',
                      style: const TextStyle(color: CfColors.brightRed),
                    ),
                if (role == Role.doctor && m.previousProtection != null)
                  Text(
                    'مينفعش ${n(m.previousProtection!)} تاني الليلة دي.',
                    style: const TextStyle(color: CfColors.muted),
                  ),
                Text(
                  sel == null
                      ? 'دوس على حد على كرسيه'
                      : 'اختيارك: ${n(sel)} (دوس على حد تاني عشان تغيّر)',
                  textAlign: TextAlign.center,
                ),
                if (role == Role.mafia && sel != null && botMates.isNotEmpty)
                  Text(
                    m.botsAgreeWith(sel)
                        ? 'زمايلك البوتات موافقين على ${n(sel)}.'
                        : 'زمايلك البوتات شايفين حد أخطر من ${n(sel)}.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: CfColors.softGold),
                  ),
                CfButton(
                  role == Role.detective ? 'اكشف' : 'تأكيد',
                  sel == null
                      ? null
                      : () => act(() {
                          m.confirmNight(sel);
                          if (role != Role.detective) m.endTurn();
                          if (role == Role.detective) selected = sel;
                        }),
                ),
                if (role == Role.mafia)
                  TextButton(
                    onPressed: () => act(() {
                      m.confirmNight(0);
                      m.endTurn();
                    }),
                    child: const Text('من غير قتل الليلة دي'),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  /// C13: vote by tapping the player on his chair; no self-vote.
  Widget _vote(int me, Role role) {
    final others = m.living.where((s) => s != me).toSet();
    final sel = selected;
    return Scaffold(
      body: VillageBoard(
        m,
        choices: others,
        selected: sel,
        onTap: (s) => setState(() => selected = s),
        badges: {if (m.hintTarget != null) m.hintTarget!: '☝️'},
        top: _turnTop(me, role, 'هتصوّت ضد مين؟'),
        bottom: _bottomPanel([
          if (m.hintTarget != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Pill(
                child: Text(
                  '☝️ القاضي شاور النهارده على ${n(m.hintTarget!)}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: CfColors.softGold,
                  ),
                ),
              ),
            ),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            child: Text(
              sel == null
                  ? 'دوس على اللي هتصوّت ضده'
                  : 'صوتك: ${n(sel)} (دوس على حد تاني عشان تغيّر)',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
          ),
          CfButton(
            'صوّت',
            sel == null ? null : () => act(() => m.castVote(sel)),
          ),
          CfButton(
            'امتناع',
            () => act(() => m.castVote(null)),
            outlined: true,
            height: 44,
          ),
        ]),
      ),
    );
  }

  /// C15 ballot: a separate approve toggle per accused (V06).
  Widget _prison(int me, Role role) {
    final eligible = m.living.where((s) => !m.accused.contains(s)).length;
    final need = (eligible * .55 - 1e-9).ceil();
    return Scaffold(
      body: Backdrop(
        image: Art.villageNight,
        dim: .7,
        child: SafeArea(
          child: Column(
            children: [
              _topBar(
                start: _who(me),
                end: SunTimer(
                  left: m.turnLeft,
                  total: online
                      ? m.settings.secondsFor(TurnKind.prison, bot: false)
                      : m.settings.turnSeconds,
                ),
              ),
              Text(
                'صندوق السجن',
                style: titleStyle(size: 42, color: CfColors.brightRed),
              ),
              const Text('وافق على سجن مين', style: TextStyle(fontSize: 17)),
              Text(
                'بيتسجن بـ55% أو أكتر: $need من $eligible',
                style: const TextStyle(color: CfColors.softGold),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final a in m.accused)
                      Panel(
                        color: CfColors.card,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Image.asset(
                              m.seats[a]!.character.portrait,
                              height: 84,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n(a),
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    width: double.infinity,
                                    child: prison[a] == true
                                        ? FilledButton(
                                            key: ValueKey('approve$a'),
                                            onPressed: () => setState(
                                              () => prison[a] = false,
                                            ),
                                            child: const Text('موافق ✔'),
                                          )
                                        : FilledButton(
                                            key: ValueKey('approve$a'),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xff4a3030,
                                              ),
                                            ),
                                            onPressed: () => setState(
                                              () => prison[a] = true,
                                            ),
                                            child: const Text('دوس عشان توافق'),
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Text(
                      'القاضي بيخمّن وممكن يغلط.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: CfColors.muted),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: CfButton(
                  'تأكيد',
                  () => act(
                    () => m.castPrison({
                      for (final a in m.accused) a: prison[a] ?? false,
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ public

  /// C09: the village wakes, a death starts at the victim's chair.
  Widget _morning() {
    final victim = m.nightVictim;
    return Scaffold(
      body: VillageBoard(
        m,
        dayChange: true,
        selected: victim,
        selectedEffect: victim == null ? null : BloodSplash(victim),
        top: _topBar(start: Pill(child: Text('الصبح · اليوم ${m.round}'))),
        bottom: _bottomPanel([
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final e in _phaseEntries) FeedLine(m, e),
                if (victim != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${n(victim)} ${wasRole(m.roleOf(victim), m.seats[victim]!.character.female)}',
                      textAlign: TextAlign.center,
                      style: titleStyle(
                        size: 24,
                        color: roleColor(m.roleOf(victim)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          _continue('يلا نتناقش', () => act(m.continueGame)),
        ]),
      ),
    );
  }

  /// C10: the village by day, the public log under the chairs.
  Widget _discussion() {
    final humans = m.livingHumans;
    final statements = m.feed.where((f) => f.kind == FeedKind.statement);
    final speaker = statements.isEmpty || statements.last.round != m.round
        ? null
        : statements.last.speaker;
    final recent = m.feed
        .skip(m.phaseFeed)
        .toList()
        .reversed
        .take(3)
        .toList()
        .reversed;
    return Scaffold(
      body: VillageBoard(
        m,
        speaker: speaker,
        bubble: speaker == null ? null : statements.last,
        badges: {if (m.hintTarget != null) m.hintTarget!: '☝️'},
        top: _topBar(
          start: Pill(child: Text('اليوم ${m.round}')),
          end: SunTimer(
            left: m.discussionLeft,
            total: m.settings.discussionSeconds,
          ),
        ),
        bottom: _bottomPanel([
          GestureDetector(
            onTap: _openLog,
            child: Panel(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (recent.isEmpty)
                    const Text(
                      'القرية بتتكلم…',
                      style: TextStyle(color: CfColors.muted),
                    ),
                  for (final e in recent) _logLine(e),
                  const Text(
                    'دوس هنا عشان تشوف كل الكلام',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: CfColors.muted),
                  ),
                ],
              ),
            ),
          ),
          if (m.hintAvailable && !m.askedToday)
            Text(
              m.botsDone
                  ? 'القاضي بيخمّن وممكن يغلط.'
                  : 'اسأل القاضي هيفتح بعد كلام البوتات.',
              style: const TextStyle(fontSize: 12, color: CfColors.muted),
            ),
          if (watching)
            const Panel(
              padding: EdgeInsets.all(10),
              child: Text(
                '👁️ بتتفرج: متقدرش تتكلم ولا تصوّت.',
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            _talkButton(humans),
            Row(
              children: [
                Expanded(
                  // Everyone, bots too, must be ready; pressed by mistake,
                  // it is taken back by pressing again (Ahmed, 12 December).
                  child: CfButton(
                    m.readyPressed
                        ? 'مش جاهز (${m.readyCount}/${m.readyTotal})'
                        : online
                        ? 'جاهز للتصويت ${m.readyCount}/${m.readyTotal}'
                        : 'كلنا جاهزين ${m.readyCount}/${m.readyTotal}',
                    () => act(m.toggleReady),
                    outlined: true,
                    height: 46,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CfButton(
                    'اسأل القاضي',
                    m.canAsk ? _ask : null,
                    outlined: true,
                    height: 46,
                  ),
                ),
              ],
            ),
          ],
        ]),
      ),
    );
  }

  /// Online: after a sentence the player waits 10 seconds, but answers an
  /// accusation at once (DECISIONS "A 10-second wait …").
  Widget _talkButton(List<int> humans) {
    if (!online || me == null) {
      return CfButton('اتكلم', humans.isEmpty ? null : _compose);
    }
    final wait = m.talkWait(me!);
    if (m.owesReply(me!)) return CfButton('رُد على الاتهام', _compose);
    if (wait > 0) return CfButton('استنى ${wait.ceil()} ث', null);
    return CfButton('اتكلم', _compose);
  }

  /// One short line of the log: "name: sentence".
  Widget _logLine(FeedEntry e) {
    final who = switch (e.kind) {
      FeedKind.statement => n(e.speaker!),
      FeedKind.narrator => 'الراوي',
      FeedKind.judge => 'القاضي',
      FeedKind.system => null,
    };
    final color = e.kind == FeedKind.judge
        ? CfColors.brightRed
        : CfColors.softGold;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Text.rich(
        TextSpan(
          children: [
            if (who != null)
              TextSpan(
                text: '$who: ',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            TextSpan(text: e.text),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14),
      ),
    );
  }

  void _openLog() => _window(
    () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CfColors.black,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(context).size.height * .75,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'كلام اليوم ${m.round}',
                  style: titleStyle(size: 26),
                ),
              ),
              Expanded(
                child: ListView(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [for (final e in m.feed.reversed) FeedLine(m, e)],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<int?> _whichHuman(String title) async {
    if (online) return rm.playing ? me : null;
    final humans = m.livingHumans;
    if (humans.length == 1) return humans.single;
    return _window(
      () => showDialog<int>(
        context: context,
        builder: (ctx) => SimpleDialog(
          backgroundColor: CfColors.surface,
          title: Text(title),
          children: [
            for (final h in humans)
              SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(h),
                child: Row(
                  children: [
                    Portrait(m.seats[h]!.character, size: 36),
                    const SizedBox(width: 10),
                    Text(n(h), style: const TextStyle(fontSize: 16)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _compose() async {
    final speaker = await _whichHuman('مين بيتكلم؟');
    if (speaker == null || !mounted) return;
    final st = await _window(
      () => showModalBottomSheet<Statement>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ComposeSheet(m, speaker),
      ),
    );
    if (st != null && m.phase == RoomPhase.discussion) {
      act(() => m.speak(st));
    }
  }

  /// C12: the judge answers with his pointing pose and the percentage.
  Future<void> _ask() async {
    final who = await _whichHuman('مين بيسأل القاضي؟');
    if (who == null || !m.canAsk || !mounted) return;
    act(() => m.askJudge(who));
    // Online the answer comes back from the host and shows on every phone
    // (_onlineUpdate).
    if (!online) await _showHint();
  }

  Future<void> _showHint() async {
    final target = m.hintTarget!;
    final line = m.feed.lastWhere((e) => e.kind == FeedKind.judge).text;
    await _window(
      () => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(18),
          child: Panel(
            color: const Color(0xf0140e0e),
            border: CfColors.gold,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'القاضي بيقول',
                  style: titleStyle(size: 30, color: CfColors.softGold),
                ),
                SizedBox(
                  height: 210,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      const LightRays(size: 300),
                      Image.asset(Art.judgeAnswer, height: 200),
                    ],
                  ),
                ),
                Text(
                  line,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      m.seats[target]!.character.portrait,
                      height: 56,
                    ),
                    const SizedBox(width: 8),
                    Text('☝️ ${n(target)}', style: titleStyle(size: 28)),
                  ],
                ),
                const Text(
                  'القاضي بيخمّن وممكن يغلط.',
                  style: TextStyle(fontSize: 12, color: CfColors.muted),
                ),
                const SizedBox(height: 6),
                CfButton('تمام', () => Navigator.of(ctx).pop()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// C15: the judge stands and shows the accused with his reason.
  Widget _gotcha() {
    final judgeText = _phaseEntries
        .where((e) => e.kind == FeedKind.judge)
        .map((e) => e.text)
        .join(' ');
    return Scaffold(
      body: Backdrop(
        image: Art.villageNight,
        dim: .78,
        child: SafeArea(
          child: Column(
            children: [
              const Align(
                alignment: AlignmentDirectional.topEnd,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: MuteButton(),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    const GotchaHeader(),
                    if (judgeText.isNotEmpty)
                      Text(
                        '«$judgeText»',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: CfColors.softGold,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    const SizedBox(height: 10),
                    for (final a in m.accused)
                      Panel(
                        color: CfColors.card,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          children: [
                            Image.asset(
                              m.seats[a]!.character.portrait,
                              height: 72,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n(a),
                                    style: const TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    m.gotchaReasons[a] ??
                                        'القاضي شايفه من طريقة لعبه',
                                    style: const TextStyle(
                                      color: CfColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Text(
                      'القاضي بيخمّن وممكن يغلط.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: CfColors.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: _pacedButton(
                  'يلا على صندوق السجن',
                  () => act(() {
                    gotchaSeenRound = m.round;
                    if (online && rm.gateNeed.contains(me) && !rm.acked) {
                      rm.ack();
                    }
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// C14: the walk to the gate before the numbers.
  Widget _gate(Verdict v) => GateScene(
    key: ValueKey(v),
    people: [for (final s in v.out) m.seats[s]!.character],
    roles: [for (final s in v.out) m.roleOf(s)],
    jailed: v.prison,
    onDone: () => setState(() => sceneSeen = v),
  );

  /// C13 result: who leaves, the count, who voted for whom (A07, د-8).
  Widget _verdict() {
    final v = m.verdict!;
    final rows = <Widget>[];
    if (v.prison) {
      for (final e in v.approvals.entries) {
        rows.add(
          _resultRow(
            n(e.key),
            '${e.value} موافق من ${v.eligible}',
            v.out.contains(e.key),
          ),
        );
      }
    } else {
      final byTarget = <int, List<int>>{};
      v.ballots.forEach(
        (voter, target) => (byTarget[target] ??= []).add(voter),
      );
      final order = byTarget.keys.toList()
        ..sort((a, b) {
          if (a == 0) return 1;
          if (b == 0) return -1;
          return byTarget[b]!.length.compareTo(byTarget[a]!.length);
        });
      for (final target in order) {
        final voters = byTarget[target]!..sort();
        rows.add(
          _resultRow(
            '${target == 0 ? 'امتناع' : n(target)} (${voters.length})',
            voters.map(n).join('، '),
            v.out.contains(target),
          ),
        );
      }
    }
    final title = v.out.isEmpty
        ? (v.prison ? 'محدش اتسجن' : 'محدش اتطرد')
        : '${v.out.map(n).join(' و')} '
              '${leftVerb([for (final s in v.out) m.seats[s]!.character], jailed: v.prison)}';
    final votes = !v.prison && v.out.isNotEmpty
        ? v.ballots.values.where((t) => t == v.out.single).length
        : null;
    return Scaffold(
      body: Backdrop(
        image: Art.villageDay,
        dim: .35,
        child: SafeArea(
          child: Column(
            children: [
              const Align(
                alignment: AlignmentDirectional.topEnd,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: MuteButton(),
                ),
              ),
              Expanded(
                child: Panel(
                  margin: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  color: const Color(0xf0120c0c),
                  child: Column(
                    children: [
                      Text(
                        v.prison ? 'نتيجة صندوق السجن' : 'نتيجة التصويت',
                        style: const TextStyle(color: CfColors.muted),
                      ),
                      Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          if (v.out.isNotEmpty)
                            const Positioned(
                              width: 260,
                              height: 160,
                              child: LottieFx(Fx.redSparks),
                            ),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: titleStyle(
                              size: 36,
                              color: CfColors.brightRed,
                            ),
                          ),
                        ],
                      ),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final s in v.out)
                              Column(
                                children: [
                                  Image.asset(
                                    m.seats[s]!.character.portrait,
                                    height: 110,
                                  ),
                                  Text(
                                    '${roleEmoji(m.roleOf(s))} ${roleName(m.roleOf(s))}',
                                    style: titleStyle(
                                      size: 24,
                                      color: roleColor(m.roleOf(s)),
                                    ),
                                  ),
                                ],
                              ),
                            if (votes != null)
                              Text(
                                votesText(votes),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            for (final e in _phaseEntries)
                              if (e.kind != FeedKind.system) FeedLine(m, e),
                            const SizedBox(height: 8),
                            PanelTitle(
                              v.prison ? 'الموافقات' : 'مين صوّت لمين',
                            ),
                            // Online the votes are revealed one by one
                            // (Ahmed: «مخفي لحد الآخر»).
                            if (online)
                              OneByOne(key: ValueKey(v), children: rows)
                            else
                              ...rows,
                          ],
                        ),
                      ),
                      _continue('كمّل', () => act(m.continueGame)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultRow(String head, String body, bool out) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          head,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: out ? CfColors.brightRed : CfColors.text,
          ),
        ),
        if (body.isNotEmpty)
          Text(body, style: const TextStyle(color: CfColors.muted)),
      ],
    ),
  );

  /// C16: the outcome, the narrator's story, the judge (only after a
  /// «مسكتكم» moment), every role and the real names behind them.
  Widget _end() {
    final s = m.summary!;
    final title = switch (s.outcome) {
      Outcome.village => 'القرية كسبت',
      Outcome.mafia => 'المافيا كسبت',
      Outcome.draw => 'تعادل',
    };
    final endEvent = m.endEvent;
    final why = eventLabel(endEvent, n);
    return Scaffold(
      body: Backdrop(
        image: s.outcome == Outcome.village ? Art.villageDay : Art.villageNight,
        dim: .55,
        child: Stack(
          children: [
            if (s.outcome == Outcome.village)
              const Positioned(
                left: 0,
                right: 0,
                top: 20,
                height: 300,
                child: LottieFx(Fx.fireworks, repeat: true),
              ),
            SafeArea(
              child: Column(
                children: [
                  const Align(
                    alignment: AlignmentDirectional.topEnd,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: MuteButton(),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      children: [
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: titleStyle(
                            size: 48,
                            color: s.outcome == Outcome.mafia
                                ? CfColors.brightRed
                                : CfColors.text,
                          ),
                        ),
                        if (why != title)
                          Text(
                            why,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: CfColors.muted),
                          ),
                        const SizedBox(height: 8),
                        Center(
                          child: Container(
                            width: 140,
                            height: 140,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: CfColors.black,
                              border: Border.all(color: CfColors.red, width: 3),
                            ),
                            child: ClipOval(
                              child: Image.asset(
                                Art.judgeCalm,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Panel(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const PanelTitle('حكاية الراوي'),
                              Text(
                                m.feed.last.text,
                                style: const TextStyle(fontSize: 16),
                              ),
                              for (final l in s.story)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    l.text,
                                    style: const TextStyle(height: 1.5),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (s.judge.isNotEmpty)
                          Panel(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const PanelTitle('كلمة القاضي'),
                                for (final l in s.judge)
                                  Text(
                                    '«${l.text}»',
                                    style: const TextStyle(
                                      fontStyle: FontStyle.italic,
                                      height: 1.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        Panel(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const PanelTitle('مين كان مين'),
                              for (final x in s.seats)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  child: Row(
                                    children: [
                                      Opacity(
                                        opacity: x.alive ? 1 : .5,
                                        child: Image.asset(
                                          x.info.character.portrait,
                                          height: 40,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              x.info.character.name,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              x.info.isBot
                                                  ? 'بوت'
                                                  : x.info.realName!,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: x.info.isBot
                                                    ? CfColors.muted
                                                    : CfColors.softGold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        '${roleEmoji(x.role)} ${roleName(x.role)}',
                                        style: TextStyle(
                                          color: roleColor(x.role),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Row(
                      children: [
                        if (!online)
                          Expanded(
                            child: CfButton(
                              'ماتش جديد',
                              _held
                                  ? null
                                  : () => Navigator.of(context).pushReplacement(
                                      MaterialPageRoute(
                                        builder: (_) => const SetupScreen(),
                                      ),
                                    ),
                            ),
                          ),
                        if (!online) const SizedBox(width: 10),
                        Expanded(
                          child: CfButton(
                            'الرئيسية',
                            _held
                                ? null
                                : online
                                ? () => Navigator.of(
                                    context,
                                  ).popUntil((r) => r.isFirst)
                                : () => Navigator.of(context).pop(),
                            outlined: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
