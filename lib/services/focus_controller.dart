import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notification_service.dart';
import 'store.dart';

/// App-wide Pomodoro state, so the timer keeps running while you move
/// between screens and the Home card always shows the live countdown.
///
/// How it stays accurate:
///  * Every running session has an absolute wall-clock end time. The
///    countdown is always derived from that end time (never from counting
///    ticks), so a locked screen or a suspended app cannot make it drift.
///  * When the app returns to the foreground it catches up, including any
///    sessions that started and finished while it was away.
///  * While the app is in the background, local notifications are scheduled
///    for the upcoming session ends (same sound as the other reminders).
///  * The running session is snapshotted to local storage, so it survives
///    the OS killing the app in the background.
class FocusController extends ChangeNotifier with WidgetsBindingObserver {
  FocusController._() : _now = DateTime.now;

  /// A controller that is not wired to the app lifecycle and takes its own
  /// clock. Only for unit tests.
  @visibleForTesting
  FocusController.test({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  static final FocusController instance = FocusController._().._attach();

  static const int defaultWorkSeconds = 25 * 60;
  static const int defaultBreakSeconds = 5 * 60;
  static const int minSeconds = 1;
  static const int maxSeconds = 999 * 60 + 59;

  /// With auto-start on, this many sessions run back to back after you press
  /// start; then the timer waits for you. It stops a forgotten timer from
  /// racking up focus time in your stats all night.
  static const int autoChainLimit = 8;

  static const String _kWork = 'pomo_work_sec';
  static const String _kBreak = 'pomo_break_sec';
  static const String _kAuto = 'pomo_auto_next';
  static const String _kSession = 'pomo_session';

  final DateTime Function() _now;

  Timer? _timer;
  DateTime? _segmentEnd; // wall-clock moment the running session ends
  int _credited = 0; // seconds of the current focus session already counted
  int _unflushed = 0; // counted but not yet written to the focus log
  int _segments = 0; // sessions run since the last manual start
  bool _backgrounded = false;
  bool _snapshotDirty = false;

  int _workSeconds = defaultWorkSeconds;
  int _breakSeconds = defaultBreakSeconds;
  bool _autoNext = true;

  int remaining = defaultWorkSeconds;
  bool running = false;
  bool isBreak = false;

  /// Bumped whenever a session finishes; the app shell shows the dialog.
  final ValueNotifier<int> sessionEnds = ValueNotifier<int>(0);
  bool lastEndedWasFocus = true;

  int get workSeconds => _workSeconds;
  int get breakSeconds => _breakSeconds;
  bool get autoStartNext => _autoNext;

  int get total => isBreak ? _breakSeconds : _workSeconds;
  double get progress => total == 0 ? 0 : 1 - (remaining / total);

  /// True when the current session has been started and then paused.
  bool get hasProgress => remaining < total;

  String get clock {
    final m = (remaining ~/ 60).toString().padLeft(2, '0');
    final s = (remaining % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // ---------------------------------------------------------------- setup

  void _attach() => WidgetsBinding.instance.addObserver(this);

  /// Loads the saved durations / auto-start choice and, if a session was
  /// running when the app last closed, picks it back up. Call once at start.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _workSeconds = _validDuration(prefs.getInt(_kWork)) ?? defaultWorkSeconds;
      _breakSeconds = _validDuration(prefs.getInt(_kBreak)) ?? defaultBreakSeconds;
      _autoNext = prefs.getBool(_kAuto) ?? true;
      isBreak = false;
      running = false;
      remaining = _workSeconds;
      _restoreSession(prefs.getString(_kSession));
    } catch (_) {
      // Fall back to the defaults already in place.
    }
    // The app is in the foreground now, so any alerts left from the last
    // time it was in the background are stale.
    unawaited(NotificationService.cancelPomodoroAlerts());
    notifyListeners();
  }

  static int? _validDuration(int? v) =>
      (v == null || v < minSeconds || v > maxSeconds) ? null : v;

  void _restoreSession(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final m = json.decode(raw);
      if (m is! Map) return;
      isBreak = m['brk'] == true;
      final t = total;
      final rem = (m['rem'] as num?)?.toInt() ?? t;
      final cred = (m['cred'] as num?)?.toInt() ?? 0;
      final seg = (m['seg'] as num?)?.toInt() ?? 1;
      remaining = rem.clamp(1, t).toInt();
      _credited = isBreak ? 0 : cred.clamp(0, t).toInt();
      _segments = seg.clamp(1, autoChainLimit).toInt();
      final end = (m['end'] as num?)?.toInt();
      if (m['run'] == true && end != null) {
        running = true;
        _segmentEnd = DateTime.fromMillisecondsSinceEpoch(end);
        _startTicker();
        _sync(); // catch up on whatever happened while the app was closed
      }
    } catch (_) {}
  }

  // ------------------------------------------------------------- controls

  void start() {
    if (running) return;
    if (remaining <= 0) remaining = total;
    running = true;
    _segments = 1;
    _begin();
    unawaited(_persistSession());
    _haptic(HapticFeedback.mediumImpact);
    notifyListeners();
  }

  void pause() {
    if (!running) return;
    _sync();
    if (!running) return; // the session ended on its own just now
    _stopTicker();
    running = false;
    _segmentEnd = null;
    _flush();
    unawaited(_persistSession());
    _haptic(HapticFeedback.lightImpact);
    notifyListeners();
  }

  void toggle() => running ? pause() : start();

  /// Back to the full length of the current session (focus time already
  /// spent stays in the log).
  void reset() {
    if (running) _sync();
    _stopTicker();
    running = false;
    _segmentEnd = null;
    _flush();
    remaining = total;
    _credited = 0;
    unawaited(_persistSession());
    _haptic(HapticFeedback.mediumImpact);
    notifyListeners();
  }

  /// Jump to the next session (focus -> break -> focus) without logging a
  /// finished one. If the timer was running and auto-start is on, the next
  /// session starts right away; otherwise it waits for you.
  void skip() {
    final wasRunning = running;
    if (wasRunning) {
      final endsBefore = sessionEnds.value;
      _sync();
      if (sessionEnds.value != endsBefore) return; // it just ended by itself
    }
    _stopTicker();
    _segmentEnd = null;
    _flush();
    isBreak = !isBreak;
    remaining = total;
    _credited = 0;
    if (wasRunning && _autoNext) {
      running = true;
      _segments = 1;
      _begin();
    } else {
      running = false;
    }
    unawaited(_persistSession());
    _haptic(HapticFeedback.lightImpact);
    notifyListeners();
  }

  // ------------------------------------------------------------- settings

  void setWorkSeconds(int seconds) => _setDuration(seconds, forBreak: false);
  void setBreakSeconds(int seconds) => _setDuration(seconds, forBreak: true);

  /// Changing the length of the session that is on screen restarts it at the
  /// new length (not allowed while it runs). Changing the other kind of
  /// session just stores the new value for next time.
  void _setDuration(int seconds, {required bool forBreak}) {
    final s = seconds.clamp(minSeconds, maxSeconds).toInt();
    final active = forBreak == isBreak;
    if (active && running) return;
    if (forBreak) {
      if (s == _breakSeconds) return;
      _breakSeconds = s;
    } else {
      if (s == _workSeconds) return;
      _workSeconds = s;
    }
    if (active) {
      remaining = total;
      _credited = 0;
    }
    unawaited(_savePrefs());
    unawaited(_persistSession());
    notifyListeners();
  }

  void setAutoStartNext(bool value) {
    if (_autoNext == value) return;
    _autoNext = value;
    unawaited(_savePrefs());
    notifyListeners();
  }

  // --------------------------------------------------------------- engine

  void _begin() {
    _segmentEnd = _now().add(Duration(seconds: remaining));
    _startTicker();
  }

  void _startTicker() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _sync());
  }

  void _stopTicker() {
    _timer?.cancel();
    _timer = null;
  }

  @visibleForTesting
  void syncNow() => _sync();

  /// Brings [remaining] up to date with the wall clock, finishing (and, with
  /// auto-start, starting) as many sessions as have elapsed.
  void _sync() {
    if (!running || _segmentEnd == null) return;
    final now = _now();
    var changed = false;
    var ended = false;
    var guard = 0;
    while (running && _segmentEnd != null && guard++ < 64) {
      final leftMs = _segmentEnd!.difference(now).inMilliseconds;
      if (leftMs > 0) {
        final rem = ((leftMs + 999) ~/ 1000).clamp(1, total).toInt();
        if (rem != remaining) {
          remaining = rem;
          changed = true;
        }
        _creditFocus();
        break;
      }
      _finishSession(_segmentEnd!);
      ended = true;
    }
    if (_snapshotDirty) unawaited(_persistSession());
    if (ended) {
      _haptic(HapticFeedback.heavyImpact);
      notifyListeners();
      // One notification per catch-up, however many sessions it covered.
      sessionEnds.value++;
    } else if (changed) {
      notifyListeners();
    }
  }

  void _creditFocus() {
    if (isBreak) return;
    final elapsed = total - remaining;
    final delta = elapsed - _credited;
    if (delta <= 0) return;
    _credited = elapsed;
    _unflushed += delta;
    if (_unflushed >= 60) _flush();
  }

  void _finishSession(DateTime endedAt) {
    final wasFocus = !isBreak;
    if (wasFocus) {
      final rest = total - _credited;
      if (rest > 0) _unflushed += rest;
      _flush(session: true);
    }
    _credited = 0;
    lastEndedWasFocus = wasFocus;
    isBreak = !isBreak;
    remaining = total;
    if (_autoNext && _segments < autoChainLimit) {
      _segments++;
      // The next session begins exactly when this one ended, even if we only
      // noticed later (screen was locked, app was suspended).
      _segmentEnd = endedAt.add(Duration(seconds: total));
    } else {
      running = false;
      _segmentEnd = null;
      _stopTicker();
    }
    _snapshotDirty = true;
  }

  void _flush({bool session = false}) {
    final s = _unflushed;
    _unflushed = 0;
    _snapshotDirty = true;
    unawaited(Store.addFocus(s, sessionDone: session));
  }

  // ------------------------------------------------------------ lifecycle

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _handleResume();
        break;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _handleBackground();
        break;
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _handleResume() {
    _backgrounded = false;
    unawaited(NotificationService.cancelPomodoroAlerts());
    if (running) {
      _startTicker();
      _sync();
    }
  }

  void _handleBackground() {
    if (_backgrounded) return;
    _backgrounded = true;
    if (!running) return;
    _sync();
    if (!running) return;
    _flush();
    unawaited(_persistSession());
    unawaited(_scheduleAlerts());
  }

  /// Queues a notification for each upcoming session end, so you still get
  /// the sound when the screen is locked or the app is in the background.
  Future<void> _scheduleAlerts() async {
    await NotificationService.cancelPomodoroAlerts();
    final firstEnd = _segmentEnd;
    if (!running || firstEnd == null) return;
    var at = firstEnd;
    var inBreak = isBreak;
    var seg = _segments;
    for (var slot = 0; slot < autoChainLimit; slot++) {
      if (!_backgrounded) break; // came back while we were scheduling
      final endedFocus = !inBreak;
      final goesOn = _autoNext && seg < autoChainLimit;
      await NotificationService.schedulePomodoroAlert(
        slot: slot,
        title: endedFocus ? '🎉 Work Complete!' : '✨ Break Complete!',
        body: endedFocus
            ? (goesOn ? 'Break time — your break has started' : 'Time for a well-deserved break')
            : (goesOn ? 'Back to focus — your next session has started' : 'Ready to focus again?'),
        when: at,
      );
      if (!goesOn) break;
      seg++;
      inBreak = !inBreak;
      at = at.add(Duration(seconds: inBreak ? _breakSeconds : _workSeconds));
    }
    if (!_backgrounded) await NotificationService.cancelPomodoroAlerts();
  }

  // ---------------------------------------------------------- persistence

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kWork, _workSeconds);
      await prefs.setInt(_kBreak, _breakSeconds);
      await prefs.setBool(_kAuto, _autoNext);
    } catch (_) {}
  }

  Future<void> _persistSession() async {
    _snapshotDirty = false;
    final flushed = _credited - _unflushed;
    final snapshot = json.encode(<String, dynamic>{
      'brk': isBreak,
      'run': running,
      'end': _segmentEnd?.millisecondsSinceEpoch,
      'rem': remaining,
      'cred': flushed < 0 ? 0 : flushed,
      'seg': _segments,
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSession, snapshot);
    } catch (_) {}
  }

  void _haptic(Future<void> Function() fn) {
    try {
      unawaited(fn().catchError((Object _) {}));
    } catch (_) {}
  }

  @override
  void dispose() {
    _stopTicker();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
