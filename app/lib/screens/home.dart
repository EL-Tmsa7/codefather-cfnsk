import 'package:flutter/material.dart';

import '../one_phone/setup_screen.dart';
import '../theme.dart';
import 'experiments.dart';

/// Temporary home (G1). The final screen follows screens/01_home in G3.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void soon() => ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('قريبًا')));
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/images/gate.jpg', fit: BoxFit.cover),
          Container(color: CfColors.black.withValues(alpha: .55)),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const SizedBox(height: 32),
                  Image.asset('assets/images/logo.png', height: 180),
                  const SizedBox(height: 12),
                  const Text(
                    'Codefather',
                    style: TextStyle(
                      fontSize: 40,
                      color: CfColors.gold,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 40),
                  _MenuButton('اعمل روم', soon),
                  _MenuButton('ادخل روم', soon),
                  _MenuButton(
                    'العب على موبايل واحد',
                    () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SetupScreen()),
                    ),
                  ),
                  _MenuButton(
                    'التجارب',
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ExperimentsScreen(),
                      ),
                    ),
                  ),
                  _MenuButton('الإعدادات', soon),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  const _MenuButton(this.label, this.onPressed);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: onPressed,
        child: Text(label, style: const TextStyle(fontSize: 18)),
      ),
    ),
  );
}
