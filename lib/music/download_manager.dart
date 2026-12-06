import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/store.dart';
import 'jamendo_api.dart';
import 'models.dart';

enum DlState { queued, downloading, paused, completed, failed, unavailable }

class DownloadItem {
  DownloadItem({required this.track, required this.filePath});
  MusicTrack track;
  final String filePath;
  DlState state = DlState.queued;
  int received = 0;
  int total = 0;
  int bytes = 0; // final size on disk once completed
  String? error;
  bool single = false; // downloaded on its own
  List<String> owners = []; // collection keys that include this track
  int addedAt = DateTime.now().millisecondsSinceEpoch;

  double get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : 0;
  bool get active => state == DlState.queued || state == DlState.downloading;

  Map<String, dynamic> toMap() => {
        'track': track.toMap(),
        'file': filePath,
        'state': state.name,
        'received': received,
        'total': total,
        'bytes': bytes,
        'error': error,
        'single': single,
        'owners': owners,
        'addedAt': addedAt,
      };
}

class DlCollection {
  DlCollection({
    required this.kind,
    required this.id,
    required this.name,
    required this.image,
    required this.tracks,
  });
  final String kind; // 'album' | 'playlist'
  final String id;
  final String name;
  final String image;
  final List<MusicTrack> tracks;
  int addedAt = DateTime.now().millisecondsSinceEpoch;
  String get key => '${kind}_$id';

  Map<String, dynamic> toMap() => {
        'kind': kind,
        'id': id,
        'name': name,
        'image': image,
        'addedAt': addedAt,
        'tracks': [for (final t in tracks) t.toMap()],
      };
}

class CollectionStatus {
  CollectionStatus({
    required this.total,
    required this.done,
    required this.active,
    required this.paused,
    required this.failed,
    required this.unavailable,
    required this.bytes,
  });
  final int total, done, active, paused, failed, unavailable, bytes;

  /// Only true when EVERY track is on the device.
  bool get complete => total > 0 && done == total;
  int get downloadable => total - unavailable;
  int get missing => downloadable - done;
  bool get busy => active > 0;
}

class DownloadManager extends ChangeNotifier {
  DownloadManager._();
  static final DownloadManager instance = DownloadManager._();

  static const String _kItems = 'music_dl_tracks';
  static const String _kCollections = 'music_dl_collections';
  static const String _kWifiOnly = 'music_wifi_only';
  static const int _maxParallel = 2;

