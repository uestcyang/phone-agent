# Set up Phone Agent Core

Start with one Android client, one trusted executor and one state directory. Try the [continuity demo](../tools/demo_continuity.py) after installing the Python packages to explore pairing and recovery without a phone or model account.

## Server setup

Use Python 3.11 or newer on Linux or macOS. Run these commands from the repository root.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r server/requirements.lock
export PA_ADMIN_TOKEN="$(.venv/bin/python -c 'import secrets; print(secrets.token_urlsafe(32))')"
export PA_STATE_DIR="$PWD/state"
export PA_RUNNER_COMMAND='["python3", "/absolute/path/to/your/executor_adapter.py"]'
.venv/bin/python server/server.py
```

Replace the example adapter path with an executable you control. A token or command missing from the configuration prevents startup. Store the generated administrator token privately and never commit it or give it to the phone. The phone receives a separate revocable device token after approval.

An adapter receives one JSON object on stdin with `session_id`, `message_id`, `text`, `attachments` and recent `history`. It must write `{"text":"response", "files":["relative-artifact.txt"]}` to stdout. Files must be regular, non-hardlinked, non-symlink files within that job's working directory. The server treats prompt text as data, never a shell command.

`server/native_runner.py` adapts a native CLI that reads a prompt from stdin and emits plain text on stdout. Set `PA_RUNNER_COMMAND` to its absolute Python command and explicitly supply `PA_NATIVE_COMMAND_JSON` through `PA_RUNNER_ENV_JSON`. Native CLI flags vary by provider. Use a provider-supported noninteractive invocation. This project does not extract browser cookies, reuse consumer sessions, or bypass provider authorization. An optional `artifacts.json` produced by that CLI is a list of relative output paths.

The executor's default HOME is an isolated job directory and its environment is minimal. Any credentials, HOME override or tool permissions needed by a native executor must be deliberately configured in `PA_RUNNER_ENV_JSON`. Run a powerful executor as a restricted OS account or container and pair only trusted operators.

## Android build and local connection

Use a Flutter SDK compatible with the Dart constraint in `app/pubspec.yaml`, Java 17 and Android SDK 36.

```sh
python3 tools/bootstrap_android.py
cd app
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```

The bootstrap command generates machine-local wrapper/configuration files using your SDK. Keep those files out of Git. No prebuilt APK, private icon, signing key or native bridge binary is shipped.

The default endpoint is `localhost:8080` with attachments on `localhost:9080`. For a USB-connected development device, explicitly authorize ADB and run `adb reverse tcp:8080 tcp:8080` and `adb reverse tcp:9080 tcp:9080`. Keep ADB local. Open the app, request pairing, then approve the code shown on that device from a shell on the server with the same `PA_ADMIN_TOKEN`.

```sh
.venv/bin/python server/manage.py THE_DISPLAYED_CODE
```

The default grant allows text and files. To omit file transfer, use `.venv/bin/python server/manage.py THE_DISPLAYED_CODE --text-only` instead. Keep the device ID returned by approval for revocation. The command accepts only loopback origins and checks server support before approving a grant.

## Remote access

Follow [the gateway guide](GATEWAY.md) for a Caddy example and Android build flags. Use trusted HTTPS for both origins. Point both at the **same service**. Keep its two loopback listeners and all administrative operations private. The primary accepts port 443. The optional standby accepts port 443 or 8443. The default development build uses neither origin.

## Inspect and revoke a grant

Open **设置 → 设备与连接** in Android. The route label follows the established WebSocket session. Refresh queries the service separately. A disconnected session and a valid device grant can coexist.

`GET /v1/access` requires a paired device's bearer token in the Authorization header. A successful response contains only the access schema, server version, role and transport permissions. A text-only response looks like this.

```json
{
  "schema": "phone-agent/access/v1",
  "core_version": "0.2.0",
  "role": "agent_a",
  "capabilities": {"submit": true, "replay": true, "upload": false, "download": false}
}
```

The server rejects attachment submissions, uploads and downloads for text-only devices and omits artifacts from their results. The executor can still use its own files and return text. Limit its OS access separately.

To revoke, replace `DEVICE_ID` with the ID returned on approval and run this command locally with the same administrator token.

```sh
.venv/bin/python server/manage.py --revoke DEVICE_ID
```

## Upgrade from 0.1

1. Finish outstanding work and retrieve files before changing the client. Stop the server. Back up the entire state directory, including SQLite and uploads. Keep the previous build configuration for rollback.
2. Upgrade the server using the same state directory. It adds the file policy to existing device rows, preserves revocations and leaves existing grants file-enabled. Update the client and management command together with the server. Old query-token media URLs no longer work.
3. Keep the Android app identity, signing key, device storage and endpoint. An unchanged local setup can reuse its credential. For a 0.1 TLS build, approve a fresh pairing once. New credentials bind to the configured origins and logical endpoint. Changing those requires another pairing. Switching between the already configured routes does not.
4. A newly paired device gets a new identity. Its old sessions and files remain under the prior grant. Revoke unused grants explicitly. A new pairing does not move previous history.

To roll back, stop the new service and restore both the backup and matching application versions. Writes made after the backup need separate reconciliation. A 0.1 server cannot enforce the new file policy.

## Recovery

Run the [documented checks](VALIDATION.md) with synthetic inputs. An acknowledgement means the server has persisted the request. Results arrive separately. If a running command was interrupted, inspect its effects before deciding whether to issue a new request. `/reset` and `/clear` begin fresh sessions and keep existing persisted history.

See [security boundaries](../SECURITY.md) and [dependency attribution](../THIRD_PARTY.md).
