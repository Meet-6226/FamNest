import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session, Supabase;

const apiUrl = String.fromEnvironment('API_URL');
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

final authProvider = Provider((ref) => Supabase.instance.client.auth);
final dioProvider = Provider((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: apiUrl,
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});

final familyApiProvider = Provider(
  (ref) => FamilyApi(
    ref.watch(dioProvider),
    () => ref.read(authProvider).currentSession,
  ),
);

class FamilyApi {
  FamilyApi(this.dio, this.session);
  final Dio dio;
  final Session? Function() session;

  Future<T> request<T>(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? query,
    Map<String, dynamic>? body,
    Uint8List? file,
  }) async {
    final current = session();
    if (current == null) throw StateError('Sign in to continue.');
    final response = await dio.request<Map<String, dynamic>>(
      '/api/v1$path',
      queryParameters: query,
      data: file == null ? body : Stream<Uint8List>.value(file),
      options: Options(
        method: method,
        contentType: file == null
            ? Headers.jsonContentType
            : 'application/octet-stream',
        headers: {
          'Authorization': 'Bearer ${current.accessToken}',
          if (file != null) Headers.contentLengthHeader: file.length,
        },
      ),
    );
    if (session()?.user.id != current.user.id) {
      throw StateError('The session changed.');
    }
    return response.data!['data'] as T;
  }

  static String message(Object error) {
    if (error is StateError) return error.message;
    if (error is! DioException) {
      return 'Could not finish the request. Try again.';
    }
    return switch (error.response?.statusCode) {
      400 => 'Check the values and try again.',
      401 => 'This session has expired. Sign in again.',
      403 || 404 => 'This item is unavailable or you no longer have access.',
      409 => 'The item changed or a limit was reached. Reload and try again.',
      413 => 'Choose a file no larger than 5 MB.',
      415 => 'Choose a readable PDF, JPEG, or PNG.',
      503 => 'This service is temporarily unavailable.',
      _ => 'Could not connect. Check your connection and try again.',
    };
  }
}