  // Deliberately NOT part of BackupService: the audio files are not in the
  // backup, so restoring these records elsewhere would point at missing files.

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 60),
  ));
  final Map<String, DownloadItem> items = {};
  final Map<String, DlCollection> collections = {};
  final Map<String, CancelToken> _tokens = {};
  late Directory _dir;
  bool wifiOnly = false;
  Future<void>? _ready;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> init() => _ready ??= _init();

  Future<void> _init() async {
    final docs = await getApplicationDocumentsDirectory();
    _dir = Directory('${docs.path}/music');
    if (!await _dir.exists()) await _dir.create(recursive: true);
    final prefs = await SharedPreferences.getInstance();
    wifiOnly = prefs.getBool(_kWifiOnly) ?? false;

    for (final m in await Store.loadList(_kItems)) {
      try {
        final track = MusicTrack.fromMap(Map<String, dynamic>.from(m['track'] as Map));
        final it = DownloadItem(track: track, filePath: '${m['file']}');
        it.state = DlState.values.firstWhere(
          (s) => s.name == '${m['state']}',
          orElse: () => DlState.failed,
        );
        it.received = (m['received'] as num?)?.toInt() ?? 0;
        it.total = (m['total'] as num?)?.toInt() ?? 0;
        it.bytes = (m['bytes'] as num?)?.toInt() ?? 0;
        it.error = m['error'] as String?;
        it.single = m['single'] == true;
        it.owners = [for (final o in (m['owners'] as List? ?? const [])) '$o'];
        it.addedAt = (m['addedAt'] as num?)?.toInt() ?? it.addedAt;
        // App was closed mid-download: keep the .part file, wait for Resume.
        if (it.state == DlState.downloading || it.state == DlState.queued) {
          it.state = DlState.paused;
          it.error = 'Interrupted — tap Resume';
        }
        if (it.state == DlState.completed && !File(it.filePath).existsSync()) {
          continue; // file vanished (cleared by the user): drop the record
        }
        items[track.id] = it;
      } catch (_) {/* skip corrupt record */}
    }
    for (final m in await Store.loadList(_kCollections)) {
      try {
        final c = DlCollection(
          kind: '${m['kind']}',
          id: '${m['id']}',
          name: '${m['name']}',
          image: '${m['image'] ?? ''}',
          tracks: [
            for (final t in (m['tracks'] as List? ?? const []))
              MusicTrack.fromMap(Map<String, dynamic>.from(t as Map)),
          ],
        );
        c.addedAt = (m['addedAt'] as num?)?.toInt() ?? c.addedAt;
        collections[c.key] = c;
      } catch (_) {}
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- queries

  String? localPath(String trackId) {
    final it = items[trackId];
    if (it == null || it.state != DlState.completed) return null;
    return File(it.filePath).existsSync() ? it.filePath : null;
  }

  List<DownloadItem> get completed =>
      items.values.where((i) => i.state == DlState.completed).toList()
        ..sort((a, b) => b.addedAt.compareTo(a.addedAt));

  /// Bytes used on disk by finished files plus partial downloads.
  int get totalBytes => items.values.fold(
      0, (s, i) => s + (i.state == DlState.completed ? i.bytes : i.received));

  CollectionStatus statusOf(DlCollection c) {
    var done = 0, active = 0, paused = 0, failed = 0, unavailable = 0, bytes = 0;
    for (final t in c.tracks) {
      final it = items[t.id];
      if (it?.state == DlState.completed) {
        done++;
        bytes += it!.bytes;
      } else if (it?.state == DlState.unavailable || (it == null && !t.canDownload)) {
        unavailable++;
      } else if (it == null) {
        // downloadable but not started
      } else if (it.active) {
        active++;
      } else if (it.state == DlState.paused) {
        paused++;
      } else if (it.state == DlState.failed) {
        failed++;
      }
    }
    return CollectionStatus(
      total: c.tracks.length,
      done: done,
      active: active,
      paused: paused,
      failed: failed,
      unavailable: unavailable,
      bytes: bytes,
    );
  }

  /// Tracks of a collection that are on the device, in playlist order.
  List<MusicTrack> downloadedTracksOf(DlCollection c) => [
        for (final t in c.tracks)
          if (localPath(t.id) != null) t,
      ];

  // --------------------------------------------------------------- settings

  Future<void> setWifiOnly(bool v) async {
    wifiOnly = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kWifiOnly, v);
    notifyListeners();
  }

  Future<bool> isOnWifi() async {
    final r = await Connectivity().checkConnectivity();
    return r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet);
  }

  Future<bool> isOnline() async {
    final r = await Connectivity().checkConnectivity();
    return r.any((e) => e != ConnectivityResult.none);
  }

  // ------------------------------------------------------------ single track

  Future<void> download(MusicTrack t) async {
    await init();
    if (!t.canDownload) return;
    _enqueue(t, owner: null);
    await _persist();
    _pump();
  }

  void _enqueue(MusicTrack t, {required String? owner}) {
    var it = items[t.id];
    if (it == null) {
      it = DownloadItem(track: t, filePath: '${_dir.path}/${t.id}.mp3');
      items[t.id] = it;
    } else if (it.state != DlState.completed && it.state != DlState.downloading) {
      it.state = DlState.queued;
      it.error = null;
      if (t.canDownload) it.track = t;
    }
    if (owner == null) {
      it.single = true;
    } else if (!it.owners.contains(owner)) {
      it.owners.add(owner);
    }
    _notify(force: true);
  }

  void pause(String id) {
    final it = items[id];
    if (it == null || !it.active) return;
    it.state = DlState.paused;
    it.error = null;
    _tokens.remove(id)?.cancel('paused');
    _persist();
    _notify(force: true);
    _pump();
  }

  void resume(String id) {
    final it = items[id];
    if (it == null) return;
    if (it.state == DlState.paused || it.state == DlState.failed) {
      it.state = DlState.queued;
      it.error = null;
      _persist();
      _notify(force: true);
      _pump();
    }
  }

  void retry(String id) => resume(id);

  /// Stop and forget an unfinished download (and its partial file).
  Future<void> cancel(String id) async {
    final it = items[id];
    if (it == null || it.state == DlState.completed) return;
    _tokens.remove(id)?.cancel('canceled');
    await _deleteFiles(it);
    items.remove(id);
    await _persist();
    _notify(force: true);
    _pump();
  }

  Future<void> deleteTrack(String id) async {
    final it = items[id];
    if (it == null) return;
    _tokens.remove(id)?.cancel('deleted');
    await _deleteFiles(it);
    items.remove(id);
    await _persist();
    _notify(force: true);
  }

  // ------------------------------------------------------------ collections

  Future<void> downloadCollection({
    required String kind,
    required String id,
    required String name,
    required String image,
    required List<MusicTrack> tracks,
  }) async {
    await init();
    final c = DlCollection(kind: kind, id: id, name: name, image: image, tracks: tracks);
    final existing = collections[c.key];
    if (existing != null) c.addedAt = existing.addedAt;
    collections[c.key] = c;
    for (final t in tracks) {
      if (t.canDownload) _enqueue(t, owner: c.key);
    }
    await _persist();
    _pump();
  }

  /// Resume / "download only missing tracks": skips tracks already on device
  /// and tracks the artist no longer allows.
  Future<void> resumeCollection(String key) async {
    final c = collections[key];
    if (c == null) return;
    for (final t in c.tracks) {
      final it = items[t.id];
      if (it?.state == DlState.completed || it?.state == DlState.unavailable) continue;
      if (it == null && !t.canDownload) continue;
      _enqueue(t, owner: key);
    }
    await _persist();
    _pump();
  }

  void pauseCollection(String key) {
    final c = collections[key];
    if (c == null) return;
    for (final t in c.tracks) {
      final it = items[t.id];
      if (it != null && it.active) pause(t.id);
    }
  }

  /// Cancels unfinished tracks; keeps what already downloaded.
  Future<void> cancelCollection(String key) async {
    final c = collections[key];
    if (c == null) return;
    for (final t in c.tracks) {
      final it = items[t.id];
      if (it == null || it.state == DlState.completed) continue;
      it.owners.remove(key);
      if (it.owners.isEmpty && !it.single) {
        _tokens.remove(t.id)?.cancel('canceled');
        await _deleteFiles(it);
        items.remove(t.id);
      }
    }
    if (downloadedTracksOf(c).isEmpty) collections.remove(key);
    await _persist();
    _notify(force: true);
    _pump();
  }

  Future<void> deleteCollection(String key) async {
    final c = collections[key];
    if (c == null) return;
    for (final t in c.tracks) {
      final it = items[t.id];
      if (it == null) continue;
      it.owners.remove(key);
      if (it.owners.isEmpty && !it.single) {
        _tokens.remove(t.id)?.cancel('deleted');
        await _deleteFiles(it);
        items.remove(t.id);
      }
    }
    collections.remove(key);
    await _persist();
    _notify(force: true);
    _pump();
  }

  // ---------------------------------------------------------------- engine

  void _pump() {
    final running = items.values.where((i) => i.state == DlState.downloading).length;
    var slots = _maxParallel - running;
    if (slots <= 0) return;
    for (final it in items.values.toList()) {
      if (slots <= 0) break;
      if (it.state == DlState.queued && !_tokens.containsKey(it.track.id)) {
        slots--;
        unawaited(_run(it));
      }
    }
  }

  Future<void> _run(DownloadItem it) async {
    final id = it.track.id;
    it.state = DlState.downloading;
    it.error = null;
    final token = CancelToken();
    _tokens[id] = token;
    _notify(force: true);

    final part = File('${it.filePath}.part');
    IOSink? sink;
    try {
      // 1. connectivity / Wi-Fi-only
      final r = await Connectivity().checkConnectivity();
      if (r.every((e) => e == ConnectivityResult.none)) {
        throw _Stop(DlState.failed, 'No internet connection.');
      }
      if (wifiOnly && !(r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet))) {
        throw _Stop(DlState.paused, 'Waiting for Wi-Fi (Wi-Fi-only is on).');
      }

      // 2. re-check permission: artists can withdraw download rights
      final fresh = await JamendoApi.instance.trackById(id);
      if (fresh == null || !fresh.canDownload) {
        throw _Stop(DlState.unavailable, 'The artist no longer allows downloads of this track.');
      }
      it.track = fresh;
      if (token.isCancelled) return;

      // 3. download (resume from the .part file when the server supports it)
      var start = await part.exists() ? await part.length() : 0;
      final resp = await _dio.get<ResponseBody>(
        fresh.downloadUrl,
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: true,
          headers: start > 0 ? {'Range': 'bytes=$start-'} : null,
          validateStatus: (s) => s != null && s < 400,
        ),
      );
      final append = resp.statusCode == 206;
      if (!append) start = 0; // server ignored Range: restart from zero
      final len = int.tryParse(resp.headers.value(Headers.contentLengthHeader) ?? '') ?? 0;
      it.total = len > 0 ? len + start : 0;
      it.received = start;

      sink = part.openWrite(mode: append ? FileMode.append : FileMode.write);
      await for (final chunk in resp.data!.stream) {
        sink.add(chunk);
        it.received += chunk.length;
        _notify();
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (it.total > 0 && it.received < it.total) {
        throw _Stop(DlState.failed, 'Download interrupted — tap Retry.');
      }
      final dest = File(it.filePath);
      if (await dest.exists()) await dest.delete();
      await part.rename(dest.path);
      it.bytes = await dest.length();
      it.received = it.bytes;
      it.total = it.bytes;
      it.state = DlState.completed;
      it.error = null;
    } on _Stop catch (s) {
      it.state = s.state;
      it.error = s.message;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        // pause()/cancel()/delete already set the state; nothing to do.
      } else if (e.response?.statusCode == 416 && await part.exists()) {
        // Range already satisfied: the .part file is the whole file.
        try {
          final dest = File(it.filePath);
          if (await dest.exists()) await dest.delete();
          await part.rename(dest.path);
          it.bytes = await dest.length();
          it.state = DlState.completed;
        } catch (_) {
          it.state = DlState.failed;
          it.error = 'Could not finish the file.';
        }
      } else {
        it.state = DlState.failed;
        it.error = friendlyError(e);
      }
    } on FileSystemException catch (e) {
      it.state = DlState.failed;
      // errno 28 = ENOSPC on Android/Linux
      it.error = e.osError?.errorCode == 28
          ? 'Not enough storage space on this device.'
          : 'Could not write the file (${e.osError?.message ?? e.message}).';
    } catch (e) {
      it.state = DlState.failed;
      it.error = friendlyError(e);
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      _tokens.remove(id);
      await _persist();
      _notify(force: true);
      _pump();
    }
  }

  Future<void> _deleteFiles(DownloadItem it) async {
    for (final p in [it.filePath, '${it.filePath}.part']) {
      try {
        final f = File(p);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> _persist() async {
    await Store.saveList(_kItems, [for (final i in items.values) i.toMap()]);
    await Store.saveList(_kCollections, [for (final c in collections.values) c.toMap()]);
  }

  void _notify({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastNotify).inMilliseconds < 200) return;
    _lastNotify = now;
    notifyListeners();
  }
}

class _Stop implements Exception {
  _Stop(this.state, this.message);
  final DlState state;
  final String message;
}
