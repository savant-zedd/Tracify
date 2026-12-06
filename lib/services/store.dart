import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thin wrapper around shared_preferences. Everything stays on-device.
/// Existing keys are unchanged so data from earlier builds keeps working.
class Store {
  Store._();

  // Existing keys
  static const String kTasks = 'homework_tasks';
  static const String kSchedule = 'saved_schedule';
  static const String kFolders = 'reviewer_folders';
  static const String kName = 'user_name';
  static const String kOnboarded = 'onboarding_completed';
  // New keys
  static const String kTheme = 'theme_mode';
  static const String kFocus = 'focus_log';
  static const String kNotes = 'quick_notes';
  static const String kPlanner = 'daily_planner';
  static const String kCards = 'review_cards';
  static const String kQuiz = 'quiz_history';
  static const String kDocuments = 'review_documents';
  // About popup: true once the user ticks "Don't show this again".
  static const String kAboutHidden = 'about_popup_hidden';
  // Historical statistics, independent of the live task list.
  static const String kDoneLog = 'completion_log';
  static const String kMigrations = 'schema_migrations';

  /// Incremented after every save so open screens can refresh themselves.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static void bump() => revision.value++;

  static Future<List<Map<String, dynamic>>> loadList(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = json.decode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return <Map<String, dynamic>>[];
  }

  static Future<void> saveList(String key, List<Map<String, dynamic>> v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, json.encode(v));
    bump();
  }

  static Future<Map<String, dynamic>> loadMap(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  static Future<void> saveMap(String key, Map<String, dynamic> v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, json.encode(v));
    bump();
  }

  static Future<String> getString(String key, [String fallback = '']) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key) ?? fallback;
  }

  static Future<void> setString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
    bump();
  }

  static String dateKey(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-$m-$day';
  }

  static int newId() => DateTime.now().microsecondsSinceEpoch;


  // ---- Completion log: one record per completed task, kept after the task is deleted ----
  // Record shape: { 'taskId': int, 'title': String, 'doneAt': ISO-8601 String }
  // Only completing/un-completing a task changes this log. Editing, archiving
  // or deleting a task never touches it.
  static Future<void> recordCompletion(int taskId, String title, DateTime at) async {
    final log = await loadList(kDoneLog);
    log.removeWhere((e) => e['taskId'] == taskId); // never double-count one task
    log.add({'taskId': taskId, 'title': title, 'doneAt': at.toIso8601String()});
    await saveList(kDoneLog, log);
  }

  /// Called only when the user un-checks a task (undoing a completion).
  static Future<void> removeCompletion(int taskId) async {
    final log = await loadList(kDoneLog);
    final before = log.length;
    log.removeWhere((e) => e['taskId'] == taskId);
    if (log.length != before) await saveList(kDoneLog, log);
  }

  /// One-time upgrade: seed the completion log from tasks already marked done,
  /// so existing users keep the statistics they have today. Safe to run on
  /// every launch; it does nothing after the first successful run.
  static Future<void> migrate() async {
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getStringList(kMigrations) ?? <String>[];
    if (!done.contains('completion_log_v1')) {
      final tasks = await loadList(kTasks);
      final log = await loadList(kDoneLog);
      final known = log.map((e) => e['taskId']).toSet();
      for (final t in tasks) {
        if (t['isDone'] != true) continue;
        final id = t['id'];
        if (known.contains(id)) continue;
        // Tasks completed before doneAt existed have no date. They are still
        // kept (they count toward totals) but are not placed on any day.
        final at = DateTime.tryParse('${t['doneAt'] ?? ''}');
        log.add({'taskId': id, 'title': '${t['title'] ?? ''}', 'doneAt': at?.toIso8601String() ?? ''});
      }
      await prefs.setString(kDoneLog, json.encode(log));
      await prefs.setStringList(kMigrations, [...done, 'completion_log_v1']);
      bump();
    }
  }

  // ---- Focus log: { 'yyyy-MM-dd': { 'sec': int, 'n': int } } ----
  static Future<void> _chain = Future<void>.value();

  static Future<void> addFocus(int seconds, {bool sessionDone = false}) {
    if (seconds <= 0 && !sessionDone) return Future<void>.value();
    _chain = _chain.then((_) => _addFocus(seconds, sessionDone)).catchError((_) {});
    return _chain;
  }

  static Future<void> _addFocus(int seconds, bool sessionDone) async {
    final log = await loadMap(kFocus);
    final key = dateKey(DateTime.now());
    final cur = log[key] is Map
        ? Map<String, dynamic>.from(log[key] as Map)
        : <String, dynamic>{};
    cur['sec'] = ((cur['sec'] as num?)?.toInt() ?? 0) + seconds;
    if (sessionDone) cur['n'] = ((cur['n'] as num?)?.toInt() ?? 0) + 1;
    log[key] = cur;
    await saveMap(kFocus, log);
  }
}

String fmtFocus(int seconds) {
  final m = seconds ~/ 60;
  if (m < 60) return '${m}m';
  final h = m ~/ 60;
  final r = m % 60;
  return r == 0 ? '${h}h' : '${h}h ${r}m';
}

const List<String> kWeekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const List<String> kMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "7:05 PM"-style label from hour/minute (no BuildContext needed).
String fmtClock(int hour, int minute) {
  final h12 = hour % 12 == 0 ? 12 : hour % 12;
  final ampm = hour >= 12 ? 'PM' : 'AM';
  return '$h12:${minute.toString().padLeft(2, '0')} $ampm';
}

