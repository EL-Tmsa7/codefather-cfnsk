import 'package:flutter/material.dart';

import '../audio/sound.dart';
import '../theme.dart';
import '../ui/kit.dart';
import 'online_screens.dart';

/// Settings: the sound (the same switch as the sound button), and a look
/// at the screens that only appear in online rooms (Goal G4), so every
/// screen can be reached and checked now.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void go(Widget w) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return CfPage(
      title: 'الإعدادات',
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Panel(
            child: ListenableBuilder(
              listenable: Sound.instance,
              builder: (context, _) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('الصوت', style: TextStyle(fontSize: 18)),
                subtitle: const Text(
                  'الراوي والقاضي وصوت القرية والمؤثرات. الاهتزاز شغال على طول.',
                  style: TextStyle(color: CfColors.muted),
                ),
                value: !Sound.instance.muted,
                onChanged: (on) => Sound.instance.setMuted(!on),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PanelTitle('شاشات الأونلاين (شكل بس)'),
                const Text(
                  'الشاشات دي بتظهر في الرومات الأونلاين، واللعب الأونلاين لسه بيتعمل في المرحلة الجاية.',
                  style: TextStyle(color: CfColors.muted),
                ),
                const SizedBox(height: 8),
                CfButton(
                  'المتفرج',
                  () => go(const SpectatorScreen()),
                  outlined: true,
                ),
                CfButton(
                  'النت فصل',
                  () => go(const ConnectionLostScreen()),
                  outlined: true,
                ),
                CfButton(
                  'الماتش اتلغى',
                  () => go(const ConnectionLostScreen(cancelled: true)),
                  outlined: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'الخطوط من Google Fonts برخصة مفتوحة، والأصوات من freesound برخصة CC0.',
            textAlign: TextAlign.center,
            style: TextStyle(color: CfColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
