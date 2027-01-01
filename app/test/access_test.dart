import 'package:flutter_test/flutter_test.dart';
import 'package:phone_agent_app/access_card.dart';

void main() {
  test('display only grants from the matching role with a known scope', () {
    final caps = <String, dynamic>{
      'submit': true,
      'replay': true,
      'upload': false,
      'download': false,
    };
    final data = {
      'schema': 'phone-agent/access/v1',
      'role': 'agent_a',
      'core_version': '0.2.0',
      'capabilities': caps,
    };
    expect(DeviceAccess.parse(data, 'agent_a')?.files, isFalse);
    expect(DeviceAccess.parse(data, 'other'), isNull);
    caps['upload'] = true;
    expect(DeviceAccess.parse(data, 'agent_a'), isNull);
    caps['download'] = true;
    expect(DeviceAccess.parse(data, 'agent_a')?.files, isTrue);
    data['schema'] = 'unknown';
    expect(DeviceAccess.parse(data, 'agent_a'), isNull);
  });
}
