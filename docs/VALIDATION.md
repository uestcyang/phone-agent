# Core 0.2.0 validation

| Check | Result | Scope |
| --- | --- | --- |
| Python test suite | 40 passed on Linux and the same 40 passed on macOS | Loopback HTTP and WebSocket, SQLite, synthetic commands |
| Continuity demo | Passed on Linux and macOS | One pairing, durable receipt, disconnect, restart, replay, one execution, artifact verification and revocation |
| Flutter tests | 17 passed | Pairing scope, access display parsing, outbox semantics, routing decisions and mocked HTTP responses |
| Dart analysis | No errors or warnings, four informational lints | Three empty catch blocks and one enum naming suggestion |
| Android debug APK | Compiled locally | Flutter build with the default local configuration |

## Reproduce

Use Python 3.11 or newer. Follow [setup](SETUP.md) for the Android SDK and Flutter requirements.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r server/requirements.lock
.venv/bin/python -B -m unittest discover -s server/tests -v
.venv/bin/python -IB tools/demo_continuity.py
python3 tools/bootstrap_android.py
cd app
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```

The demo exercises the local operator CLI, real sockets and a synthetic child process. It finishes the task before restarting the service, then verifies the original receipt and artifact after replay. A separate recovery test checks the handling of interrupted jobs.

The client tests cover a fresh pairing leaving the previous device's draft, session and pending messages behind. They check that authorization failures do not trigger failover and that upload requests are never automatically retried. The server tests cover revocation and the schema migration from a pre-policy database.

The TLS gateway configuration is an example. This release has no physical-device UI run, live dual-gateway outage test or commercial model integration result. The Android build reports a future Kotlin plugin compatibility warning for `file_picker` and `package_info_plus`. No APK is distributed.
