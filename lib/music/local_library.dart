import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'music_prefs.dart';

enum LibrarySort { added, title, artist, duration, recentlyPlayed }

extension LibrarySortLabel on LibrarySort {
  String get label {
    switch (this) {
      case LibrarySort.added:
        return 'Recently added';
      case LibrarySort.title:
        return 'Title (A–Z)';
      case LibrarySort.artist:
        return 'Artist (A–Z)';
      case LibrarySort.duration:
        return 'Length';
      case LibrarySort.recentlyPlayed:
        return 'Recently played';
    }
  }
}

/// A song the user imported. The audio is a private copy inside the app's own
/// storage, so the library keeps working even if the original file moves.
class LocalTrack {
  LocalTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.file,
    required this.art,
    required this.addedAt,
    required this.sourceName,
    required this.sizeBytes,
    this.lastPlayedAt,
    this.playCount = 0,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  int durationMs;
  final String file; // file name inside the library folder
  final String art; // artwork file name ('' when none)
  final DateTime addedAt;
  final String sourceName; // the original file name, shown in details
  final int sizeBytes;
  DateTime? lastPlayedAt;
  int playCount;

  String get extension {
    final i = sourceName.lastIndexOf('.');
    return i > 0 ? sourceName.substring(i + 1).toUpperCase() : '';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
        'file': file,
        'art': art,
        'addedAt': addedAt.toIso8601String(),
        'sourceName': sourceName,
        'sizeBytes': sizeBytes,
        'lastPlayedAt': lastPlayedAt?.toIso8601String(),
        'playCount': playCount,
      };

  factory LocalTrack.fromMap(Map<String, dynamic> m) => LocalTrack(
        id: '${m['id']}',
        title: '${m['title'] ?? ''}',
        artist: '${m['artist'] ?? ''}',
        album: '${m['album'] ?? ''}',
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
        file: '${m['file'] ?? ''}',
        art: '${m['art'] ?? ''}',
        addedAt: DateTime.tryParse('${m['addedAt']}') ?? DateTime.now(),
        sourceName: '${m['sourceName'] ?? ''}',
        sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
        lastPlayedAt: DateTime.tryParse('${m['lastPlayedAt']}'),
        playCount: (m['playCount'] as num?)?.toInt() ?? 0,
      );
}

class ImportResult {
  int added = 0;
  int duplicates = 0;
  int failed = 0;
  final List<String> errors = [];

  String get summary {
    final parts = <String>[
      if (added > 0) 'Added $added song${added == 1 ? '' : 's'}',
      if (duplicates > 0) '$duplicates already in your library',
      if (failed > 0) '$failed could not be imported',
    ];
    return parts.isEmpty ? 'Nothing was imported.' : '${parts.join(' · ')}.';
  }
}

class _Meta {
  String title = '';
  String artist = '';
  String album = '';
  int durationMs = 0;
  String art = '';
}

/// The persistent "My Music" library (metadata in shared_preferences, audio
/// and artwork in the app's documents folder). Nothing is uploaded anywhere.
class LocalLibrary extends ChangeNotifier {
  LocalLibrary._();
  static final LocalLibrary instance = LocalLibrary._();

  static const String _kItems = 'music_local_library';

  List<LocalTrack> items = [];

  /// Files that failed to play (corrupted) or no longer exist on disk.
  final Set<String> broken = <String>{};
  final Set<String> missing = <String>{};

  late Directory _dir;
  late Directory _artDir;
  Future<void>? _ready;

  Future<void> init() => _ready ??= _init();

