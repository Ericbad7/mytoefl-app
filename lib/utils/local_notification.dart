import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class NotificationHelper {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      tz_data.initializeTimeZones();
    } catch (_) {}

    const androidInit = AndroidInitializationSettings('mipmap/logo');
    const iosInit = DarwinInitializationSettings();
    const initSettings =
        InitializationSettings(android: androidInit, iOS: iosInit);
    await _plugin.initialize(initSettings);
    _initialized = true;
  }

  static Future initialize(
    FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
  ) async {
    await ensureInitialized();
  }

  /// Schedules a real repeating daily Android/iOS study reminder at `hour:minute`.
  static Future<void> scheduleDailyStudyReminder({
    required int hour,
    required int minute,
  }) async {
    try {
      await ensureInitialized();
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'mytoefl_daily_reminder',
          'Rappel quotidien MYTOEFL',
          channelDescription:
              'Rappel quotidien pour maintenir ta série TOEFL iBT 2026',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
        ),
        iOS: DarwinNotificationDetails(),
      );

      final now = tz.TZDateTime.now(tz.local);
      var scheduled = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      );
      if (scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      await _plugin.cancel(1001);
      await _plugin.zonedSchedule(
        1001,
        '🎯 Ton entraînement TOEFL 2026 t\'attend',
        '15 à 45 minutes aujourd\'hui pour progresser vers ton objectif /6 !',
        scheduled,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (e) {
      debugPrint('[NotificationHelper] Failed to schedule daily reminder: $e');
    }
  }

  static Future showBigTextNotification({
    var id = 0,
    required String title,
    required String body,
    var payload,
    required FlutterLocalNotificationsPlugin fln,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      'channelId1',
      'MYTOEFL Notifications',
      playSound: true,
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );
    await fln.show(id, title, body, details, payload: payload);
  }
}
