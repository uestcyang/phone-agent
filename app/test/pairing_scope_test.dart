import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_agent_app/backend_identity.dart';
import 'package:phone_agent_app/device_credentials.dart';
import 'package:phone_agent_app/local_store.dart';
import 'package:phone_agent_app/message_outbox.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a new pairing cannot inherit session, draft or pending sends',
    () async {
      const host = 'localhost';
      const port = 8080;
      const role = 'agent_a';
      const sid = 'synthetic-session';
      final key = BackendIdentity.credentialKey(host, port);
      FlutterSecureStorage.setMockInitialValues({
        key: 'legacy-test-credential',
      });
      SharedPreferences.setMockInitialValues({
        'current_sid_$role': sid,
        'current_last_seq_$role': 7,
        'input_draft_$role': 'draft',
      });
      final dir = await Directory.systemTemp.createTemp('agent-pair-test-');
      addTearDown(() async {
        await DeviceCredentials.clear(host, port);
        await dir.delete(recursive: true);
      });
      final legacy = await LocalStore.forEndpoint(host, port);
      expect(legacy.scope, isEmpty);
      expect(await legacy.loadCurrentSession(role), (sid, 7));
      final previous = MessageOutbox('$key:$role:false', directory: dir);
      await previous.enqueue(sid, 'synthetic input');

      await DeviceCredentials.save(host, port, 'replacement-test-credential');
      final current = await LocalStore.forEndpoint(host, port);
      expect(current.scope, isNotEmpty);
      expect(await current.loadCurrentSession(role), (null, 0));
      expect(await current.loadDraft(role), isNull);
      final queued = MessageOutbox(
        '$key${current.scope}:$role:false',
        directory: dir,
      );
      expect(await queued.pending(sid), isEmpty);
      expect(await previous.pending(sid), hasLength(1));
      expect(await legacy.loadDraft(role), 'draft');

      await current.saveCurrentSession(role, sid, 1);
      await DeviceCredentials.save(host, port, 'next-test-credential');
      final next = await LocalStore.forEndpoint(host, port);
      expect(next.scope, isNot(current.scope));
      expect(await next.loadCurrentSession(role), (null, 0));
      expect(await current.loadCurrentSession(role), (sid, 1));
    },
  );
}
