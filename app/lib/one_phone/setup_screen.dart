import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../ui/kit.dart';
import 'match_screen.dart';

/// One-phone setup (G2, styled in G3): each human's real name and
/// character, and the room settings (judge off, Scout, Informant or
/// Codefather; ending story).
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _Human {
  final name = TextEditingController();
  int? character;
}

class _SetupScreenState extends State<SetupScreen> {
  final humans = [_Human()];
  var judgeOn = true;
  var judge = JudgeId.codefather;
  var story = StorySetting.short;

  @override
  void dispose() {
    for (final h in humans) {
      h.name.dispose();
    }
    super.dispose();
  }

  String? problem() {
    for (final h in humans) {
      if (h.name.text.trim().isEmpty) return 'اكتب اسم كل لاعب.';
      if (h.character == null) return 'كل لاعب يختار شخصية.';
    }
    return null;
  }

  void start() {
    final p = problem();
    if (p != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(p)));
      return;
    }
    final match = RoomMatch(
      [for (final h in humans) HumanPlayer(h.name.text.trim(), h.character!)],
      settings: RoomSettings(judgeOn: judgeOn, judge: judge, story: story),
      seed: Random().nextInt(1 << 31),
    );
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => MatchScreen(match)));
  }

  @override
  Widget build(BuildContext context) => CfPage(
    title: 'موبايل واحد',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PanelTitle('اللاعيبة'),
              for (var i = 0; i < humans.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: ValueKey('name$i'),
                              controller: humans[i].name,
                              decoration: const InputDecoration(
                                labelText: 'الاسم الحقيقي (بيظهر في الآخر)',
                              ),
                            ),
                            const SizedBox(height: 6),
                            CharacterButton(
                              key: ValueKey('pick$i'),
                              character: humans[i].character,
                              taken: {
                                for (final o in humans)
                                  if (o != humans[i] && o.character != null)
                                    o.character!,
                              },
                              onPicked: (id) =>
                                  setState(() => humans[i].character = id),
                            ),
                          ],
                        ),
                      ),
                      if (humans.length > 1)
                        IconButton(
                          tooltip: 'شيل اللاعب',
                          onPressed: () => setState(() {
                            humans.removeAt(i).name.dispose();
                          }),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                ),
              if (humans.length < 15)
                TextButton.icon(
                  onPressed: () => setState(() => humans.add(_Human())),
                  icon: const Icon(Icons.add),
                  label: const Text('لاعب كمان'),
                ),
              Text(
                'البوتات بتكمّل لحد 15 (${15 - humans.length} بوت).',
                style: const TextStyle(color: CfColors.muted),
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
        CfButton('ابدأ الماتش', start),
      ],
    ),
  );
}

/// The judge (off or one of the playable judges) and the ending story.
class RoomSettingsPanel extends StatelessWidget {
  final bool judgeOn;
  final JudgeId judge;
  final StorySetting story;
  final ValueChanged<bool> onJudgeOn;
  final ValueChanged<JudgeId> onJudge;
  final ValueChanged<StorySetting> onStory;
  const RoomSettingsPanel({
    super.key,
    required this.judgeOn,
    required this.judge,
    required this.story,
    required this.onJudgeOn,
    required this.onJudge,
    required this.onStory,
  });

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PanelTitle('إعدادات الروم'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('القاضي'),
          subtitle: const Text(
            'من غيره: مفيش تلميح ولا «مسكتكم»',
            style: TextStyle(color: CfColors.muted),
          ),
          value: judgeOn,
          onChanged: onJudgeOn,
        ),
        if (judgeOn) ...[
          const Text('مين القاضي'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final j in JudgeId.playable)
                ChoiceChip(
                  label: Text(j.arabic),
                  selected: judge == j,
                  selectedColor: CfColors.red,
                  backgroundColor: CfColors.card,
                  showCheckmark: false,
                  onSelected: (_) => onJudge(j),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        const Text('حكاية الآخر'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final s in StorySetting.values)
              ChoiceChip(
                label: Text(s.arabic),
                selected: story == s,
                selectedColor: CfColors.red,
                backgroundColor: CfColors.card,
                showCheckmark: false,
                onSelected: (_) => onStory(s),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Shows the chosen character, or asks to pick one from the 60.
class CharacterButton extends StatelessWidget {
  final int? character;
  final Set<int> taken;
  final ValueChanged<int> onPicked;
  const CharacterButton({
    super.key,
    required this.character,
    required this.onPicked,
    this.taken = const {},
  });

  Future<void> _pick(BuildContext context) async {
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CfColors.black,
      builder: (_) => CharacterPicker(taken: taken),
    );
    if (id != null) onPicked(id);
  }

  @override
  Widget build(BuildContext context) {
    final c = character == null ? null : characterById(character!);
    return Material(
      color: CfColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: CfColors.edge),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _pick(context),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              if (c == null)
                const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.person_add, color: CfColors.softGold),
                )
              else
                Image.asset(c.portrait, width: 48, height: 48),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  c == null ? 'اختار شخصية' : '${c.name} · ${c.trade}',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              const Icon(Icons.chevron_left, color: CfColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The 60 characters; a character taken by another human is not offered.
class CharacterPicker extends StatelessWidget {
  final Set<int> taken;
  const CharacterPicker({super.key, required this.taken});

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.of(context).size.height * .8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text('اختار شخصيتك', style: titleStyle(size: 28)),
          ),
          Expanded(
            child: GridView.count(
              crossAxisCount: 4,
              childAspectRatio: .68,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (final c in characters)
                  if (!taken.contains(c.id))
                    InkWell(
                      key: ValueKey('char${c.id}'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.of(context).pop(c.id),
                      child: Column(
                        children: [
                          Image.asset(c.portrait, height: 64),
                          Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            c.trade,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: CfColors.muted,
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
