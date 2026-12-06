import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';
import 'notification_service.dart';
import 'store.dart';

class BackupResult {
  const BackupResult(this.ok, this.message);
  final bool ok;
  final String message;
}

/// Local JSON export / import. Nothing leaves the device unless you move
/// the exported file yourself.
class BackupService {
  BackupService._();

  static const List<String> _listKeys = [
    Store.kTasks,
    Store.kSchedule,
    Store.kFolders,
    Store.kNotes,
    Store.kCards,
    Store.kQuiz,
    Store.kDocuments,
    Store.kDoneLog,
  ];
  static const List<String> _mapKeys = [Store.kFocus, Store.kPlanner];

  static Future<String> buildJson() async {
    final prefs = await SharedPreferences.getInstance();
    final data = <String, dynamic>{};
    for (final k in _listKeys) {
      data[k] = await Store.loadList(k);
    }
    for (final k in _mapKeys) {
      data[k] = await Store.loadMap(k);
    }
    data[Store.kName] = prefs.getString(Store.kName) ?? '';
    data[Store.kTheme] = prefs.getString(Store.kTheme) ?? 'dark';
    return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'app': 'Tracify',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'data': data,
    });
  }

  static Future<BackupResult> export() async {
    final text = await buildJson();
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final fileName = 'tracify_backup_${Store.dateKey(now)}_$hh$mm.json';
    try {
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(text)),
        mimeType: 'application/json',
      );
      if (uri == null) return const BackupResult(false, 'Export cancelled');
      return const BackupResult(true, 'Backup saved successfully');
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      return const BackupResult(
        false,
        'Couldn’t open the save dialog, so the backup was copied to your clipboard instead.',
      );
    }
  }

  static Future<BackupResult> importFromFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null || picked.path == null) {
      return const BackupResult(false, 'Import cancelled');
    }
    String text;
    try {
      text = await File(picked.path!).readAsString();
    } catch (_) {
      return const BackupResult(false, 'Couldn’t read that file.');
    }
    return restore(text);
  }

  static Future<BackupResult> restore(String text) async {
    dynamic decoded;
    try {
      decoded = json.decode(text);
    } catch (_) {
      return const BackupResult(false, 'That file isn’t valid JSON.');
    }
    if (decoded is! Map || decoded['app'] != 'Tracify' || decoded['data'] is! Map) {
      return const BackupResult(false, 'This doesn’t look like a Tracify backup.');
    }
    final data = Map<String, dynamic>.from(decoded['data'] as Map);

    // Validate everything before touching current data.
    for (final k in _listKeys) {
      final v = data[k];
      if (v != null && (v is! List || v.any((e) => e is! Map))) {
        return BackupResult(false, 'The backup is damaged ($k).');
      }
    }
    for (final k in _mapKeys) {
      final v = data[k];
      if (v != null && v is! Map) {
        return BackupResult(false, 'The backup is damaged ($k).');
      }
    }

    // Clear reminders that belong to the data being replaced.
    for (final t in await Store.loadList(Store.kTasks)) {
      final id = t['id'];
      if (id is int) {
        await NotificationService.cancelTaskReminders(id, (t['daysPlanned'] as num?)?.toInt() ?? 365);
      }
    }
    for (final s in await Store.loadList(Store.kSchedule)) {
      final id = s['id'];
      if (id is int) await NotificationService.cancelNotification(id);
    }

    final prefs = await SharedPreferences.getInstance();
    for (final k in _listKeys) {
      await prefs.setString(k, json.encode(data[k] ?? <dynamic>[]));
    }
    for (final k in _mapKeys) {
      await prefs.setString(k, json.encode(data[k] ?? <String, dynamic>{}));
    }
    final name = data[Store.kName];
    if (name is String) await prefs.setString(Store.kName, name);
    await prefs.setBool(Store.kOnboarded, true);
    final theme = data[Store.kTheme];
    if (theme is String) await ThemeController.instance.setMode(ThemeController.parse(theme));

    // Re-create reminders for upcoming tasks and classes.
    final tasks = await Store.loadList(Store.kTasks);
    for (final t in tasks) {
      if (t['isDone'] == true) continue;
      final id = t['id'];
      final due = DateTime.tryParse('${t['time']}');
      if (id is! int || due == null || due.isBefore(DateTime.now())) continue;
      await NotificationService.scheduleTaskReminders(
        baseId: id,
        title: '${t['title']}',
        deadline: due,
      );
    }
    final schedule = await Store.loadList(Store.kSchedule);
    for (final s in schedule) {
      final id = s['id'];
      if (id is! int) continue;
      final mins = (s['hour'] is num && s['minute'] is num)
          ? (s['hour'] as num).toInt() * 60 + (s['minute'] as num).toInt()
          : parseClockLabel('${s['time'] ?? ''}');
      await NotificationService.scheduleClassReminder(
        id: id,
        name: '${s['name']}',
        hour: mins ~/ 60,
        minute: mins % 60,
        timeLabel: '${s['time'] ?? fmtClock(mins ~/ 60, mins % 60)}',
      );
    }

    Store.bump();
    final cards = (data[Store.kCards] as List?)?.length ?? 0;
    final notes = (data[Store.kNotes] as List?)?.length ?? 0;
    return BackupResult(
      true,
      'Restored ${tasks.length} tasks, ${schedule.length} classes, $cards flashcards and $notes notes.',
    );
  }
}
