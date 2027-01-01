import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'backend_identity.dart';
import 'transport_routes.dart';
import 'constants.dart';

class DeviceCredentials {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static final Map<String, String> _cache = {};

  static final _legacy = <String>{};

  // Only a still-present 0.1 direct credential can open the original store.
  // Every new pairing gets a separate namespace, including at the same URL.
  static String dataScope(String host, int port, String token) {
    final key = BackendIdentity.credentialKey(host, port);
    if (_legacy.contains(key) && token.isNotEmpty && token == _cache[key]) {
      return '';
    }
    return '_${sha256.convert(utf8.encode('$key\x00$token'))}';
  }

  static String? peek(String host, int port) =>
      _cache[BackendIdentity.credentialKey(host, port)];

  static Future<String?> load(String host, int port) async {
    final ck = BackendIdentity.credentialKey(host, port);
    final cached = _cache[ck];
    if (cached != null) return cached;
    final v = await _storage.read(key: ck);

    if (_cache.containsKey(ck)) return _cache[ck];
    if (v == null || v.isEmpty) return null;
    if (v.startsWith('{')) {
      final entry = jsonDecode(v) as Map<String, dynamic>;
      if (entry['version'] != 2) return null;
      return _cache[ck] = entry['token'] as String;
    }
    if (BackendIdentity.publicOrigin.isNotEmpty ||
        BackendIdentity.role(host, port) == null) {
      return null;
    }
    _legacy.add(ck);
    return _cache[ck] = v;
  }

  static Future<void> save(String host, int port, String token) async {
    final key = BackendIdentity.credentialKey(host, port);
    if (token.isEmpty) throw ArgumentError('Missing credential');
    await _storage.write(
      key: key,
      value: jsonEncode({'version': 2, 'token': token}),
    );
    _legacy.remove(key);
    _cache[key] = token;
  }

  static Future<void> clear(String host, int port) async {
    final key = BackendIdentity.credentialKey(host, port);
    _legacy.remove(key);
    _cache.remove(key);
    await _storage.delete(key: key);
  }
}

String tokenFor(String host, int port) =>
    DeviceCredentials.peek(host, port) ?? '';

class WidgetTokenMirror {
  static const _channel = MethodChannel('org.phoneagent.app/widget_token');

  static Future<void> publish(String token) async {
    try {
      await _channel.invokeMethod('publish', {
        'token': token,
        'wallet_token': '',
        'summary_url': backendUri(
          kDefaultHost,
          kDefaultPort,
          '/widget_summary',
        ).toString(),
        'ack_url': backendUri(
          kDefaultHost,
          kDefaultPort,
          '/pai/ack',
        ).toString(),
      });
    } catch (_) {}
  }

  static Future<void> refresh() async {
    try {
      await _channel.invokeMethod('refresh');
    } catch (_) {}
  }
}
