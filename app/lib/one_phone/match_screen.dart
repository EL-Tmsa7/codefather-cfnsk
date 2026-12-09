import 'dart:async';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'compose_sheet.dart';
import 'setup_screen.dart';
import 'widgets.dart';

/// Plays a [RoomMatch] on one phone (G2, plain screens). Anything secret
/// happens on a "give the phone to X" screen followed by X's own turn.
class MatchScreen extends StatefulWidget {
  final RoomMatch match;

  /// Off in widget tests that move time themselves.
  final bool runClock;
  const MatchScreen(this.match, {super.key, this.runClock = true});

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  static const step = .25;
  Timer? clock;
  int? gotchaSeenRound;
  int? selected;
  final prison = <int, bool>{};

  RoomMatch get m => widget.match;

  @override
  void initState() {
    super.initState();
    if (widget.runClock) {
      clock = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => act(() => m.tick(step)),
      );
    }
  }

  @override
  void dispose() {
    clock?.cancel();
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
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    final t = m.currentTurn;
    if (m.ended) {
      body = _end();
    } else if (m.phase == RoomPhase.prisonBallot &&
        gotchaSeenRound != m.game.round) {
      body = _gotcha();
    } else if (t != null && !m.turnStarted) {
      body = _passPhone(t);
    } else if (t != null) {
      body = _turn(t);
    } else {
      body = switch (m.phase) {
        RoomPhase.morning => _morning(),
        RoomPhase.discussion => _discussion(),
        RoomPhase.verdict => _verdict(),
        _ => const Center(child: CircularProgressIndicator()),
      };
    }
    return Scaffold(body: SafeArea(child: body));
  }

  String n(int seat) => m.name(seat);

  // ------------------------------------------------------------ shared

  Widget _page(String title, List<Widget> children, {Widget? footer}) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          title,
          style: const TextStyle(fontSize: 22, color: CfColors.gold),
        ),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: children,
        ),
      ),
      if (footer != null)
        Padding(padding: const EdgeInsets.all(12), child: footer),
    ],
  );

  List<Widget> _phaseLines() => [
    for (final e in m.feed.skip(m.phaseFeed)) FeedLine(m, e),
  ];

  // ------------------------------------------------------- pass phone

  Widget _passPhone(PrivateTurn t) {
    final c = m.seats[t.seat]!.character;
    final what = switch (t.kind) {
      TurnKind.roleCard => 'عشان تشوف دورك',
      TurnKind.night => 'دورك في الليل',
      TurnKind.vote => 'دورك في التصويت',
      TurnKind.prison => 'دورك في صندوق السجن',
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/images/gate.jpg', fit: BoxFit.cover),
        Container(color: CfColors.black.withValues(alpha: .8)),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.visibility_off, size: 48, color: CfColors.muted),
              const SizedBox(height: 16),
              const Text('ادّي الموبايل لـ', style: TextStyle(fontSize: 18)),
              const SizedBox(height: 12),
              Portrait(c, size: 96),
              const SizedBox(height: 8),
              Text(c.name, style: const TextStyle(fontSize: 26)),
              Text(what, style: const TextStyle(color: CfColors.muted)),
              const SizedBox(height: 24),
              BigButton('أنا ${c.name}', () => act(m.startTurn)),
            ],
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------- private turns

  Widget _turn(PrivateTurn t) {
    final me = t.seat;
    final role = m.roleOf(me);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        children: [
          Row(
            children: [
              Portrait(m.seats[me]!.character, size: 36),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  n(me),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              TimeLeft(m.turnLeft),
            ],
          ),
          if (t.kind != TurnKind.roleCard)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: HoldToSeeRole(role),
            ),
        ],
      ),
    );
    final body = switch (t.kind) {
      TurnKind.roleCard => _roleCard(me, role),
      TurnKind.night => _night(me, role),
      TurnKind.vote => _vote(me),
      TurnKind.prison => _prison(me),
    };
    return Column(
      children: [
        header,
        Expanded(child: body),
      ],
    );
  }

  Widget _roleCard(int me, Role role) => _page('دورك', [
    Card(
      color: CfColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              roleName(role),
              style: TextStyle(fontSize: 34, color: roleColor(role)),
            ),
            const SizedBox(height: 12),
            Text(roleHelp(role), textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
    if (role == Role.mafia) ...[
      const SizedBox(height: 16),
      const Text('زمايلك في المافيا:'),
      for (final s in m.mafiaTeammates(me))
        ListTile(
          leading: Portrait(m.seats[s]!.character, size: 36),
          title: Text(n(s), style: const TextStyle(color: CfColors.red)),
        ),
    ],
  ], footer: BigButton('تمام', () => act(m.endTurn)));

  Widget _night(int me, Role role) {
    if (role == Role.citizen) {
      return _page('الليل', const [
        SizedBox(height: 40),
        Icon(Icons.nightlight_round, size: 64, color: CfColors.muted),
        SizedBox(height: 16),
        Text('القرية نايمة… استنى الصبح.', textAlign: TextAlign.center),
      ], footer: BigButton('تمام', () => act(m.endTurn)));
    }
    final options = m.nightOptions(me);
    if (role == Role.detective && m.detectiveSawMafia != null) {
      final target = selected!;
      return _page('نتيجة الكشف', [
        const SizedBox(height: 32),
        Center(child: Portrait(m.seats[target]!.character, size: 96)),
        const SizedBox(height: 12),
        Text(
          m.detectiveSawMafia!
              ? '${n(target)}: مافيا'
              : '${n(target)}: مش مافيا',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 26,
            color: m.detectiveSawMafia! ? CfColors.red : CfColors.gold,
          ),
        ),
      ], footer: BigButton('تمام', () => act(m.endTurn)));
    }
    final title = switch (role) {
      Role.mafia => 'اختاروا الضحية',
      Role.doctor => 'هتحمي مين؟',
      _ => 'هتكشف على مين؟',
    };
    final mates = role == Role.mafia ? m.mafiaTeamPicks() : const <int, int>{};
    final botMates = m
        .mafiaTeammates(me)
        .where((s) => m.seats[s]!.isBot && m.game.alive.contains(s));
    return _page(
      title,
      [
        if (role == Role.mafia && m.game.targetless == 2)
          const Text(
            'تحذير: ليلتين من غير قتل. لو الليلة دي كمان من غير قتل، المافيا تخسر.',
            style: TextStyle(color: CfColors.red),
          ),
        if (role == Role.mafia)
          for (final e in mates.entries)
            Text(
              '${n(e.key)}${m.seats[e.key]!.isBot ? ' (بوت)' : ''}: '
              '${e.value == 0 ? 'من غير قتل' : n(e.value)}',
              style: const TextStyle(color: CfColors.red),
            ),
        if (role == Role.doctor && m.game.previousProtection != null)
          Text(
            'مينفعش ${n(m.game.previousProtection!)} تاني الليلة دي.',
            style: const TextStyle(color: CfColors.muted),
          ),
        const SizedBox(height: 8),
        PlayerGrid(
          m,
          options,
          selected: selected,
          onTap: (s) => setState(() => selected = s),
        ),
        if (role == Role.mafia && selected != null && botMates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              m.botsAgreeWith(selected!)
                  ? 'زمايلك البوتات موافقين على ${n(selected!)}.'
                  : 'زمايلك البوتات شايفين حد أخطر من ${n(selected!)}.',
              style: const TextStyle(color: CfColors.gold),
            ),
          ),
      ],
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BigButton(
            role == Role.detective ? 'اكشف' : 'تأكيد',
            selected == null
                ? null
                : () => act(() {
                    final s = selected!;
                    m.confirmNight(s);
                    if (role != Role.detective) m.endTurn();
                    if (role == Role.detective) selected = s;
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
    );
  }

  Widget _vote(int me) {
    final others = m.living.where((s) => s != me).toList();
    return _page(
      'هتصوّت ضد مين؟',
      [
        if (m.hintTarget != null)
          Text(
            'القاضي شاور النهارده على ${n(m.hintTarget!)}.',
            style: const TextStyle(color: CfColors.muted),
          ),
        PlayerGrid(
          m,
          others,
          selected: selected,
          onTap: (s) => setState(() => selected = s),
        ),
      ],
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BigButton(
            'صوّت',
            selected == null ? null : () => act(() => m.castVote(selected)),
          ),
          TextButton(
            onPressed: () => act(() => m.castVote(null)),
            child: const Text('امتناع'),
          ),
        ],
      ),
    );
  }

  Widget _prison(int me) => _page(
    'صندوق السجن',
    [
      const Text(
        'كل متهم لوحده: موافق على سجنه ولا لأ؟ لازم 55% من اللي بيصوّتوا.',
        style: TextStyle(color: CfColors.muted),
      ),
      for (final a in m.accused)
        SwitchListTile(
          secondary: Portrait(m.seats[a]!.character, size: 40),
          title: Text(n(a)),
          subtitle: Text(prison[a] == true ? 'موافق' : 'مش موافق'),
          value: prison[a] ?? false,
          onChanged: (v) => setState(() => prison[a] = v),
        ),
    ],
    footer: BigButton(
      'تأكيد',
      () => act(
        () => m.castPrison({for (final a in m.accused) a: prison[a] ?? false}),
      ),
    ),
  );

  // ------------------------------------------------------------ public

  Widget _morning() => _page(
    'الصبح · اليوم ${m.game.round}',
    _phaseLines(),
    footer: BigButton('يلا نتناقش', () => act(m.continueGame)),
  );

  Widget _gotcha() => _page(
    'مسكتكم',
    [
      Center(
        child: Image.asset(
          'assets/images/codefather_announce.png',
          height: 200,
        ),
      ),
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final a in m.accused)
            Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                children: [
                  Portrait(m.seats[a]!.character, size: 64),
                  Text(n(a), style: const TextStyle(color: CfColors.red)),
                ],
              ),
            ),
        ],
      ),
      ..._phaseLines(),
    ],
    footer: BigButton(
      'يلا على صندوق السجن',
      () => act(() => gotchaSeenRound = m.game.round),
    ),
  );

  Widget _discussion() {
    final humans = m.livingHumans;
    final feed = m.feed.reversed.toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'النقاش · اليوم ${m.game.round}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, color: CfColors.gold),
                ),
              ),
              TimeLeft(m.discussionLeft),
            ],
          ),
        ),
        SizedBox(
          height: 64,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (var s = 1; s <= 15; s++)
                Padding(
                  padding: const EdgeInsets.all(2),
                  child: Tooltip(
                    message: n(s),
                    child: Portrait(
                      m.seats[s]!.character,
                      size: 44,
                      dimmed: !m.game.alive.contains(s),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: feed.length,
            itemBuilder: (_, i) => FeedLine(m, feed[i]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (m.hintAvailable && !m.askedToday)
                Text(
                  m.botsDone
                      ? 'القاضي بيخمّن وممكن يغلط.'
                      : 'اسأل القاضي هيفتح بعد كلام البوتات.',
                  style: const TextStyle(fontSize: 12, color: CfColors.muted),
                ),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: humans.isEmpty ? null : _compose,
                      child: const Text('اتكلم'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: m.canAsk ? _ask : null,
                      child: const Text('اسأل القاضي'),
                    ),
                  ),
                ],
              ),
              BigButton('كلنا جاهزين للتصويت', () => act(m.endDiscussion)),
            ],
          ),
        ),
      ],
    );
  }

  Future<int?> _whichHuman(String title) async {
    final humans = m.livingHumans;
    if (humans.length == 1) return humans.single;
    return showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (final h in humans)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(h),
              child: Row(
                children: [
                  Portrait(m.seats[h]!.character, size: 32),
                  const SizedBox(width: 8),
                  Text(n(h)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _compose() async {
    final speaker = await _whichHuman('مين بيتكلم؟');
    if (speaker == null || !mounted) return;
    final st = await showModalBottomSheet<Statement>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CfColors.black,
      builder: (_) => ComposeSheet(m, speaker),
    );
    if (st != null && m.phase == RoomPhase.discussion) {
      act(() => m.speak(st));
    }
  }

  Future<void> _ask() async {
    final who = await _whichHuman('مين بيسأل القاضي؟');
    if (who == null || !m.canAsk) return;
    act(() => m.askJudge(who));
  }

  Widget _verdict() {
    final v = m.verdict!;
    final lines = <Widget>[];
    if (v.prison) {
      for (final e in v.approvals.entries) {
        lines.add(
          Text(
            '${n(e.key)}: ${e.value} موافق من ${v.eligible}',
            style: TextStyle(
              color: v.out.contains(e.key) ? CfColors.red : CfColors.text,
            ),
          ),
        );
      }
    } else {
      final byTarget = <int, List<int>>{};
      v.ballots.forEach((voter, target) {
        (byTarget[target] ??= []).add(voter);
      });
      final order = byTarget.keys.toList()
        ..sort((a, b) => byTarget[b]!.length.compareTo(byTarget[a]!.length));
      for (final target in order) {
        final voters = byTarget[target]!..sort();
        lines.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              '${target == 0 ? 'امتناع' : 'ضد ${n(target)}'} '
              '(${voters.length}): ${voters.map(n).join('، ')}',
              style: TextStyle(
                color: v.out.contains(target) ? CfColors.red : CfColors.text,
              ),
            ),
          ),
        );
      }
    }
    return _page(v.prison ? 'نتيجة صندوق السجن' : 'نتيجة التصويت', [
      ..._phaseLines(),
      for (final s in v.out)
        ListTile(
          leading: Portrait(m.seats[s]!.character, size: 40),
          title: Text(n(s)),
          trailing: Text(
            roleName(m.roleOf(s)),
            style: TextStyle(color: roleColor(m.roleOf(s))),
          ),
        ),
      const Divider(),
      ...lines,
    ], footer: BigButton('كمّل', () => act(m.continueGame)));
  }

  Widget _end() {
    final s = m.summary!;
    final title = switch (s.outcome) {
      Outcome.village => 'القرية كسبت',
      Outcome.mafia => 'المافيا كسبت',
      Outcome.draw => 'تعادل',
    };
    final endEvent = m.game.narrator.lastWhere((e) => e.type == 'GAME_END');
    final why = eventLabel(endEvent, n);
    return _page(
      title,
      [
        if (why != title)
          Text(
            why,
            textAlign: TextAlign.center,
            style: const TextStyle(color: CfColors.muted),
          ),
        FeedLine(m, m.feed.last),
        for (final l in s.story)
          FeedLine(m, FeedEntry(m.game.round, FeedKind.narrator, l.text)),
        for (final l in s.judge)
          FeedLine(m, FeedEntry(m.game.round, FeedKind.judge, l.text)),
        const Divider(),
        for (final x in s.seats)
          ListTile(
            dense: true,
            leading: Portrait(x.info.character, size: 36, dimmed: !x.alive),
            title: Text(x.info.character.name),
            subtitle: Text(x.info.isBot ? 'بوت' : x.info.realName!),
            trailing: Text(
              roleName(x.role),
              style: TextStyle(color: roleColor(x.role)),
            ),
          ),
      ],
      footer: Row(
        children: [
          Expanded(
            child: FilledButton(
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const SetupScreen()),
              ),
              child: const Text('ماتش جديد'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('الرئيسية'),
            ),
          ),
        ],
      ),
    );
  }
}
