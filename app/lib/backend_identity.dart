import 'constants.dart';

class BackendIdentity {
  static const publicOrigin = String.fromEnvironment('PA_PUBLIC_ORIGIN');
  static const backupOrigin = String.fromEnvironment('PA_BACKUP_ORIGIN');
  static const endpointHost = kDefaultHost;
  static const ports = <String, int>{'agent_a': kDefaultPort};
  static String? role(String host, int port) =>
      host == endpointHost && port == kDefaultPort ? 'agent_a' : null;
  // Older installations keyed both local and public credentials by host:port.
  // Never import an ambiguous local credential into a new TLS trust boundary.
  static String credentialKey(
    String host,
    int port, {
    String primary = publicOrigin,
    String standby = backupOrigin,
  }) {
    final endpoint = '${Uri.encodeComponent(host)}:$port';
    if (primary.isEmpty && standby.isEmpty) return 'device_token_$endpoint';
    String originKey(String value) =>
        value.isEmpty ? '' : Uri.encodeComponent(Uri.parse(value).origin);
    return 'device_token_tls_${originKey(primary)}:${originKey(standby)}:$endpoint';
  }
}
