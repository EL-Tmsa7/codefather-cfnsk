import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'widgets.dart';

/// "Speak" (screen C11, plain for G2): pick a sentence from the closed
/// list, its target, an optional ready-made reason, see the full preview
/// with the speaker's portrait and name (A06), then send.
class ComposeSheet extends StatefulWidget {
  final RoomMatch match;
  final int speaker;
  const ComposeSheet(this.match, this.speaker, {super.key});

  @override
  State<ComposeSheet> createState() => _ComposeSheetState();
}

class _ComposeSheetState extends State<ComposeSheet> {
  StatementKind? kind;
  int? target;
  FeedEntry? challenged;
  String? reason;

  RoomMatch get m => widget.match;
  int get me => widget.speaker;

  List<StatementKind> get kinds => [
    for (final k in StatementKind.values)
      if (k != StatementKind.askWhyVote || m.askWhyTargets(me).isNotEmpty)
        if (k != StatementKind.challenge || m.challengeable(me).isNotEmpty) k,
  ];

  List<int> targetsFor(StatementKind k) => switch (k) {
    StatementKind.askWhyVote => m.askWhyTargets(me),
    StatementKind.claimProtect =>
      m.game.roles.keys.where((s) => s != me).toList()..sort(),
    _ => m.living.where((s) => s != me).toList(),
  };

  Statement? get statement {
    final k = kind;
    if (k == null) return null;
    if (k == StatementKind.challenge) {
      final c = challenged;
      if (c == null) return null;
      return Statement(
        me,
        k,
        target: c.speaker,
        quoted: c.statement?.sentence(m.name) ?? c.text,
        reason: reason,
      );
    }
    if (k.needsTarget && target == null) return null;
    var s = Statement(me, k, target: target, reason: reason);
    if (k == StatementKind.askWhyVote) s = s.withVote(m.lastVoteOf(target!));
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final k = kind;
    final reasons = k == null
        ? const <Fact>[]
        : m.reasonsFor(
            k,
            me,
            k == StatementKind.challenge ? challenged?.speaker : target,
          );
    final preview = statement;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .85,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    '${m.name(me)} هيقول:',
                    style: const TextStyle(fontSize: 18, color: CfColors.gold),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final option in kinds)
                        ChoiceChip(
                          label: Text(option.label),
                          selected: option == k,
                          onSelected: (_) => setState(() {
                            kind = option;
                            target = null;
                            challenged = null;
                            reason = null;
                          }),
                        ),
                    ],
                  ),
                  if (k == StatementKind.challenge) ...[
                    const SizedBox(height: 12),
                    const Text('على أنهي كلام؟'),
                    for (final c in m.challengeable(me))
                      ListTile(
                        selected: c == challenged,
                        selectedColor: CfColors.gold,
                        leading: Icon(
                          c == challenged
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                        ),
                        onTap: () => setState(() {
                          challenged = c;
                          reason = null;
                        }),
                        title: Text('${m.name(c.speaker!)}: ${c.text}'),
                      ),
                  ] else if (k != null && k.needsTarget) ...[
                    const SizedBox(height: 12),
                    const Text('على مين؟'),
                    PlayerGrid(
                      m,
                      targetsFor(k),
                      selected: target,
                      onTap: (s) => setState(() {
                        target = s;
                        reason = null;
                      }),
                    ),
                  ],
                  if (reasons.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('سبب جاهز (اختياري):'),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in reasons)
                          ChoiceChip(
                            label: Text(
                              f.text,
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: reason == f.text,
                            onSelected: (on) =>
                                setState(() => reason = on ? f.text : null),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            // The preview and Send stay visible under the list (seen on the
            // emulator: with reasons, Send fell below the screen).
            if (preview != null)
              Container(
                color: CfColors.surface,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Portrait(m.seats[me]!.character, size: 40),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${m.name(me)}: ${preview.text(m.name)}',
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                      ],
                    ),
                    const Text(
                      'واللزمة بتتضاف لوحدها.',
                      style: TextStyle(fontSize: 12, color: CfColors.muted),
                    ),
                    BigButton('ابعت', () => Navigator.of(context).pop(preview)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