/// Minutes since midnight from labels like "7:00 PM" or "19:00".
int parseClockLabel(String label) {
  final m = RegExp(r'(\d{1,2}):(\d{2})\s*([AaPp][Mm])?').firstMatch(label);
  if (m == null) return 0;
  var h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  final ap = m.group(3)?.toLowerCase();
  if (ap == 'pm' && h < 12) h += 12;
  if (ap == 'am' && h == 12) h = 0;
  return h * 60 + min;
}

class Delta {
  const Delta(this.label, this.dir);
  final String label;
  final int dir; // 1 up, -1 down, 0 neutral
}

Delta deltaOf(num cur, num prev) {
  if (prev <= 0) return Delta(cur > 0 ? 'New' : '—', 0);
  final pct = ((cur - prev) / prev * 100).round();
  if (pct == 0) return const Delta('0%', 0);
  return Delta('${pct > 0 ? '+' : ''}$pct%', pct > 0 ? 1 : -1);
}

class StatsData {
  int tasksTotal = 0;
  int tasksDone = 0;
  int pending = 0;
  int overdue = 0;
  int doneThisWeek = 0;
  int doneLastWeek = 0;
  int focusToday = 0;
  int focusWeek = 0;
  int focusLastWeek = 0;
  int focusTotal = 0;
  int sessions = 0;
  int streak = 0;
  int quizzes = 0;
  int quizAvg = 0;
  int cards = 0;
  int cardsKnown = 0;
  List<int> doneByDay = List<int>.filled(7, 0);
  List<int> focusByDay = List<int>.filled(7, 0);
  int todayIndex = 0;

  double get completion => tasksTotal == 0 ? 0 : tasksDone / tasksTotal;

  static Future<StatsData> load() async {
    final tasks = await Store.loadList(Store.kTasks);
    final doneLog = await Store.loadList(Store.kDoneLog);
    final focus = await Store.loadMap(Store.kFocus);
    final quiz = await Store.loadList(Store.kQuiz);
    final cards = await Store.loadList(Store.kCards);

    final s = StatsData();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final weekStart = DateTime(today.year, today.month, today.day - (today.weekday - 1));
    final lastStart = DateTime(weekStart.year, weekStart.month, weekStart.day - 7);
    s.todayIndex = today.weekday - 1;

    // Completions come from the permanent log, so deleting a finished task
    // does not change them. Tasks still on the list only add to "pending".
    final doneKeys = <String, int>{};
    void countDone(String? iso) {
      s.tasksDone++;
      final at = DateTime.tryParse(iso ?? '');
      if (at != null) {
        final k = Store.dateKey(at);
        doneKeys[k] = (doneKeys[k] ?? 0) + 1;
      }
    }
    final loggedIds = <dynamic>{};
    for (final e in doneLog) {
      loggedIds.add(e['taskId']);
      countDone('${e['doneAt'] ?? ''}');
    }
    for (final t in tasks) {
      if (t['isDone'] == true) {
        // Safety net (e.g. restoring an older backup that has no log yet):
        // a finished task that is not logged still counts, exactly once.
        if (!loggedIds.contains(t['id'])) countDone('${t['doneAt'] ?? ''}');
        continue;
      }
      s.pending++;
      final due = DateTime.tryParse('${t['time'] ?? ''}');
      if (due != null && due.isBefore(now)) s.overdue++;
    }
    s.tasksTotal = s.tasksDone + s.pending;

    int focusSec(String key) {
      final v = focus[key];
      return v is Map ? ((v['sec'] as num?)?.toInt() ?? 0) : 0;
    }

    for (var i = 0; i < 7; i++) {
      final d = DateTime(weekStart.year, weekStart.month, weekStart.day + i);
      final l = DateTime(lastStart.year, lastStart.month, lastStart.day + i);
      final dk = Store.dateKey(d);
      final lk = Store.dateKey(l);
      s.doneByDay[i] = doneKeys[dk] ?? 0;
      s.focusByDay[i] = focusSec(dk);
      s.doneThisWeek += s.doneByDay[i];
      s.doneLastWeek += doneKeys[lk] ?? 0;
      s.focusWeek += s.focusByDay[i];
      s.focusLastWeek += focusSec(lk);
    }

    s.focusToday = focusSec(Store.dateKey(today));
    final activeDays = <String>{...doneKeys.keys};
    focus.forEach((k, v) {
      if (v is Map) {
        s.focusTotal += (v['sec'] as num?)?.toInt() ?? 0;
        s.sessions += (v['n'] as num?)?.toInt() ?? 0;
        if (((v['sec'] as num?)?.toInt() ?? 0) > 0) activeDays.add(k);
      }
    });

    var cursor = today;
    if (!activeDays.contains(Store.dateKey(cursor))) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }
    while (activeDays.contains(Store.dateKey(cursor)) && s.streak < 3650) {
      s.streak++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }

    var qScore = 0;
    var qTotal = 0;
    for (final q in quiz) {
      s.quizzes++;
      qScore += (q['score'] as num?)?.toInt() ?? 0;
      qTotal += (q['total'] as num?)?.toInt() ?? 0;
    }
    s.quizAvg = qTotal == 0 ? 0 : (qScore / qTotal * 100).round();

    s.cards = cards.length;
    s.cardsKnown = cards.where((c) => c['known'] == true).length;
    return s;
  }
}
