import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:permission_handler/permission_handler.dart';

import 'download_manager.dart';
import 'local_library.dart';
import 'models.dart';
import 'music_prefs.dart';

/// One player for the whole app: Jamendo streams, downloaded Jamendo tracks
/// and imported songs all go through here, so the lock-screen / notification
/// controls always describe what is really playing.
///
/// The whole queue is handed to just_audio as a playlist. That lets Android's
/// media session offer working Previous / Next buttons, and gives shuffle and
/// repeat for free. A downloaded file is always preferred over streaming.
class MusicPlayerService extends ChangeNotifier {
  MusicPlayerService._() {
    _bind();
  }
  static final MusicPlayerService instance = MusicPlayerService._();

  final AudioPlayer player = AudioPlayer(handleInterruptions: true);

  /// The queue in its original order (matches the player's playlist).
  List<MusicTrack> queue = [];
  int index = -1;
  String? error;

  bool _restored = false;
  bool _askedNotificationPermission = false;
  int _failures = 0;
  String? _lastRecorded;
  Timer? _saveTimer;
  Timer? _ticker;

  MusicTrack? get current => index >= 0 && index < queue.length ? queue[index] : null;
  bool get playing => player.playing;
  bool get shuffleOn => player.shuffleModeEnabled;
  LoopMode get loopMode => player.loopMode;

