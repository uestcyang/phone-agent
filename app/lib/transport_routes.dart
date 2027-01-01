import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';

import 'backend_identity.dart';

enum TransportPath { vps, standby, direct }

class _RouteState {
  TransportPath path = TransportPath.vps;
  int failures = 0;
  DateTime? retryPublicAfter;
}

class TransportRoutes {
  static const configuredOrigin = BackendIdentity.publicOrigin;
  static const configuredBackupOrigin = BackendIdentity.backupOrigin;
  static final instance = TransportRoutes(
    origin: configuredOrigin,
    backupOrigin: configuredBackupOrigin,
  );
  final Uri? origin;
  final Uri? backupOrigin;
  final DateTime Function() clock;
  final Map<String, _RouteState> _states = {};

  TransportRoutes({
    String origin = '',
    String backupOrigin = '',
    String profile = 'default',
    DateTime Function()? clock,
  }) : origin = _validated(origin),
       backupOrigin = _validated(backupOrigin, backup: true),
       clock = clock ?? DateTime.now {
    if (this.origin != null && profile != 'default') {
      throw ArgumentError('Unsupported public transport profile');
    }
    if (this.backupOrigin != null &&
        (this.origin == null || this.origin == this.backupOrigin)) {
      throw ArgumentError('Standby requires a distinct primary HTTPS origin');
    }
  }

