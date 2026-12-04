// Local reminders (no internet needed).
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    _setLocalZone();
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ));
    _ready = true;
  }

  /// Pick an IANA zone matching the device's current offset & abbreviation.
  static void _setLocalZone() {
    final now = DateTime.now();
    final off = now.timeZoneOffset.inMilliseconds;
    final abbr = now.timeZoneName;
    tz.Location? fallback;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      final cur = loc.currentTimeZone;
      if (cur.offset == off) {
        if (cur.abbreviation == abbr) {
          tz.setLocalLocation(loc);
          return;
        }
        fallback ??= loc;
      }
    }
    if (fallback != null) tz.setLocalLocation(fallback);
  }

  static Future<bool> requestPermission() async {
    final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await a?.requestNotificationsPermission() ?? true;
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('ame_reminders', 'AME reminders',
        channelDescription: 'Training, meals, water, sleep and assessment reminders',
        importance: Importance.high,
        priority: Priority.high),
    iOS: DarwinNotificationDetails(),
  );

  /// Daily (or weekly on [weekday] 1=Mon..7=Sun) reminder at [hour]:[minute].
  static Future<void> schedule(int id, String title, String body, int hour, int minute,
      {int? weekday}) async {
    await init();
    final now = tz.TZDateTime.now(tz.local);
    var at = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (weekday != null) {
      while (at.weekday != weekday || at.isBefore(now)) {
        at = at.add(const Duration(days: 1));
      }
    } else if (at.isBefore(now)) {
      at = at.add(const Duration(days: 1));
    }
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      at,
      _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents:
          weekday != null ? DateTimeComponents.dayOfWeekAndTime : DateTimeComponents.time,
    );
  }

  /// One-off notification at an exact local [when] (used for Ramadan, where
  /// suhoor / iftar times shift every day). Past times are ignored.
  /// Android may deliver inexact alarms a few minutes late.
  static Future<bool> scheduleAt(int id, String title, String body, DateTime when) async {
    await init();
    final at = tz.TZDateTime.from(when, tz.local);
    if (at.isBefore(tz.TZDateTime.now(tz.local))) return false;
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      at,
      _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
    );
    return true;
  }

  static Future<void> showNow(int id, String title, String body) async {
    await init();
    await _plugin.show(id, title, body, _details);
  }

  static Future<void> cancel(int id) => _plugin.cancel(id);
  static Future<void> cancelAll() => _plugin.cancelAll();
}
