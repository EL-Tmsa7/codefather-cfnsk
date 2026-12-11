import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'widgets.dart';

/// "Speak" (screen C11, a bottom sheet over the village): pick a sentence from the closed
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
    return Container(
      height: MediaQuery.of(context).size.height * .85,
      decoration: const BoxDecoration(
        color: Color(0xf5120c0c),
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: CfColors.edge)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(
                children: [
                  Image.asset(m.seats[me]!.character.portrait, height: 36),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${m.name(me)} هيقول',
                      style: titleStyle(size: 28),
                    ),
                  ),
                  IconButton(
                    tooltip: 'اقفل',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                children: [
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 3.3,
                    children: [
                      for (final option in kinds)
                        _SentenceButton(
                          option.label,
                          selected: option == k,
                          onTap: () => setState(() {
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
                              style: const TextStyle(fontSize: 13),
                            ),
                            selected: reason == f.text,
                            selectedColor: CfColors.red,
                            backgroundColor: CfColors.card,
                            side: const BorderSide(color: CfColors.edge),
                            shape: const StadiumBorder(),
                            showCheckmark: false,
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
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                decoration: BoxDecoration(
                  color: CfColors.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: CfColors.edge),
                ),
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

/// One sentence of the closed list, as a button in a two-column grid.
class _SentenceButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SentenceButton(
    this.label, {
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? const Color(0xff8e1219) : CfColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: selected ? CfColors.brightRed : CfColors.edge),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    ),
  );
}