  static Uri? _validated(String value, {bool backup = false}) {
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !RegExp(r'^https://[^\s/?#@\\%]+/?$').hasMatch(value) ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        (uri.port != 443 && !(backup && uri.port == 8443)) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw ArgumentError(
        'Ingress must be a plain HTTPS origin on an allowed TLS port',
      );
    }
    return uri.replace(path: '');
  }

  bool supports(String host, int port) =>
      origin != null && BackendIdentity.role(host, port) != null;
  bool supportsStandby(String host, int port) =>
      supports(host, port) && backupOrigin != null;
  _RouteState _state(String host, int port) =>
      _states.putIfAbsent(BackendIdentity.role(host, port)!, _RouteState.new);
  TransportPath path(String host, int port) =>
      supports(host, port) ? _state(host, port).path : TransportPath.direct;

  void networkChanged(String host, int port) {
    if (!supports(host, port)) return;
    final s = _state(host, port);
    s.path = TransportPath.vps;
    s.failures = 0;
    s.retryPublicAfter = null;
  }

  Uri uri(
    String host,
    int port,
    String relative, {
    bool upload = false,
    bool websocket = false,
    TransportPath? via,
  }) {
    // Check before URI parsing can resolve dot segments or normalize slashes.
    final rawPath = relative.split('?').first;
    if (!rawPath.startsWith('/') ||
        rawPath.startsWith('//') ||
        rawPath.contains('\\') ||
        RegExp(r'%(?:25|2f|5c)', caseSensitive: false).hasMatch(rawPath) ||
        Uri.decodeComponent(rawPath).split('/').contains('..')) {
      throw ArgumentError('Invalid backend path');
    }
    final rel = Uri.parse(relative);
    if (rel.hasScheme ||
        rel.hasAuthority ||
        rel.hasFragment ||
        rel.queryParameters.containsKey('token') ||
        !rel.path.startsWith('/') ||
        rel.pathSegments.any((segment) => segment == '..')) {
      throw ArgumentError('Backend paths must be relative absolute paths');
    }
    final selected = via ?? path(host, port);
    if (origin != null &&
        (!supports(host, port) || selected == TransportPath.direct)) {
      throw ArgumentError('Public transport cannot use a direct endpoint');
    }
    if (origin == null && selected != TransportPath.direct) {
      throw ArgumentError('No public ingress configured');
    }
    if (selected == TransportPath.standby && !supportsStandby(host, port)) {
      throw ArgumentError('No public standby for this backend');
    }
    if (supports(host, port) && selected != TransportPath.direct) {
      final role = BackendIdentity.role(host, port)!;
      final target = selected == TransportPath.standby
          ? backupOrigin!
          : origin!;
      return target.replace(
        scheme: websocket ? 'wss' : 'https',
        path:
            '/agents/$role${websocket ? '' : '${upload ? '/_upload' : ''}${rel.path}'}',
        query: rel.hasQuery ? rel.query : null,
      );
    }
    return Uri(
      scheme: websocket ? 'ws' : 'http',
      host: host,
      port: upload ? port + 1000 : port,
      path: rel.path,
      query: rel.hasQuery ? rel.query : null,
    );
  }

  Uri websocket(String host, int port) {
    if (supports(host, port)) {
      final s = _state(host, port);
      if (s.path != TransportPath.vps &&
          s.retryPublicAfter != null &&
          !clock().isBefore(s.retryPublicAfter!)) {
        s.path = TransportPath.vps;
        s.failures = 0;
      }
    }
    return uri(host, port, '/ws', websocket: true);
  }

  void connected(String host, int port, Uri attempted) {
    final route = attemptedPath(host, port, attempted);
    if (supports(host, port) && route != null) {
      final s = _state(host, port);
      s.path = route;
      s.failures = 0;
      s.retryPublicAfter = route == TransportPath.vps
          ? null
          : s.retryPublicAfter ?? clock().add(const Duration(minutes: 15));
    }
  }

  TransportPath? attemptedPath(String host, int port, Uri attempted) {
    if (origin != null && !supports(host, port)) return null;
    for (final route in [
      if (origin == null) TransportPath.direct else TransportPath.vps,
      if (supportsStandby(host, port)) TransportPath.standby,
    ]) {
      final expected = uri(host, port, '/ws', websocket: true, via: route);
      if (attempted == expected) {
        return route;
      }
    }
    return null;
  }

  void failed(
    String host,
    int port,
    Uri attempted, {
    bool authentication = false,
  }) {
    if (!supportsStandby(host, port)) return;
    final s = _state(host, port);
    if (attemptedPath(host, port, attempted) != s.path) return;
    if (authentication) {
      s.failures = 0;
      return;
    }
    if (++s.failures >= 2) {
      s.path = _alternate(s.path);
      s.retryPublicAfter = s.path == TransportPath.standby
          ? clock().add(const Duration(minutes: 15))
          : null;
      s.failures = 0;
    }
  }

  static TransportPath _alternate(TransportPath current) =>
      current == TransportPath.vps ? TransportPath.standby : TransportPath.vps;

  // Pair requests create state. Other GET actions may also mutate the server,
  // so retry only known read endpoints and only on availability failures.
  Future<http.Response> get(
    String host,
    int port,
    String relative, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 8),
    http.Client? client,
  }) async {
    if (RegExp(
      r'^/(pair/(approve|revoke)|pai/(ack|retry)|reset)([/?]|$)',
    ).hasMatch(relative)) {
      throw ArgumentError(
        'Actions must use an explicit transport without automatic retry',
      );
    }
    final first = path(host, port);
    final read = relative.split('?').first;
    final retry =
        supportsStandby(host, port) &&
        (const {'/healthz', '/roles', '/tasks', '/v1/access'}.contains(read) ||
            read.startsWith('/tasks/'));
    Future<http.Response> once(TransportPath via) => requestOnce(
      'GET',
      host,
      port,
      relative,
      via: via,
      headers: headers,
      client: client,
      timeout: timeout,
    );
    if (!retry) return once(first);
    try {
      final response = await once(first);
      if (response.statusCode < 502 || response.statusCode > 504) {
        return response;
      }
    } catch (error) {
      if (error is! TimeoutException &&
          error is! SocketException &&
          error is! http.ClientException) {
        rethrow;
      }
    }
    return once(_alternate(first));
  }

  Future<http.Response> requestOnce(
    String method,
    String host,
    int port,
    String relative, {
    bool upload = false,
    TransportPath? via,
    Map<String, String>? headers,
    List<int>? body,
    Duration timeout = const Duration(seconds: 8),
    http.Client? client,
  }) async {
    final target = uri(host, port, relative, upload: upload, via: via);
    final request = http.Request(method, target)..followRedirects = false;
    if (headers != null) request.headers.addAll(headers);
    if (body != null) request.bodyBytes = body;
    final c = client ?? http.Client();
    try {
      return await c
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } finally {
      if (client == null) c.close();
    }
  }

  IOWebSocketChannel openChannel(
    String host,
    int port,
    Uri target,
    String token,
  ) {
    if (attemptedPath(host, port, target) == null) {
      throw ArgumentError('Unconfigured WebSocket endpoint');
    }
    return IOWebSocketChannel(_upgrade(target, token));
  }

  static Future<WebSocket> _upgrade(Uri target, String token) async {
    final client = _HandshakeClient();
    try {
      return await WebSocket.connect(
        target.toString(),
        headers: {'Authorization': 'Bearer $token'},
        customClient: client,
      ).timeout(const Duration(seconds: 8));
    } finally {
      // Successful upgrades have already detached their socket.
      client.close(force: true);
    }
  }
}

// WebSocket.connect uses HttpClient.openUrl for the HTTP Upgrade exchange.
// Do not follow a redirect with the pairing credential, even on the same host.
class _HandshakeClient implements HttpClient {
  final HttpClient _delegate = HttpClient();

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      (await _delegate.openUrl(method, url))..followRedirects = false;

  @override
  void close({bool force = false}) => _delegate.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uri backendUri(String host, int port, String path, {bool upload = false}) =>
    TransportRoutes.instance.uri(host, port, path, upload: upload);
