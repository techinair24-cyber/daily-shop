import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../auth/auth_service.dart';

const String dailyShopNotificationChannelId = 'daily_shop_orders';
const String dailyShopNotificationChannelName = 'Daily Shop updates';
const String dailyShopNotificationChannelDescription =
    'Order, payment, and offer notifications from Daily Shop.';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Background notifications that include a notification payload are displayed
  // by Android automatically. We initialize Firebase here so data-only flows
  // can be expanded safely later.
  await Firebase.initializeApp();
}

abstract class NotificationService {
  Future<void> initialize();
}

class FirebaseNotificationService implements NotificationService {
  FirebaseNotificationService({
    required AuthService authService,
    FirebaseFirestore? firestore,
    FirebaseMessaging? messaging,
    FlutterLocalNotificationsPlugin? localNotifications,
  }) : _authService = authService,
       _firestore = firestore ?? FirebaseFirestore.instance,
       _messaging = messaging ?? FirebaseMessaging.instance,
       _localNotifications =
           localNotifications ?? FlutterLocalNotificationsPlugin();

  final AuthService _authService;
  final FirebaseFirestore _firestore;
  final FirebaseMessaging _messaging;
  final FlutterLocalNotificationsPlugin _localNotifications;

  final AndroidNotificationChannel _channel = const AndroidNotificationChannel(
    dailyShopNotificationChannelId,
    dailyShopNotificationChannelName,
    description: dailyShopNotificationChannelDescription,
    importance: Importance.high,
  );

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _initialized = false;
  String? _activeUserId;
  String? _currentToken;
  String? _syncedUserId;
  String? _syncedToken;

  @override
  Future<void> initialize() async {
    if (_initialized || kIsWeb) {
      return;
    }
    _initialized = true;

    await _configureLocalNotifications();
    await _requestPermission();
    await _messaging.setAutoInitEnabled(true);
    await _messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    _subscriptions
      ..add(
        FirebaseMessaging.onMessage.listen(
          (message) => unawaited(_showForegroundMessage(message)),
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Foreground notification listener failed: $error');
          },
        ),
      )
      ..add(
        _messaging.onTokenRefresh.listen(
          (token) {
            _currentToken = token;
            unawaited(_syncToken(token));
          },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Token refresh listener failed: $error');
          },
        ),
      )
      ..add(
        _authService.authStateChanges().listen(
          (user) => unawaited(_handleAuthChange(user)),
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Notification auth listener failed: $error');
          },
        ),
      );

    _currentToken = await _messaging.getToken();
    if (_currentToken != null) {
      await _syncToken(_currentToken!);
    }
  }

  Future<void> _configureLocalNotifications() async {
    const initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );

    await _localNotifications.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: _handleNotificationTap,
    );

    final androidImplementation = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidImplementation?.createNotificationChannel(_channel);
  }

  Future<void> _requestPermission() async {
    try {
      await _messaging.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        provisional: false,
        sound: true,
      );
    } catch (error) {
      debugPrint('Firebase messaging permission request failed: $error');
    }

    try {
      final androidImplementation = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImplementation?.requestNotificationsPermission();
    } catch (error) {
      debugPrint('Android notification permission request failed: $error');
    }
  }

  Future<void> _handleAuthChange(AuthUser? user) async {
    final previousUserId = _activeUserId;
    _activeUserId = user?.uid;

    if (previousUserId != null &&
        previousUserId != _activeUserId &&
        _currentToken != null) {
      await _deleteToken(previousUserId, _currentToken!);
      if (_syncedUserId == previousUserId) {
        _syncedUserId = null;
        _syncedToken = null;
      }
    }

    if (_activeUserId != null && _currentToken != null) {
      await _syncToken(_currentToken!);
    }
  }

  Future<void> _syncToken(String token) async {
    final userId = _activeUserId;
    if (userId == null) {
      return;
    }
    if (_syncedUserId == userId && _syncedToken == token) {
      return;
    }

    final tokenId = _tokenDocumentId(token);
    final data = <String, Object?>{
      'token': token,
      'platform': _platformName(),
      'source': 'mobile_app',
      'updatedAt': FieldValue.serverTimestamp(),
      'lastSeenAt': FieldValue.serverTimestamp(),
    };

    try {
      await _firestore
          .collection('users')
          .doc(userId)
          .collection('devices')
          .doc(tokenId)
          .set(data, SetOptions(merge: true));
      _syncedUserId = userId;
      _syncedToken = token;
    } catch (error) {
      debugPrint('Failed to sync FCM token for $userId: $error');
    }
  }

  Future<void> _deleteToken(String userId, String token) async {
    try {
      await _firestore
          .collection('users')
          .doc(userId)
          .collection('devices')
          .doc(_tokenDocumentId(token))
          .delete();
    } catch (error) {
      debugPrint('Failed to remove FCM token for $userId: $error');
    }
  }

  Future<void> _showForegroundMessage(RemoteMessage message) async {
    final notification = message.notification;
    final title =
        notification?.title ??
        _readDataValue(message.data, 'title') ??
        'Daily Shop';
    final body = notification?.body ?? _readDataValue(message.data, 'body');

    if ((title.isEmpty) && (body == null || body.isEmpty)) {
      return;
    }

    try {
      await _localNotifications.show(
        id:
            message.messageId?.hashCode ??
            message.sentTime?.millisecondsSinceEpoch ??
            DateTime.now().millisecondsSinceEpoch,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (error) {
      debugPrint('Failed to show foreground notification: $error');
    }
  }

  void _handleNotificationTap(NotificationResponse response) {
    debugPrint('Notification tapped with payload: ${response.payload}');
  }

  String _tokenDocumentId(String token) {
    return base64Url.encode(utf8.encode(token)).replaceAll('=', '');
  }

  String _platformName() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.linux:
        return 'linux';
      case TargetPlatform.fuchsia:
        return 'fuchsia';
    }
  }

  String? _readDataValue(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value == null) {
      return null;
    }
    final stringValue = value.toString().trim();
    return stringValue.isEmpty ? null : stringValue;
  }
}

class LocalNotificationService implements NotificationService {
  const LocalNotificationService(this.reason);

  final String reason;

  @override
  Future<void> initialize() async {
    debugPrint('Notifications disabled: $reason');
  }
}
