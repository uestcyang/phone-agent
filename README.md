# Phone Agent

**Send a job from Android, put the phone away, and come back for the result.** Phone Agent gives an existing agent CLI a self-hosted mobile client. Your CLI keeps its tools, model and execution loop.

[中文](README.zh-CN.md) · [Setup](docs/SETUP.md) · [Gateway](docs/GATEWAY.md) · [Validation](docs/VALIDATION.md) · [Security](SECURITY.md) · [MIT](LICENSE)

## Try a dropped connection

Run the demo on Linux or macOS with Python 3.11+. It uses temporary storage, real local HTTP and WebSocket connections, and a synthetic executor. No phone, API key or model account is required.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r server/requirements.lock
.venv/bin/python -IB tools/demo_continuity.py
```

The client disconnects as soon as it receives a durable acknowledgement. The executor finishes. The demo then restarts the service on a new port, resumes the session, submits the same message ID, verifies the downloaded artifact and revokes access. A counter checks that the command ran once.

> PASS | paired once | resumed after restart | one execution | artifact verified | revoked

## What's new in Core 0.2

| Situation | Behavior |
| --- | --- |
| The primary gateway stops responding | The Android client can reconnect through a configured standby. A failed authorization never selects a different route. |
| You want to check which path is working | Settings shows the confirmed session route and the device's current file grant separately. |
| A device should only exchange text | Approve with `--text-only`. Core refuses file uploads, downloads and message attachments. |
| You need to retire a device | Run `server/manage.py --revoke DEVICE_ID` on the host. The same decision applies across both routes. |

## One service behind both paths

```mermaid
flowchart TD
    Phone["Android · Flutter"] --> Direct["Local USB"]
    Phone --> Primary["Primary HTTPS"]
    Phone -.-> Backup["Standby HTTPS"]
    Direct --> Core["Phone Agent Core"]
    Primary --> Core
    Backup --> Core
    Core <--> State[("SQLite + artifacts")]
    Core --> Adapter["JSON adapter"]
    Adapter --> CLI["Your agent CLI"]
```

Choose local development over USB or configure trusted TLS gateways. The two gateways share one service, queue and state directory. A second gateway protects against an ingress outage. The executor host still needs to be available.

A durable receipt means the request was stored. Completion is a separate event. Reconnecting replays the stored events. A matching retry reuses the receipt. Reusing an ID with different content is rejected. If the server stops **during execution**, inspect the job before resuming it. Core never automatically repeats an interrupted command.

## Run your own executor

1. [Configure the service and build Android](docs/SETUP.md). The default build targets localhost.
2. Pair the device from the host. Use [the gateway example](docs/GATEWAY.md) for remote access.
3. Plug in a trusted JSON adapter or [the stdin/stdout CLI adapter](server/native_runner.py). Run it with restricted OS permissions.

**Upgrading from 0.1?** Back up the state directory and upgrade both ends. A TLS build needs a fresh pairing once. A fresh pairing gets a separate history. Review the [migration guide](docs/SETUP.md#upgrade-from-01) before you switch.

Core is a source release. Bring your own executor, credentials and signing configuration. The public project includes one generic agent and no hosted service, personal presets, device-control tunnel or prebuilt APK.

[Release notes](docs/RELEASE_NOTES_v0.2.0.md) · [Contributing](CONTRIBUTING.md) · Related projects [DeepMemo](https://github.com/uestcyang/deepmemo) and [Coldstore](https://github.com/uestcyang/coldstore)
