import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Favorites, recently played and the saved playback state. Works for both
/// Jamendo tracks and imported songs. Everything is stored on the device.
class MusicPrefs extends ChangeNotifier {
  MusicPrefs._();
  static final MusicPrefs instance = MusicPrefs._();

  static const String _kFav = 'music_favorites';
  static const String _kRecent = 'music_recents';
  static const String _kState = 'music_player_state';
  static const int maxRecents = 30;

  List<MusicTrack> favorites = [];
  List<MusicTrack> recents = [];
  Future<void>? _ready;

  Future<void> init() => _ready ??= _load();

  Future<List<MusicTrack>> _read(SharedPreferences p, String key) async {
    final raw = p.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final d = json.decode(raw);
      if (d is! List) return [];
      return [
        for (final e in d)
          if (e is Map) MusicTrack.fromMap(Map<String, dynamic>.from(e)),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    favorites = await _read(p, _kFav);
    recents = await _read(p, _kRecent);
    notifyListeners();
  }

  Future<void> _write(String key, List<MusicTrack> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(key, json.encode([for (final t in list) t.toMap()]));
  }

  bool isFavorite(String id) => favorites.any((t) => t.id == id);

  Future<void> toggleFavorite(MusicTrack t) async {
    await init();
    if (isFavorite(t.id)) {
      favorites = favorites.where((e) => e.id != t.id).toList();
    } else {
      favorites = [t, ...favorites];
    }
    notifyListeners();
    await _write(_kFav, favorites);
  }

  Future<void> addRecent(MusicTrack t) async {
    await init();
    recents = [t, ...recents.where((e) => e.id != t.id)];
    if (recents.length > maxRecents) recents = recents.sublist(0, maxRecents);
    notifyListeners();
    await _write(_kRecent, recents);
  }

  Future<void> clearRecents() async {
    await init();
    recents = [];
    notifyListeners();
    await _write(_kRecent, recents);
  }

  /// Used when an imported song is removed from the library.
  Future<void> forget(String id) async {
    await init();
    favorites = favorites.where((e) => e.id != id).toList();
    recents = recents.where((e) => e.id != id).toList();
    notifyListeners();
    await _write(_kFav, favorites);
    await _write(_kRecent, recents);
  }

  // ---- playback state (queue, position, shuffle, repeat) ----
  Future<void> saveState(Map<String, dynamic> state) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kState, json.encode(state));
  }

  Future<Map<String, dynamic>?> loadState() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kState);
    if (raw == null || raw.isEmpty) return null;
    try {
      final d = json.decode(raw);
      return d is Map ? Map<String, dynamic>.from(d) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearState() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_kState);
  }
}
