import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../models/mail_models.dart';

/// Picks the notifications that should raise a local alert: unread, newer than the
/// last one already shown. On the very first poll nothing is shown (the existing
/// backlog would otherwise arrive as a burst); it only sets the baseline.
({List<MailNotificationItem> toShow, int lastId}) selectNewNotifications(
  List<MailNotificationItem> items,
  int? lastId,
) {
  final maxId = items.fold<int>(
    lastId ?? 0,
    (m, n) => n.numericId > m ? n.numericId : m,
  );
  if (lastId == null) return (toShow: const [], lastId: maxId);
  final fresh = items.where((n) => !n.read && n.numericId > lastId).toList()
    ..sort((a, b) => a.numericId.compareTo(b.numericId));
  return (toShow: fresh, lastId: maxId);
}

class MailNotifications {
  MailNotifications._();
  static final MailNotifications instance = MailNotifications._();

  static const _prefKey = 'mail_last_notification_id';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    if (_ready) return;
    _ready = true;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      await _plugin.initialize(
        const InitializationSettings(android: androidInit, iOS: iosInit),
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.requestNotificationsPermission();
    } catch (_) {
      // Notifications are optional; the app works without them.
    }
  }

  Future<void> notifyUnread(List<MailNotificationItem> items) async {
    if (!_ready) return;
    final prefs = await SharedPreferences.getInstance();
    final sel = selectNewNotifications(items, prefs.getInt(_prefKey));
    await prefs.setInt(_prefKey, sel.lastId);
    for (final n in sel.toShow) {
      await _plugin.show(
        n.numericId & 0x7FFFFFFF,
        n.title,
        n.body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'noemt_mail_inbox',
            tr('notifChannel'),
            channelDescription: tr('notifChannelDesc'),
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(),
        ),
      );
    }
  }

  /// Forget the baseline so the next account does not inherit it.
  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
  }
}
