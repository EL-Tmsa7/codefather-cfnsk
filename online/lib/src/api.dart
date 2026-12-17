// The calls to the rooms database (supabase/migrations/..._rooms.sql).
import 'dart:convert';

import 'package:codefather_core/room.dart' show Json;
import 'package:supabase/supabase.dart';

/// Where a phone keeps its anonymous sign-in between visits, so it gets
/// back the same seat after a disconnect.
abstract interface class SessionStore {
  Future<String?> read();
  Future<void> write(String? value);
}

class MemoryStore implements SessionStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? v) async => value = v;
}

/// A room problem said to the player in Arabic.
String arabicError(Object e) {
  final s = e.toString();
  if (s.contains('no such room')) return 'مفيش روم بالكود ده.';
  if (s.contains('room full')) return 'الروم مليانة: 15 لاعب.';
  if (s.contains('room closed') || s.contains('room gone')) {
    return 'الماتش ده خلص أو اتلغى.';
  }
  if (s.contains('someone has not picked')) {
    return 'لسه في حد مختارش شخصيته.';
  }
  if (s.contains('23505') || s.contains('duplicate')) {
    return 'الشخصية دي حد تاني اختارها.';
  }
  if (s.contains('not the host')) return 'المضيف بس هو اللي يبدأ.';
  return 'حصلت مشكلة في الاتصال. جرّب تاني.';
}

class RoomInfo {
  final String id, code, status;
  String host;
  final Json settings;

  /// Null until the host starts the match.
  final DateTime? startedAt;
  RoomInfo(
    this.id,
    this.code,
    this.host,
    this.status,
    this.settings, [
    this.startedAt,
  ]);
  factory RoomInfo.from(Map j) => RoomInfo(
    j['id'] as String,
    j['code'] as String,
    j['host'] as String,
    j['status'] as String,
    Map<String, Object?>.from(j['settings'] as Map? ?? const {}),
    DateTime.tryParse(j['started_at'] as String? ?? ''),
  );
}

class LobbyPlayer {
  final String uid, name;
  final DateTime joinedAt;
  final bool late, picked;
  const LobbyPlayer(this.uid, this.name, this.joinedAt, this.late, this.picked);
  factory LobbyPlayer.from(Map j) => LobbyPlayer(
    j['uid'] as String,
    j['display_name'] as String,
    DateTime.parse(j['joined_at'] as String),
    j['late'] as bool,
    j['picked'] as bool,
  );
}

/// One phone's connection: an anonymous player id and the room calls.
class Cloud {
  final SupabaseClient db;
  Cloud(String url, String publishableKey)
    : db = SupabaseClient(url, publishableKey);

  String get uid => db.auth.currentUser!.id;

  /// Signs in without an account, keeping the same id on this phone.
  Future<String> signIn(SessionStore store) async {
    final saved = await store.read();
    if (saved != null) {
      try {
        await db.auth.recoverSession(saved);
      } catch (_) {
        await store.write(null);
      }
    }
    if (db.auth.currentSession == null) await db.auth.signInAnonymously();
    await store.write(jsonEncode(db.auth.currentSession!.toJson()));
    db.auth.onAuthStateChange.listen((s) {
      final session = s.session;
      if (session != null) store.write(jsonEncode(session.toJson()));
    });
    return uid;
  }

  Future<(String, String)> createRoom(String name, Json settings) async {
    final rows =
        await db.rpc(
              'create_room',
              params: {'p_name': name, 'p_settings': settings},
            )
            as List;
    final r = rows.first as Map;
    return (r['room_id'] as String, r['room_code'] as String);
  }

  Future<String> joinRoom(String code, String name) async =>
      await db.rpc('join_room', params: {'p_code': code, 'p_name': name})
          as String;

  /// Null when the room is gone: deleted after the match or by the
  /// clean-up (nothing is kept, 18 December).
  Future<RoomInfo?> room(String id) async {
    final r = await db.from('rooms').select().eq('id', id).maybeSingle();
    return r == null ? null : RoomInfo.from(r);
  }

  Future<List<LobbyPlayer>> players(String id) async => [
    for (final r
        in await db
            .from('room_players')
            .select()
            .eq('room_id', id)
            .order('joined_at', ascending: true))
      LobbyPlayer.from(r),
  ];

  Future<List<int>> taken(String id) async => [
    for (final x
        in await db.rpc('taken_characters', params: {'p_room': id}) as List)
      x as int,
  ];

  Future<int?> myPick(String id) async {
    final r = await db
        .from('room_picks')
        .select('character_id')
        .eq('room_id', id)
        .eq('uid', uid)
        .maybeSingle();
    return r?['character_id'] as int?;
  }

  /// All picks (the host only; the database hides them from the others).
  Future<Map<String, int>> picks(String id) async => {
    for (final r in await db.from('room_picks').select().eq('room_id', id))
      r['uid'] as String: r['character_id'] as int,
  };

  // Each call awaits its request: a database request is only sent when
  // awaited, so a call nobody awaited was never sent (the emoji, found on
  // Ahmed's phone, 12 December).

  Future<void> pick(String id, int character) async {
    await db.from('room_picks').upsert({
      'room_id': id,
      'uid': uid,
      'character_id': character,
    });
  }

  Future<void> leave(String id) async {
    await db.from('room_players').delete().eq('room_id', id).eq('uid', uid);
  }

  Future<void> start(String id) async {
    await db.rpc('start_room', params: {'p_room': id});
  }

  Future<bool> takeHost(String id, String oldHost) async =>
      await db.rpc('take_host', params: {'p_room': id, 'p_old': oldHost})
          as bool;

  Future<bool> cancel(String id) async =>
      await db.rpc('cancel_room', params: {'p_room': id}) as bool;

  Future<void> finish(String id) async {
    await db.rpc('finish_room', params: {'p_room': id});
  }

  /// The host deletes the ended room with everything in it.
  Future<bool> deleteRoom(String id) async =>
      await db.rpc('delete_room', params: {'p_room': id}) as bool;

  Future<void> react(String id, String emoji) async {
    await db.from('room_reactions').insert({'room_id': id, 'emoji': emoji});
  }

  Future<void> sendInput(String id, String kind, Json data) async {
    await db.from('room_inputs').insert({
      'room_id': id,
      'kind': kind,
      'data': data,
    });
  }

  Future<void> dispose() => db.dispose();
}
