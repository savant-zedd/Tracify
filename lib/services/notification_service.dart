import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:permission_handler/permission_handler.dart';

class NotificationService {
  static final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    tz.initializeTimeZones();
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('ic_notif');
    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notifications.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (details) => debugPrint("Clicked: ${details.payload}"),
    );

    if (Platform.isAndroid) {
      final androidNotif = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidNotif?.requestNotificationsPermission();
      await androidNotif?.requestExactAlarmsPermission();
    }
  }

  static Future<void> checkBatteryOptimization(BuildContext context) async {
    if (Platform.isAndroid) {
      var status = await Permission.ignoreBatteryOptimizations.status;

      if (status.isDenied && context.mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text("Battery Optimization"),
            content: const Text(
              "To ensure your daily task reminders arrive exactly on time, "
              "please set Tracify to 'Don't Optimize' or 'Unrestricted' in settings."
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text("Later")),
              ElevatedButton(
                onPressed: () async {
                  Navigator.pop(context);
                  await Permission.ignoreBatteryOptimizations.request();
                }, 
                child: const Text("Open Settings")
              ),
            ],
          ),
        );
      } else if (status.isGranted && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Battery is already optimized for alarms! ✅")),
        );
      }
    }
  }

  static Future<void> cancelNotification(int id) async {
    await _notifications.cancel(id: id);
  }

  static Future<void> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
  }) async {
    if (scheduledDate.isBefore(DateTime.now())) return;

    await _notifications.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(scheduledDate, tz.local),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'tracify_reminders',
          'Tasks & Reminders',
          channelDescription: 'Daily reminders for your tasks and deadlines',
          importance: Importance.max,
          priority: Priority.high,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 1000, 500, 1000]),
          fullScreenIntent: true,
          category: AndroidNotificationCategory.alarm,

          color: const Color(0xFF7C3AED),
          colorized: true,
          enableLights: true,
          ledColor: const Color(0xFF7C3AED),
          ledOnMs: 1000,
          ledOffMs: 500,

          icon: 'ic_notif',
          largeIcon: const DrawableResourceAndroidBitmap('ic_notif'),
          styleInformation: const BigTextStyleInformation(
            '',
            contentTitle: null,
            summaryText: 'Tracify Reminder',
            htmlFormatContentTitle: true,
            htmlFormatContent: true,
          ),

          playSound: true,
          sound: const RawResourceAndroidNotificationSound('notification'),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: 'default',
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  /// Daily countdown reminders until the deadline (same behavior as before).
  /// Returns how many reminders were scheduled.
  static Future<int> scheduleTaskReminders({
    required int baseId,
    required String title,
    required DateTime deadline,
  }) async {
    final now = DateTime.now();
    final totalDays = deadline.difference(now).inDays;
    var scheduled = 0;
    for (int i = 0; i <= totalDays && i <= 365; i++) {
      final when = deadline.subtract(Duration(days: i));
      if (when.isAfter(now)) {
        await scheduleNotification(
          id: baseId + i,
          title: i == 0 ? "🚨 DEADLINE NOW" : "🗓️ $i Days Left",
          body: "Task: $title",
          scheduledDate: when,
        );
        scheduled++;
      }
    }
    return scheduled;
  }

  static Future<void> cancelTaskReminders(int baseId, int daysPlanned) async {
    for (int i = 0; i <= daysPlanned; i++) {
      await cancelNotification(baseId + i);
    }
  }

  // Pomodoro session-end alerts use their own low ID range so they can never
  // clash with task reminders (ids are epoch seconds) or class reminders.
  static const int _pomodoroIdBase = 880100;
  static const int pomodoroAlertSlots = 16;

  /// Alert for the end of a Pomodoro session while the app is in the
  /// background. Same channel, sound and vibration as the other reminders.
  static Future<void> schedulePomodoroAlert({
    required int slot,
    required String title,
    required String body,
    required DateTime when,
  }) async {
    try {
      await scheduleNotification(
        id: _pomodoroIdBase + slot,
        title: title,
        body: body,
        scheduledDate: when,
      );
    } catch (e) {
      debugPrint('Pomodoro alert not scheduled: $e');
    }
  }

  static Future<void> cancelPomodoroAlerts() async {
    for (var i = 0; i < pomodoroAlertSlots; i++) {
      try {
        await cancelNotification(_pomodoroIdBase + i);
      } catch (_) {}
    }
  }

  /// One reminder, 5 minutes before the next occurrence of [hour]:[minute].
  static Future<void> scheduleClassReminder({
    required int id,
    required String name,
    required int hour,
    required int minute,
    required String timeLabel,
  }) async {
    final now = DateTime.now();
    var when = DateTime(now.year, now.month, now.day, hour, minute);
    if (when.isBefore(now)) when = when.add(const Duration(days: 1));
    await scheduleNotification(
      id: id,
      title: "Class Reminder: $name",
      body: "Your class starts at $timeLabel",
      scheduledDate: when.subtract(const Duration(minutes: 5)),
    );
  }
}
