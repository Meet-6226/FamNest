import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<FirebaseMessaging?> configurePush() async {
  const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
  const sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  const app = String.fromEnvironment('FIREBASE_APP_ID');
  const key = String.fromEnvironment('FIREBASE_API_KEY');
  if ([project, sender, app, key].any((value) => value.isEmpty)) return null;
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: key,
      appId: app,
      messagingSenderId: sender,
      projectId: project,
    ),
  );
  return FirebaseMessaging.instance;
}

class AndroidPush {
  AndroidPush(this.messaging, this.api, this.currentSession);
  static const storage = FlutterSecureStorage();
  final FirebaseMessaging messaging;
  final Dio api;
  final Session? Function() currentSession;
  StreamSubscription<String>? changes;
  Future<void> pending = Future<void>.value();

  String key(Session session) => 'famnest.push.${session.user.id}';

  Future<void> enable() async {
    final session = currentSession();
    if (session == null) return;
    final settings = await messaging.requestPermission();
    if (settings.authorizationStatus != AuthorizationStatus.authorized) {
      throw Exception('Notification permission was declined');
    }
    // The sender currently uses FCM registration tokens with Firebase Admin.
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    if (token == null) throw Exception('No device token is available');
    await register(session, token);
    await api.patch<void>(
      '/api/v1/reminders/preferences',
      data: {'pushEnabled': true},
      options: authorization(session),
    );
    await listen(session);
  }

  Future<void> resume() async {
    final session = currentSession();
    if (session == null || await storage.read(key: key(session)) == null) {
      return;
    }
    // The sender currently uses FCM registration tokens with Firebase Admin.
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    if (token != null) await register(session, token);
    await listen(session);
  }

  Future<void> listen(Session session) async {
    await changes?.cancel();
    // ignore: deprecated_member_use
    changes = messaging.onTokenRefresh.listen((token) {
      final active = currentSession();
      if (active == null || active.user.id != session.user.id) return;
      pending = pending.then((_) async {
        try {
          await register(active, token);
        } on Exception {
          // Registration is retried the next time the app starts.
        }
      });
    }, onError: (Object _) {});
  }

  Future<void> register(Session session, String token) async {
    if (currentSession()?.user.id != session.user.id) return;
    final previous = await storage.read(key: key(session));
    await api.post<void>(
      '/api/v1/reminders/devices',
      data: {'token': token},
      options: authorization(session),
    );
    if (previous != null && previous != token) {
      await unregister(session, previous);
    }
    await storage.write(key: key(session), value: token);
  }

  Future<void> unregister(Session session, String token) => api.delete<void>(
    '/api/v1/reminders/devices',
    data: {'token': token},
    options: authorization(session),
  );

  Options authorization(Session session) =>
      Options(headers: {'Authorization': 'Bearer ${session.accessToken}'});

  Future<void> detach() async {
    await changes?.cancel();
    changes = null;
    await pending;
    final session = currentSession();
    if (session == null) return;
    final token = await storage.read(key: key(session));
    if (token == null) return;
    try {
      await unregister(session, token);
    } on DioException {
      try {
        // ignore: deprecated_member_use
        await messaging.deleteToken();
      } on Exception {
        // An offline logout can leave a token until Firebase invalidates it.
      }
    }
    await storage.delete(key: key(session));
  }
}
