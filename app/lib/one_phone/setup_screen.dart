import 'dart:math';

import 'package:codefather_core/room.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'match_screen.dart';
import 'widgets.dart';

/// One-phone setup (G2): each human's real name and character, and the
/// room settings (judge on/off, which judge, ending story).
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

  Future<void> pickCharacter(_Human h) async {
    final taken = {
      for (final o in humans)
        if (o != h && o.character != null) o.character!,
    };
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CfColors.black,
      builder: (_) => CharacterPicker(taken: taken),
    );
    if (id != null) setState(() => h.character = id);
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('موبايل واحد')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'اللاعيبة',
          style: TextStyle(fontSize: 18, color: CfColors.gold),
        ),
        for (var i = 0; i < humans.length; i++)
          Card(
            color: CfColors.surface,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  InkWell(
                    onTap: () => pickCharacter(humans[i]),
                    child: humans[i].character == null
                        ? const CircleAvatar(
                            radius: 26,
                            child: Icon(Icons.person_add),
                          )
                        : Portrait(
                            characterById(humans[i].character!),
                            size: 52,
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          key: ValueKey('name$i'),
                          controller: humans[i].name,
                          decoration: const InputDecoration(
                            labelText: 'الاسم الحقيقي (بيظهر في الآخر)',
                          ),
                        ),
                        TextButton(
                          key: ValueKey('pick$i'),
                          onPressed: () => pickCharacter(humans[i]),
                          child: Text(
                            humans[i].character == null
                                ? 'اختار شخصية'
                                : characterById(humans[i].character!).name,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (humans.length > 1)
                    IconButton(
                      onPressed: () => setState(() {
                        humans.removeAt(i).name.dispose();
                      }),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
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
        const Divider(height: 32),
        SwitchListTile(
          title: const Text('القاضي'),
          subtitle: const Text('من غيره: مفيش تلميح ولا «مسكتكم»'),
          value: judgeOn,
          onChanged: (v) => setState(() => judgeOn = v),
        ),
        if (judgeOn)
          ListTile(
            title: const Text('مين القاضي'),
            trailing: DropdownButton<JudgeId>(
              value: judge,
              items: [
                for (final j in JudgeId.playable)
                  DropdownMenuItem(value: j, child: Text(j.arabic)),
              ],
              onChanged: (v) => setState(() => judge = v!),
            ),
          ),
        ListTile(
          title: const Text('حكاية الآخر'),
          trailing: DropdownButton<StorySetting>(
            value: story,
            items: [
              for (final s in StorySetting.values)
                DropdownMenuItem(value: s, child: Text(s.arabic)),
            ],
            onChanged: (v) => setState(() => story = v!),
          ),
        ),
        const SizedBox(height: 16),
        BigButton('ابدأ الماتش', start),
      ],
    ),
  );
}

/// The 60 characters; a character taken by another human is not offered.
class CharacterPicker extends StatelessWidget {
  final Set<int> taken;
  const CharacterPicker({super.key, required this.taken});

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.of(context).size.height * .8,
      child: GridView.count(
        crossAxisCount: 4,
        childAspectRatio: .7,
        padding: const EdgeInsets.all(12),
        children: [
          for (final c in characters)
            if (!taken.contains(c.id))
              InkWell(
                key: ValueKey('char${c.id}'),
                onTap: () => Navigator.of(context).pop(c.id),
                child: Column(
                  children: [
                    Portrait(c, size: 54),
                    Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                    Text(
                      c.trade,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: CfColors.muted,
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