  // ------------------------------------------------------------ wiring
  void _bind() {
    player.playingStream.listen((p) {
      if (p) {
        _recordPlay();
        _ticker ??= Timer.periodic(const Duration(seconds: 15), (_) => _saveSoon());
      } else {
        _ticker?.cancel();
        _ticker = null;
        _saveSoon();
      }
      notifyListeners();
    });
    player.currentIndexStream.listen(_onIndex);
    player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed) unawaited(_onCompleted());
      if (s == ProcessingState.ready) _failures = 0;
      notifyListeners();
    });
    player.durationStream.listen(_onDuration);
    player.shuffleModeEnabledStream.listen((_) {
      notifyListeners();
      _saveSoon();
    });
    player.loopModeStream.listen((_) {
      notifyListeners();
      _saveSoon();
    });
    player.errorStream.listen((e) => unawaited(_onError(e)));
  }

  void _onIndex(int? i) {
    if (i == null || i < 0 || i >= queue.length) return;
    if (i != index) {
      index = i;
      error = null;
      notifyListeners();
    }
    _recordPlay();
    _saveSoon();
  }

  void _onDuration(Duration? d) {
    final t = current;
    if (t != null && t.isLocal && d != null) {
      LocalLibrary.instance.updateDuration(t.id, d);
    }
    notifyListeners();
  }

  void _recordPlay() {
    final t = current;
    if (t == null || !player.playing || _lastRecorded == t.id) return;
    _lastRecorded = t.id;
    unawaited(MusicPrefs.instance.addRecent(t));
    if (t.isLocal) LocalLibrary.instance.markPlayed(t.id);
  }

  Future<void> _onCompleted() async {
    // End of the queue with repeat off: rest on the last song, paused.
    await player.pause();
    await player.seek(Duration.zero);
    notifyListeners();
  }

  Future<void> _onError(PlayerException e) async {
    final i = player.currentIndex ?? index;
    final t = (i >= 0 && i < queue.length) ? queue[i] : null;
    if (t != null && t.isLocal) LocalLibrary.instance.markBroken(t.id);
    error = t == null
        ? 'Could not play this track.'
        : (t.isLocal
            ? '“${t.name}” can’t be played. The file may be damaged.'
            : 'Could not stream “${t.name}”. Check your connection.');
    notifyListeners();
    _failures++;
    // Keep the music going: move on to the next song, but never loop forever.
    if (_failures <= queue.length && i >= 0 && i + 1 < queue.length) {
      try {
        await player.seek(Duration.zero, index: i + 1);
        unawaited(player.play());
      } catch (_) {}
    }
  }

  // ------------------------------------------------------------ sources
  /// Where the audio really is for [t]; null means it can't be played.
  String? _localFile(MusicTrack t) {
    if (t.isLocal) {
      final lib = LocalLibrary.instance;
      final item = lib.byId(t.id);
      if (item == null) return null; // removed from the library
      final path = lib.pathOf(item);
      return File(path).existsSync() ? path : null;
    }
    return DownloadManager.instance.localPath(t.id);
  }

  bool _isPlayable(MusicTrack t) => _localFile(t) != null || (!t.isLocal && t.streamUrl.isNotEmpty);

  Uri? _artUri(String image) {
    if (image.isEmpty) return null;
    if (image.startsWith('/')) return Uri.file(image);
    return Uri.tryParse(image);
  }

  AudioSource _sourceFor(MusicTrack t) {
    final item = MediaItem(
      id: t.id,
      title: t.name,
      artist: t.artistName.isEmpty ? null : t.artistName,
      album: t.albumName.isEmpty ? null : t.albumName,
      artUri: _artUri(t.isLocal ? _currentArt(t) : t.image),
      duration: t.duration > 0 ? Duration(seconds: t.duration) : null,
    );
    final file = _localFile(t);
    if (file != null) return AudioSource.uri(Uri.file(file), tag: item);
    return AudioSource.uri(Uri.parse(t.streamUrl), tag: item);
  }

  String _currentArt(MusicTrack t) {
    final item = LocalLibrary.instance.byId(t.id);
    return item == null ? t.image : LocalLibrary.instance.artPathOf(item);
  }

  // ------------------------------------------------------------ playback
  Future<void> ensureNotificationPermission() async {
    if (_askedNotificationPermission || !Platform.isAndroid) return;
    _askedNotificationPermission = true;
    try {
      final status = await Permission.notification.status;
      if (status.isDenied) await Permission.notification.request();
    } catch (_) {}
  }

  /// Plays [tracks] starting at [start]. Tracks that can't be played right now
  /// (file removed, no stream) are skipped. Pass [shuffle] to switch shuffle
  /// on or off for this queue.
  Future<void> playQueue(List<MusicTrack> tracks, int start, {bool? shuffle}) async {
    if (tracks.isEmpty) return;
    unawaited(ensureNotificationPermission());
    await LocalLibrary.instance.init();
    await DownloadManager.instance.init();

    final playable = <MusicTrack>[];
    int? startIdx;
    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      if (!_isPlayable(t)) continue;
      if (startIdx == null && i >= start) startIdx = playable.length;
      playable.add(t);
    }
    if (playable.isEmpty) {
      error = 'None of these tracks can be played right now.';
      notifyListeners();
      return;
    }
    queue = playable;
    index = startIdx ?? 0;
    error = null;
    _failures = 0;
    _lastRecorded = null;
    notifyListeners();
    try {
      if (shuffle != null) await player.setShuffleModeEnabled(shuffle);
      await player.setAudioSources(
        [for (final t in queue) _sourceFor(t)],
        initialIndex: index,
        initialPosition: Duration.zero,
      );
      unawaited(player.play());
    } catch (e) {
      if (e is PlayerInterruptedException) return; // a newer request took over
      if (e is PlayerException) {
        await _onError(e);
      } else {
        error = 'Could not play this track.';
        notifyListeners();
      }
    }
  }

  Future<void> toggle() async {
    if (current == null) return;
    if (player.playing) {
      await player.pause();
    } else {
      error = null;
      unawaited(player.play());
    }
    notifyListeners();
  }

  Future<void> next({bool auto = false}) async {
    if (queue.isEmpty || !player.hasNext) return;
    await player.seekToNext();
  }

  Future<void> previous() async {
    if (queue.isEmpty) return;
    if (player.position > const Duration(seconds: 3) || !player.hasPrevious) {
      await player.seek(Duration.zero);
      return;
    }
    await player.seekToPrevious();
  }

  Future<void> seek(Duration position) async {
    if (current == null) return;
    await player.seek(position);
  }

  Future<void> jumpTo(int i) async {
    if (i < 0 || i >= queue.length) return;
    error = null;
    await player.seek(Duration.zero, index: i);
    unawaited(player.play());
  }

  Future<void> setShuffle(bool on) async {
    await player.setShuffleModeEnabled(on);
    if (on) await player.shuffle();
  }

  /// Repeat: off → whole queue → current song → off.
  Future<void> cycleRepeat() async {
    switch (player.loopMode) {
      case LoopMode.off:
        await player.setLoopMode(LoopMode.all);
      case LoopMode.all:
        await player.setLoopMode(LoopMode.one);
      case LoopMode.one:
        await player.setLoopMode(LoopMode.off);
    }
  }

  Future<void> stop() async {
    _saveTimer?.cancel();
    await player.stop();
    queue = [];
    index = -1;
    error = null;
    _lastRecorded = null;
    notifyListeners();
    unawaited(MusicPrefs.instance.clearState());
  }

  // ------------------------------------------------------------ queue editing
  /// Adds [t] to the end of the queue, or right after the current song.
  Future<void> enqueue(MusicTrack t, {bool playNext = false}) async {
    await LocalLibrary.instance.init();
    await DownloadManager.instance.init();
    if (!_isPlayable(t)) return;
    if (queue.isEmpty) {
      await playQueue([t], 0);
      return;
    }
    if (playNext) {
      final at = math.min(index + 1, queue.length);
      queue.insert(at, t);
      notifyListeners();
      await player.insertAudioSource(at, _sourceFor(t));
    } else {
      queue.add(t);
      notifyListeners();
      await player.addAudioSource(_sourceFor(t));
    }
    _saveSoon();
  }

  Future<void> removeFromQueue(int i) async {
    if (i < 0 || i >= queue.length || i == index) return;
    queue.removeAt(i);
    if (i < index) index--;
    notifyListeners();
    await player.removeAudioSourceAt(i);
    _saveSoon();
  }

  Future<void> moveInQueue(int from, int to) async {
    if (from < 0 || from >= queue.length || to < 0 || to >= queue.length || from == to) return;
    final t = queue.removeAt(from);
    queue.insert(to, t);
    if (index == from) {
      index = to;
    } else if (from < index && to >= index) {
      index--;
    } else if (from > index && to <= index) {
      index++;
    }
    notifyListeners();
    await player.moveAudioSource(from, to);
    _saveSoon();
  }

  Future<void> clearUpcoming() async {
    for (var i = queue.length - 1; i > index; i--) {
      await removeFromQueue(i);
    }
  }

  /// A song was removed from the library: make sure it isn't left in the queue.
  Future<void> purge(String id) async {
    final i = queue.indexWhere((t) => t.id == id);
    if (i < 0) return;
    if (i == index) {
      if (queue.length == 1) {
        await stop();
        return;
      }
      await player.seek(Duration.zero, index: i + 1 < queue.length ? i + 1 : i - 1);
    }
    final j = queue.indexWhere((t) => t.id == id);
    if (j >= 0) await removeFromQueue(j);
  }

  // ------------------------------------------------------------ persistence
  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () => unawaited(_saveNow()));
  }

  Future<void> _saveNow() async {
    if (queue.isEmpty || index < 0) return;
    final start = index > 100 ? index - 100 : 0;
    final slice = queue.skip(start).take(200).toList();
    await MusicPrefs.instance.saveState({
      'queue': [for (final t in slice) t.toMap()],
      'index': index - start,
      'positionMs': player.position.inMilliseconds,
      'shuffle': player.shuffleModeEnabled,
      'loop': player.loopMode.index,
    });
  }

  /// Brings back the last queue (paused, at the saved position) so the mini
  /// player is ready when the Music Hub opens. Never starts playing by itself.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    if (queue.isNotEmpty) return;
    await LocalLibrary.instance.init();
    await DownloadManager.instance.init();
    final m = await MusicPrefs.instance.loadState();
    if (m == null) return;
    final saved = <MusicTrack>[
      for (final e in (m['queue'] as List? ?? const []))
        if (e is Map) MusicTrack.fromMap(Map<String, dynamic>.from(e)),
    ];
    final savedIndex = (m['index'] as num?)?.toInt() ?? 0;
    final wantedId = savedIndex >= 0 && savedIndex < saved.length ? saved[savedIndex].id : null;
    final playable = [for (final t in saved) if (_isPlayable(t)) t];
    if (playable.isEmpty) return;
    var idx = wantedId == null ? 0 : playable.indexWhere((t) => t.id == wantedId);
    var positionMs = (m['positionMs'] as num?)?.toInt() ?? 0;
    if (idx < 0) {
      idx = 0;
      positionMs = 0;
    }
    queue = playable;
    index = idx;
    try {
      await player.setAudioSources(
        [for (final t in queue) _sourceFor(t)],
        initialIndex: idx,
        initialPosition: Duration(milliseconds: positionMs),
        preload: false,
      );
      await player.setShuffleModeEnabled(m['shuffle'] == true);
      final loop = (m['loop'] as num?)?.toInt() ?? 0;
      await player.setLoopMode(LoopMode.values[loop.clamp(0, LoopMode.values.length - 1).toInt()]);
    } catch (_) {
      queue = [];
      index = -1;
    }
    notifyListeners();
  }
}
