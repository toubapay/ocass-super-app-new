import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:sixam_mart/features/notification/domain/models/notification_body_model.dart';
import 'package:sixam_mart/util/app_constants.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Je Voyage reminders kept on the phone itself, 12 h and 1 h before each
/// departure (on top of the server's Firebase reminders): they ring even
/// without network. Synced from the customer's bookings each time they load,
/// so a cancelled booking loses its reminders.
class VoyageReminders {
  static const _base = 7000000; // notification ids: base + booking * 2 (+1)
  static bool _tzReady = false;
  static final FlutterLocalNotificationsPlugin _fln = FlutterLocalNotificationsPlugin();

  static int _id(int booking, bool soon) => _base + booking * 2 + (soon ? 1 : 0);

  /// [upcoming]: the bookings of the /customer/voyage/bookings "upcoming" list.
  static Future<void> sync(List<Map> upcoming) async {
    if (kIsWeb) return;
    try {
      if (!_tzReady) {
        tzdata.initializeTimeZones();
        _tzReady = true;
      }
      final wanted = <int>{};
      final now = DateTime.now().toUtc();
      for (final b in upcoming) {
        final t = Map.from(b['trip'] ?? {});
        if (b['status'] != 'confirmed' || !['scheduled', 'full'].contains(t['status'])) continue;
        final dep = DateTime.tryParse('${t['departure_at'] ?? ''}')?.toUtc();
        final id = int.tryParse('${b['id']}');
        if (dep == null || id == null) continue;
        final route = '${t['origin']?['name'] ?? ''} → ${t['destination']?['name'] ?? ''}';
        final place = (t['meeting_point'] ?? '').toString().isNotEmpty ? t['meeting_point'] : 'départ de ${t['origin']?['name'] ?? ''}';
        final hhmm = '${dep.toLocal().hour.toString().padLeft(2, '0')}h${dep.toLocal().minute.toString().padLeft(2, '0')}';
        for (final soon in [false, true]) {
          final at = dep.subtract(Duration(hours: soon ? 1 : 12));
          if (at.isBefore(now.add(const Duration(minutes: 1)))) continue;
          wanted.add(_id(id, soon));
          await _fln.zonedSchedule(
            _id(id, soon),
            soon ? 'Départ dans 1 h · $route' : 'Rappel Je Voyage · $route à $hhmm',
            soon
                ? 'Prépare-toi : départ à $hhmm. Rendez-vous : $place.'
                : '${b['seats']} place(s) réservée(s), départ à $hhmm. Rendez-vous : $place. Sois là 15 min avant.',
            tz.TZDateTime.from(at, tz.UTC),
            const NotificationDetails(
              android: AndroidNotificationDetails('Ocass', AppConstants.appName,
                  importance: Importance.max, priority: Priority.max, playSound: true, sound: RawResourceAndroidNotificationSound('notification')),
              iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true, sound: 'notification.wav'),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: jsonEncode(NotificationBodyModel(notificationType: NotificationType.voyage).toJson()),
          );
        }
      }
      // Reminders of bookings no longer upcoming (cancelled, left...).
      for (final p in await _fln.pendingNotificationRequests()) {
        if (p.id >= _base && p.id < _base * 2 && !wanted.contains(p.id)) await _fln.cancel(p.id);
      }
    } catch (e) {
      debugPrint('voyage reminders: $e');
    }
  }
}