  Future<void> _init() async {
    final docs = await getApplicationDocumentsDirectory();
    _dir = Directory('${docs.path}/music_library');
    _artDir = Directory('${docs.path}/music_art');
    if (!await _dir.exists()) await _dir.create(recursive: true);
    if (!await _artDir.exists()) await _artDir.create(recursive: true);

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kItems);
    final loaded = <LocalTrack>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final d = json.decode(raw);
        if (d is List) {
          for (final e in d) {
            if (e is Map) loaded.add(LocalTrack.fromMap(Map<String, dynamic>.from(e)));
          }
        }
      } catch (_) {}
    }
    items = loaded;
    for (final t in items) {
      if (!File(pathOf(t)).existsSync()) missing.add(t.id);
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kItems, json.encode([for (final t in items) t.toMap()]));
  }

  String pathOf(LocalTrack t) => '${_dir.path}/${t.file}';
  String artPathOf(LocalTrack t) => t.art.isEmpty ? '' : '${_artDir.path}/${t.art}';

  LocalTrack? byId(String id) {
    for (final t in items) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// The form the player and the Music Hub use.
  MusicTrack trackOf(LocalTrack t) => MusicTrack(
        id: t.id,
        name: t.title,
        artistName: t.artist.isEmpty ? 'Unknown artist' : t.artist,
        albumName: t.album,
        image: artPathOf(t),
        duration: (t.durationMs / 1000).round(),
        localPath: pathOf(t),
      );

  bool isPlayable(String id) {
    final t = byId(id);
    return t != null && !missing.contains(id) && File(pathOf(t)).existsSync();
  }

  void markBroken(String id) {
    if (broken.add(id)) notifyListeners();
  }

  // ------------------------------------------------------------- import
  static String _name(String path) {
    final i = path.lastIndexOf(Platform.pathSeparator);
    return i >= 0 ? path.substring(i + 1) : path;
  }

  static String _ext(String name) {
    final i = name.lastIndexOf('.');
    if (i <= 0) return '';
    final e = name.substring(i + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,5}$').hasMatch(e) ? e : '';
  }

  static String _cleanTitle(String name) {
    final i = name.lastIndexOf('.');
    final base = i > 0 ? name.substring(0, i) : name;
    final t = base.replaceAll('_', ' ').trim();
    return t.isEmpty ? 'Untitled' : t;
  }

  Future<_Meta> _readMeta(File f, String id) async {
    final m = _Meta();
    try {
      // Read through `dynamic` so a minor API difference between versions of
      // the metadata package can never break the import: failures just fall
      // back to the file name.
      final dynamic raw = readMetadata(f, getImage: true);
      final dynamic md = raw is Future ? await raw : raw;
      String s(dynamic v) => v == null ? '' : '$v'.trim();
      m.title = s(md.title);
      m.artist = s(md.artist);
      m.album = s(md.album);
      final d = md.duration;
      if (d is Duration) m.durationMs = d.inMilliseconds;
      final pics = md.pictures;
      if (pics is List && pics.isNotEmpty) {
        final dynamic pic = pics.first;
        final bytes = pic.bytes;
        if (bytes is Uint8List && bytes.isNotEmpty) {
          final mime = '${pic.mimetype}'.toLowerCase();
          final name = '$id.${mime.contains('png') ? 'png' : 'jpg'}';
          await File('${_artDir.path}/$name').writeAsBytes(bytes, flush: true);
          m.art = name;
        }
      }
    } catch (_) {}
    return m;
  }

  /// Copies each picked file into the library. The originals are never
  /// modified or deleted (only the temporary copy made by the file picker).
  Future<ImportResult> importFiles(
    List<String> paths, {
    void Function(int done, int total)? onProgress,
  }) async {
    await init();
    final result = ImportResult();
    final tmp = (await getTemporaryDirectory()).path;
    var done = 0;
    for (final path in paths) {
      done++;
      onProgress?.call(done, paths.length);
      final name = _name(path);
      File? dest;
      try {
        final src = File(path);
        if (!await src.exists()) {
          result.failed++;
          result.errors.add('$name: file not found');
          continue;
        }
        final size = await src.length();
        if (size <= 0) {
          result.failed++;
          result.errors.add('$name: file is empty');
          continue;
        }
        if (items.any((t) => t.sourceName == name && t.sizeBytes == size)) {
          result.duplicates++;
          continue;
        }
        final id = 'local_${DateTime.now().microsecondsSinceEpoch}';
        final ext = _ext(name);
        final fileName = ext.isEmpty ? id : '$id.$ext';
        dest = File('${_dir.path}/$fileName');
        await src.copy(dest.path);
        final meta = await _readMeta(dest, id);
        items.add(LocalTrack(
          id: id,
          title: meta.title.isEmpty ? _cleanTitle(name) : meta.title,
          artist: meta.artist,
          album: meta.album,
          durationMs: meta.durationMs,
          file: fileName,
          art: meta.art,
          addedAt: DateTime.now(),
          sourceName: name,
          sizeBytes: size,
        ));
        result.added++;
        if (path.startsWith(tmp)) {
          try {
            await src.delete(); // only the picker's cache copy
          } catch (_) {}
        }
      } catch (_) {
        result.failed++;
        result.errors.add('$name: could not be imported');
        try {
          if (dest != null && await dest.exists()) await dest.delete();
        } catch (_) {}
      }
      await Future<void>.delayed(Duration.zero); // keep the UI responsive
    }
    await _save();
    notifyListeners();
    return result;
  }

  /// Removes the song from Tracify. The original file you picked is untouched;
  /// only Tracify's own imported copy is deleted to free space.
  Future<void> remove(String id) async {
    final i = items.indexWhere((t) => t.id == id);
    if (i < 0) return;
    final t = items.removeAt(i);
    broken.remove(id);
    missing.remove(id);
    notifyListeners();
    try {
      final f = File(pathOf(t));
      if (await f.exists()) await f.delete();
      if (t.art.isNotEmpty) {
        final a = File(artPathOf(t));
        if (await a.exists()) await a.delete();
      }
    } catch (_) {}
    await MusicPrefs.instance.forget(id);
    await _save();
  }

  void markPlayed(String id) {
    final t = byId(id);
    if (t == null) return;
    t.lastPlayedAt = DateTime.now();
    t.playCount++;
    unawaited(_save());
    notifyListeners();
  }

  /// The player learns real lengths for files whose tags had none.
  void updateDuration(String id, Duration d) {
    final t = byId(id);
    if (t == null || d.inMilliseconds <= 0) return;
    if ((t.durationMs - d.inMilliseconds).abs() < 1500) return;
    t.durationMs = d.inMilliseconds;
    unawaited(_save());
    notifyListeners();
  }

  List<LocalTrack> sorted(
    LibrarySort sort, {
    String query = '',
    bool favoritesOnly = false,
  }) {
    final q = query.trim().toLowerCase();
    final fav = MusicPrefs.instance;
    final list = items.where((t) {
      if (favoritesOnly && !fav.isFavorite(t.id)) return false;
      if (q.isEmpty) return true;
      return t.title.toLowerCase().contains(q) ||
          t.artist.toLowerCase().contains(q) ||
          t.album.toLowerCase().contains(q);
    }).toList();
    int byText(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    switch (sort) {
      case LibrarySort.added:
        list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      case LibrarySort.title:
        list.sort((a, b) => byText(a.title, b.title));
      case LibrarySort.artist:
        list.sort((a, b) {
          final c = byText(a.artist, b.artist);
          return c != 0 ? c : byText(a.title, b.title);
        });
      case LibrarySort.duration:
        list.sort((a, b) => a.durationMs.compareTo(b.durationMs));
      case LibrarySort.recentlyPlayed:
        list.sort((a, b) {
          final x = a.lastPlayedAt;
          final y = b.lastPlayedAt;
          if (x == null && y == null) return 0;
          if (x == null) return 1;
          if (y == null) return -1;
          return y.compareTo(x);
        });
    }
    return list;
  }
}
