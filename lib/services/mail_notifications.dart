import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/mail_models.dart';

class MailNotifications {
  MailNotifications._();
  static final MailNotifications instance = MailNotifications._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final Set<String> _seenIds = {};
  bool _ready = false;

  Future<void> init() async {
    if (_ready) return;
    _ready = true;
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    await _plugin.initialize(const InitializationSettings(android: androidInit, iOS: iosInit));
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
  }

  Future<void> notifyUnread(List<MailNotificationItem> items) async {
    for (final n in items) {
      if (!_seenIds.add(n.id)) continue;
      await _plugin.show(
        n.id.hashCode & 0x7FFFFFFF,
        n.title,
        n.body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'noemt_mail_inbox',
            'Inbox & VIP Mail',
            channelDescription: 'New incoming email and VIP alerts',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    }
  }
}
