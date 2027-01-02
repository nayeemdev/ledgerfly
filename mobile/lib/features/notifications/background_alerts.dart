import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:workmanager/workmanager.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../auth/session.dart';
import '../messages/message_settings.dart';

/// Also listed under BGTaskSchedulerPermittedIdentifiers in the iOS Info.plist.
const alertsTask = 'com.nayeemdev.ledgerfly.alerts';
const _enabledKey = 'background_alerts';
const _seenKey = 'background_alerts_seen';

final _notifications = FlutterLocalNotificationsPlugin();
void Function(String? path)? _onTap;
Future<bool?>? _initialized;

/// Initializes the plugin once per isolate; initializing again would drop the tap handler.
Future<bool?> _initialize() => _initialized ??= _notifications.initialize(
  settings: _settings,
  onDidReceiveNotificationResponse: (response) => _onTap?.call(response.payload),
);

const _settings = InitializationSettings(
  android: AndroidInitializationSettings('ic_notification'),
  iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
);

const _details = NotificationDetails(
  android: AndroidNotificationDetails(
    'alerts',
    'Alerts',
    channelDescription: 'Budget, bill and balance alerts, and bank messages to review',
    importance: Importance.high,
    priority: Priority.high,
  ),
  iOS: DarwinNotificationDetails(),
);

@pragma('vm:entry-point')
void alertsDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      task == messagesTask ? await notifyNewSms() : await checkAlerts();
    } on Object {
      // Offline or signed out: the next scheduled run tries again.
    }
    return true;
  });
}

/// Tapping the alert opens [path] in the app.
Future<void> showAlert({required int id, required String title, required String body, required String path}) async {
  await _initialize();
  await _notifications.show(id: id, title: title, body: body, notificationDetails: _details, payload: path);
}

/// Shows a notification for every unread inbox item that arrived since the last check.
Future<void> checkAlerts() async {
  const storage = FlutterSecureStorage();
  final session = await readSession(storage);
  if (session == null || await storage.read(key: _enabledKey) != 'true') return;

  final response = await ApiClient(
    baseUrl: session.serverUrl,
    token: session.token,
  ).get('notifications', query: {'unread': 1, 'per_page': 10});
  // Items are not marked seen during quiet hours, so they still arrive once the quiet hours end.
  if (response['meta']['quiet'] == true) return;

  final seen = DateTime.tryParse(await storage.read(key: _seenKey) ?? '');
  final fresh = (response['data'] as List)
      .map((json) => Notice.fromJson(json as Json))
      .where((notice) => seen == null || notice.createdAt.isAfter(seen))
      .toList();
  if (fresh.isEmpty) return;

  for (final notice in fresh.reversed) {
    await showAlert(id: notice.id.hashCode, title: notice.title, body: notice.body, path: '/notifications');
  }
  await storage.write(key: _seenKey, value: fresh.first.createdAt.toIso8601String());
}

final backgroundAlertsProvider = AsyncNotifierProvider<BackgroundAlertsNotifier, bool>(BackgroundAlertsNotifier.new);

class BackgroundAlertsNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async => await ref.read(storageProvider).read(key: _enabledKey) == 'true';

  /// Returns false when the phone refuses notification permission, leaving alerts off.
  Future<bool> set(bool enabled) async {
    final storage = ref.read(storageProvider);
    if (enabled) {
      if (!await requestAlertPermission()) return false;
      await storage.write(key: _seenKey, value: DateTime.now().toUtc().toIso8601String());
      await Workmanager().registerPeriodicTask(
        alertsTask,
        alertsTask,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } else {
      await Workmanager().cancelByUniqueName(alertsTask);
    }
    await storage.write(key: _enabledKey, value: '$enabled');
    state = AsyncData(enabled);
    return true;
  }
}

Future<bool> requestAlertPermission() async {
  await _initialize();
  final ios = _notifications.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
  final android = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  return await ios?.requestPermissions(alert: true, sound: true) ?? await android?.requestNotificationsPermission() ?? false;
}

/// Opens the matching screen when an alert is tapped, both while the app runs and when the tap launched it.
class AlertTaps extends StatefulWidget {
  const AlertTaps({super.key, required this.child});

  final Widget child;

  @override
  State<AlertTaps> createState() => _AlertTapsState();
}

class _AlertTapsState extends State<AlertTaps> {
  static bool _launchHandled = false;

  void _open(String? path) {
    if (mounted) context.push(path ?? '/notifications');
  }

  Future<void> _listen() async {
    _onTap = _open;
    await _initialize();
    final launch = await _notifications.getNotificationAppLaunchDetails();
    if (!_launchHandled && (launch?.didNotificationLaunchApp ?? false)) {
      _launchHandled = true;
      _open(launch?.notificationResponse?.payload);
    }
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    if (_onTap == _open) _onTap = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
