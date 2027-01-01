# Phone Agent Core 0.2.0

Use two trusted HTTPS paths to reach one self-hosted agent. Check the active connection and file permissions on Android. Try the full disconnect and recovery workflow without a phone or a model key.

## Changes

- Select a standby on repeated connection failures. Keep authorization failures on the original path and avoid automatic upload retries.
- Inspect the confirmed WebSocket route and the current server grant in Android settings.
- Approve a text-only device with `--text-only`. Revoke a device from the host with `--revoke DEVICE_ID`.
- Separate local history, drafts, pending sends and media caches by pairing. Use Authorization headers for file access.
- Reproduce an acknowledged task surviving a disconnect and a service restart with `tools/demo_continuity.py`.

## Before upgrading

Back up the state directory and finish pending work first. Upgrade the server, operator CLI and app together. Existing database grants retain their file access and revoked devices stay revoked. Legacy media links with query credentials stop working.

Unchanged local defaults can reuse their existing pairing. A 0.1 TLS build needs one fresh pairing. Changing the trusted endpoints also requires pairing again. A new identity has separate history. Moving between the two configured paths keeps the same pairing.

## Verification

The same 40 server tests and continuity demo passed on Linux and macOS. All 17 Flutter tests passed and the Android debug build compiled. The gateway example and the Android UI still need validation in your own environment.

Source only, distributed under the MIT license. The ZIP and SHA-256 file cover the public source tree. No APK, signing material, hosted service or private configuration is included.

[中文说明](https://github.com/uestcyang/phone-agent/blob/v0.2.0/README.zh-CN.md) · [Setup and migration](https://github.com/uestcyang/phone-agent/blob/v0.2.0/docs/SETUP.md) · [Gateway](https://github.com/uestcyang/phone-agent/blob/v0.2.0/docs/GATEWAY.md) · [Validation](https://github.com/uestcyang/phone-agent/blob/v0.2.0/docs/VALIDATION.md)
