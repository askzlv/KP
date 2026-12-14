import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiClient {
  static const _baseKey = 'api_base_url';
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _userKey = 'user_json';

  static String get defaultBaseUrl {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:5000/api';
    }
    return 'http://127.0.0.1:5000/api';
  }

  String baseUrl = defaultBaseUrl;
  String? accessToken;
  String? refreshToken;
  Map<String, dynamic>? user;

  bool get isLoggedIn => accessToken != null && user != null;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = prefs.getString(_baseKey) ?? defaultBaseUrl;
    accessToken = prefs.getString(_accessKey);
    refreshToken = prefs.getString(_refreshKey);
    final rawUser = prefs.getString(_userKey);
    if (rawUser != null) {
      final decoded = jsonDecode(rawUser);
      if (decoded is Map<String, dynamic>) {
        user = decoded;
      }
    }
  }

  Future<void> _saveSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_baseKey, baseUrl);
    if (accessToken != null) {
      await prefs.setString(_accessKey, accessToken!);
    }
    if (refreshToken != null) {
      await prefs.setString(_refreshKey, refreshToken!);
    }
    if (user != null) {
      await prefs.setString(_userKey, jsonEncode(user));
    }
  }

  Future<void> setBaseUrl(String value) async {
    var next = value.trim();
    while (next.endsWith('/')) {
      next = next.substring(0, next.length - 1);
    }
    baseUrl = next.isEmpty ? defaultBaseUrl : next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_baseKey, baseUrl);
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/auth/token'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'username': username, 'password': password}),
        )
        .timeout(const Duration(seconds: 15));
    final payload = _decode(response);
    if (response.statusCode != 200) {
      throw ApiException(_errorMessage(payload), statusCode: response.statusCode);
    }
    accessToken = payload['access_token'] as String?;
    refreshToken = payload['refresh_token'] as String?;
    final rawUser = payload['user'];
    if (rawUser is Map<String, dynamic>) {
      user = rawUser;
    }
    if (accessToken == null || user == null) {
      throw ApiException('Сервер вернул неполный ответ авторизации.');
    }
    await _saveSession();
    return user!;
  }

  Future<void> logout() async {
    final rawRefresh = refreshToken;
    if (rawRefresh != null) {
      try {
        await http
            .post(
              Uri.parse('$baseUrl/auth/logout'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'refresh_token': rawRefresh}),
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        // Локальный выход важнее сетевой ошибки.
      }
    }
    accessToken = null;
    refreshToken = null;
    user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accessKey);
    await prefs.remove(_refreshKey);
    await prefs.remove(_userKey);
  }

  Future<dynamic> get(String path) async {
    return _request('GET', path);
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    return _request('POST', path, body: body);
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool retried = false,
  }) async {
    final token = accessToken;
    if (token == null) {
      throw ApiException('Требуется вход в приложение.', statusCode: 401);
    }
    final uri = Uri.parse('$baseUrl$path');
    late http.Response response;
    try {
      final headers = {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
      if (method == 'GET') {
        response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
      } else {
        response = await http
            .post(uri, headers: headers, body: jsonEncode(body ?? {}))
            .timeout(const Duration(seconds: 20));
      }
    } catch (error) {
      throw ApiException('Нет связи с сервером: $error');
    }

    if (response.statusCode == 401 && !retried) {
      final refreshed = await _refresh();
      if (refreshed) {
        return _request(method, path, body: body, retried: true);
      }
    }

    final payload = _decode(response);
    if (response.statusCode >= 400) {
      throw ApiException(_errorMessage(payload), statusCode: response.statusCode);
    }
    return payload;
  }

  Future<bool> _refresh() async {
    final rawRefresh = refreshToken;
    if (rawRefresh == null) {
      return false;
    }
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': rawRefresh}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        return false;
      }
      final payload = _decode(response);
      final nextAccess = payload['access_token'];
      final nextRefresh = payload['refresh_token'];
      if (nextAccess is! String || nextRefresh is! String) {
        return false;
      }
      accessToken = nextAccess;
      refreshToken = nextRefresh;
      await _saveSession();
      return true;
    } catch (_) {
      return false;
    }
  }

  dynamic _decode(http.Response response) {
    if (response.bodyBytes.isEmpty) {
      return <String, dynamic>{};
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      return <String, dynamic>{'error': {'message': 'Некорректный ответ сервера.'}};
    }
  }

  String _errorMessage(dynamic payload) {
    if (payload is Map<String, dynamic>) {
      final error = payload['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message'] as String;
      }
      if (payload['message'] is String) {
        return payload['message'] as String;
      }
    }
    return 'Ошибка запроса к серверу.';
  }
}
