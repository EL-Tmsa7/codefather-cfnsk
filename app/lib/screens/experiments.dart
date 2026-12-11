import 'package:codefather_core/event_labels.dart';
import 'package:codefather_core/judge.dart';
import 'package:codefather_core/judges.dart';
import 'package:codefather_core/match.dart';
import 'package:codefather_core/playable_levels.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../ui/kit.dart';

/// Replays one simulated match with a chosen judge (temporary until G5).
/// Changing the judge, the Mafia or the seed clears the old result, and the
/// result line names the judge it belongs to (review item 22).
class ExperimentsScreen extends StatefulWidget {
  const ExperimentsScreen({super.key});

  @override
  State<ExperimentsScreen> createState() => _ExperimentsScreenState();
}

class _ExperimentsScreenState extends State<ExperimentsScreen> {
  final seed = TextEditingController(text: '42');
  var judge = JudgeId.codefather;
  var smartMafia = true;
  Match? match;
  JudgeId? matchJudge;

  @override
  void dispose() {
    seed.dispose();
    super.dispose();
  }

  void run() {
    final start = int.tryParse(seed.text.trim());
    if (start == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اكتب رقم بداية صحيح.')));
      return;
    }
    setState(() {
      match = playJudge(
        start,
        judge,
        smartMafia: smartMafia,
        smartBots: true, // J2: the smarter bots of every level
      );
      matchJudge = judge;
    });
  }

  void clear() => setState(() {
    match = null;
    matchJudge = null;
  });

  @override
  Widget build(BuildContext context) {
    final game = match;
    final events = game?.publicEvents.toList() ?? const <Event>[];
    final result = switch (game?.outcome) {
      Outcome.village => 'فوز القرية',
      Outcome.mafia => 'فوز المافيا',
      Outcome.draw => 'تعادل',
      null => 'اختار القاضي وشغّل ماتش',
    };
    return CfPage(
      title: 'التجارب',
      dim: .75,
      child: Panel(
        margin: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DropdownButton<JudgeId>(
                  key: const Key('judge'),
                  value: judge,
                  items: [
                    for (final j in JudgeId.values)
                      DropdownMenuItem(
                        value: j,
                        child: Text(
                          j.baseline ? '${j.arabic} (مقياس)' : j.arabic,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    judge = v;
                    clear();
                  },
                ),
                FilterChip(
                  label: const Text('مافيا ذكية'),
                  selected: smartMafia,
                  onSelected: (v) {
                    smartMafia = v;
                    clear();
                  },
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: seed,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'رقم البداية',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) {
                      if (match != null) clear();
                    },
                    onSubmitted: (_) => run(),
                  ),
                ),
                FilledButton(onPressed: run, child: const Text('شغّل ماتش')),
                const Text(
                  'شاشة التجارب الكاملة (القضاة السبعة والجداول) في المرحلة الخامسة.',
                  style: TextStyle(fontSize: 12, color: CfColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              matchJudge == null
                  ? result
                  : '$result · القاضي: ${matchJudge!.arabic}',
              key: const Key('result'),
              style: titleStyle(size: 26),
            ),
            if (game != null) Text('عدد الجولات: ${game.round}'),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: events.length,
                itemBuilder: (_, i) => ListTile(
                  dense: true,
                  title: Text(eventLabel(events[i], (s) => 'لاعب $s')),
                  trailing: Text('جولة ${events[i].round}'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
