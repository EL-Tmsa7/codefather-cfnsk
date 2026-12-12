import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// All sound of the app (Goal G3): the background loop (village by day,
/// owl or crickets by night), short effects, and the narrator and judge
/// voices played clip after clip so a sentence and a name join (D2).
///
/// One sound button mutes everything and is remembered (DECISIONS "Goal G3
/// questions"). Vibration (د-13: a death and «مسكتكم») is not sound, so it
/// still works when muted.
///
/// Widget tests use [Sound.silent], which never touches the audio plugin.
class Sound extends ChangeNotifier {
  Sound._(this.silent);

  /// The app's sound. Tests replace it with [Sound.silent].
  static Sound instance = Sound._(false);
  factory Sound.silent() => Sound._(true);

  final bool silent;
  bool muted = false;
  static const _mutedKey = 'muted';
  static const _openedKey = 'opened_before';

  AudioPlayer? _loop, _voice;
  String? _loopAsset;
  double _loopVolume = .3;
  final _clips = <String>[];
  bool _speaking = false;

  /// Clips said so far, in order (read by tests and the evidence log).
  final said = <String>[];

  /// Effects played so far, in order.
  final effects = <String>[];

  /// Reads the saved mute choice and prepares the players. Players mix with
  /// each other instead of taking the audio focus from one another.
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      muted = prefs.getBool(_mutedKey) ?? false;
    } catch (_) {
      // No saved choice (tests without the plugin): sound stays on.
    }
    if (silent) return;
    await AudioPlayer.global.setAudioContext(
      AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
    );
    _loop = AudioPlayer()..setReleaseMode(ReleaseMode.loop);
    _voice = AudioPlayer();
    _voice!.onPlayerComplete.listen((_) => _next());
  }

  /// True only the first time the app is ever opened (the special narrator
  /// line, DECISIONS "Narrator voice moments").
  Future<bool> firstOpening() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getBool(_openedKey) ?? false;
      if (!before) await prefs.setBool(_openedKey, true);
      return !before;
    } catch (_) {
      return false;
    }
  }

  static String _source(String asset) =>
      asset.startsWith('assets/') ? asset.substring(7) : asset;

  /// The background loop; null stops it. The same asset keeps playing.
  Future<void> background(String? asset, {double volume = .3}) async {
    if (asset == _loopAsset) return;
    _loopAsset = asset;
    _loopVolume = volume;
    final p = _loop;
    if (p == null) return;
    await p.stop();
    if (asset != null && !muted) {
      await p.play(AssetSource(_source(asset)), volume: volume);
    }
  }

  String? get backgroundAsset => _loopAsset;

  /// A short effect over everything else.
  void effect(String asset, {double volume = .9}) {
    effects.add(asset);
    if (muted || silent) return;
    final p = AudioPlayer();
    p.onPlayerComplete.first.then((_) => p.dispose());
    p.play(AssetSource(_source(asset)), volume: volume);
  }

  /// Narrator or judge clips, joined. A long backlog is cut so the voice
  /// never talks about something the screen left long ago.
  void say(List<String> clips) {
    if (clips.isEmpty) return;
    said.addAll(clips);
    if (muted || silent) return;
    _clips.addAll(clips);
    while (_clips.length > 8) {
      _clips.removeAt(0);
    }
    if (!_speaking) _next();
  }

  void _next() {
    final p = _voice;
    if (p == null || _clips.isEmpty || muted) {
      _speaking = false;
      return;
    }
    _speaking = true;
    p.play(AssetSource(_source(_clips.removeAt(0))));
  }

  /// True while the narrator or the judge is speaking (or has clips
  /// waiting); the match screen waits for it (Ahmed, 12 December).
  bool get speaking => _speaking && !muted && !silent;

  /// Stops the voice and forgets what was waiting.
  void hush() {
    _clips.clear();
    _speaking = false;
    _voice?.stop();
  }

  Future<void> setMuted(bool value) async {
    muted = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_mutedKey, value);
    } catch (_) {}
    if (silent) return;
    if (value) {
      hush();
      await _loop?.stop();
    } else if (_loopAsset != null) {
      await _loop?.play(AssetSource(_source(_loopAsset!)), volume: _loopVolume);
    }
  }

  /// Three strong pulses (a death, «مسكتكم»).
  int vibrations = 0;
  void vibrate() {
    vibrations++;
    if (silent) return;
    for (var i = 0; i < 3; i++) {
      Timer(Duration(milliseconds: 220 * i), HapticFeedback.vibrate);
    }
  }

  // ------------------------------------------------------------ assets

  static const village = 'assets/sounds/village_ambience.ogg';
  static const owl = 'assets/sounds/night_fall.mp3';
  static const crickets = 'assets/sounds/night_fall_crickets.ogg';
  static const rooster = 'assets/sounds/rooster.mp3';
  static const gate = 'assets/sounds/gate_close.mp3';
  static const gotcha = 'assets/sounds/gotcha_sting.mp3';
  static const voteReveal = 'assets/sounds/vote_reveal.mp3';
  static const knives = [
    'assets/sounds/knife_01.mp3',
    'assets/sounds/knife_02.mp3',
  ];

  /// The village loop is a loud dark ambience, the crickets file is very
  /// quiet (about -47 dB, measured on the file): their volumes differ.
  static double volumeOf(String asset) => switch (asset) {
    village => .22,
    crickets => 1,
    owl => .45,
    _ => .3,
  };

  final _rng = Random();

  /// One of the two night sounds at random each night (Ahmed's idea).
  String nightLoop() => _rng.nextBool() ? owl : crickets;
  String knife() => knives[_rng.nextInt(knives.length)];
}
