import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phone_agent_app/backend_identity.dart';
import 'package:phone_agent_app/transport_routes.dart';

const _primary = 'https://primary.example.invalid';
const _standby = 'https://backup.example.invalid:8443';
const _host = 'localhost';
const _port = 8080;

void main() {
  test(
    'pairing scope includes both canonical origins and the logical endpoint',
    () {
      String key(String primary, [String standby = '']) =>
          BackendIdentity.credentialKey(
            _host,
            _port,
            primary: primary,
            standby: standby,
          );
      expect(key(''), 'device_token_localhost:8080');
      expect(key(_primary), key('$_primary:443/'));
      expect({
        key(''),
        key(_primary),
        key(_primary, _standby),
        key('https://other.example.invalid', _standby),
      }, hasLength(4));
    },
  );

  test('TLS configuration rejects untrusted routes, paths and downgrades', () {
    expect(() => TransportRoutes(backupOrigin: _standby), throwsArgumentError);
    expect(
      () => TransportRoutes(origin: _primary, backupOrigin: '$_primary/'),
      throwsArgumentError,
    );
    final routes = TransportRoutes(origin: _primary);
    final uri = routes.websocket(_host, _port);
    for (var i = 0; i < 5; i++) {
      routes.failed(_host, _port, uri);
    }
    expect(routes.websocket(_host, _port).scheme, 'wss');
    expect(
      () => routes.uri(_host, _port, '/healthz', via: TransportPath.direct),
      throwsArgumentError,
    );
    expect(
      () => routes.uri('other.example.invalid', _port, '/roles'),
      throwsArgumentError,
    );
    expect(
      routes.attemptedPath(_host, _port, uri.replace(query: 'extra=1')),
      isNull,
    );
    for (final path in [
      '//other.example.invalid/',
      '/upload/%2e%2e/admin',
      '/upload/..%2fadmin',
      '/upload/%252e%252e/admin',
      '/upload/a?token=x',
      '/x#y',
    ]) {
      expect(
        () => routes.uri(_host, _port, path),
        throwsArgumentError,
        reason: path,
      );
    }
  });

  test('two consecutive outages select standby until a later reconnect', () {
    var now = DateTime.utc(2025);
    final routes = TransportRoutes(
      origin: _primary,
      backupOrigin: _standby,
      clock: () => now,
    );
    final primary = routes.websocket(_host, _port);
    void fail({bool auth = false}) =>
        routes.failed(_host, _port, primary, authentication: auth);
    fail();
    fail(auth: true);
    fail();
    expect(routes.websocket(_host, _port), primary);
    fail();
    final backup = routes.websocket(_host, _port);
    expect(
      backup.toString(),
      'wss://backup.example.invalid:8443/agents/agent_a',
    );
    routes.connected(_host, _port, backup);
    expect(
      routes.uri(_host, _port, '/upload', upload: true).toString(),
      '$_standby/agents/agent_a/_upload/upload',
    );
    now = now.add(const Duration(minutes: 15));
    expect(routes.websocket(_host, _port), primary);
  });

  test(
    'only read endpoints retry once, without moving the paired socket',
    () async {
      final routes = TransportRoutes(origin: _primary, backupOrigin: _standby);
      final origins = <String>[];
      final client = MockClient((request) async {
        expect(request.followRedirects, isFalse);
        origins.add(request.url.origin);
        return http.Response('', origins.length == 1 ? 503 : 200);
      });
      final result = await routes.get(_host, _port, '/healthz', client: client);
      expect(result.statusCode, 200);
      expect(origins, [_primary, _standby]);
      expect(routes.path(_host, _port), TransportPath.vps);
    },
  );

  test('no retry for auth errors, redirects, pairing, or uploads', () async {
    final routes = TransportRoutes(origin: _primary, backupOrigin: _standby);
    final codes = [301, 307, 401, 403, 429, 503, 503];
    var count = 0;
    final client = MockClient((request) async {
      expect(request.followRedirects, isFalse);
      expect(request.url.origin, _primary);
      return http.Response('', codes[count++]);
    });
    for (final code in codes.take(5)) {
      expect(
        (await routes.get(_host, _port, '/roles', client: client)).statusCode,
        code,
      );
    }
    await routes.get(_host, _port, '/pair/request', client: client);
    await routes.requestOnce(
      'POST',
      _host,
      _port,
      '/upload',
      upload: true,
      body: [1],
      client: client,
    );
    expect(count, codes.length);
  });
}
