import 'package:codefather_online/codefather_online.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The connection of this phone to the rooms server (Goal G4).
///
/// The server address and its publishable key come from the build:
/// `flutter build web --dart-define-from-file=.env` with SUPABASE_URL and
/// SUPABASE_KEY in the local `.env` (never committed; Ahmed fills it for
/// the cloud project). Without them the app uses the local server that
/// `npx supabase start` runs on this computer (its key is the same on
/// every computer and is not a secret).
class Hub {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'http://127.0.0.1:54321',
  );
  static const key = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
  );

  /// Test builds only (`--dart-define=CF_TEST_SEED=n`): the host deals
  /// the match from this seed, to reach a rare moment on purpose. 0 (the
  /// default) means a random deal, as in every real room.
  static const testSeed = int.fromEnvironment('CF_TEST_SEED');

  static Cloud? _cloud;
  static Future<Cloud>? _signing;

  /// Signed in once per app start; the same player id comes back on this
  /// phone, so a dropped player gets his seat back.
  static Future<Cloud> cloud() {
    final c = _cloud;
    if (c != null) return Future.value(c);
    return _signing ??= () async {
      final cloud = Cloud(url, key);
      try {
        await cloud.signIn(_PrefsStore());
      } catch (e) {
        // A failed sign-in must not leave its connection ticking (found
        // by the screens test, 18 December).
        _signing = null;
        await cloud.dispose();
        rethrow;
      }
      return _cloud = cloud;
    }();
  }

  static const _lastRoom = 'cf_last_room';

  /// The last room this phone was in, to come back to it.
  /// The last room's code as the home screen shows it (null: none).
  static final lastRoomCode = ValueNotifier<String?>(null);

  static Future<String?> lastRoom() async {
    final c = (await SharedPreferences.getInstance()).getString(_lastRoom);
    lastRoomCode.value = c;
    return c;
  }

  static Future<void> rememberRoom(String? code) async {
    lastRoomCode.value = code;
    final p = await SharedPreferences.getInstance();
    if (code == null) {
      await p.remove(_lastRoom);
    } else {
      await p.setString(_lastRoom, code);
    }
  }
}

class _PrefsStore implements SessionStore {
  static const _key = 'cf_session';
  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);
  @override
  Future<void> write(String? value) async {
    final p = await SharedPreferences.getInstance();
    if (value == null) {
      await p.remove(_key);
    } else {
      await p.setString(_key, value);
    }
  }
}
