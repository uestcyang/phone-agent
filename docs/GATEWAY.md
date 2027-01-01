# Two TLS routes, one agent

[Download the Caddyfile example](../deploy/Caddyfile.example). Both entry points reach the **same** running service and state directory. This keeps device revocation, message IDs, sessions and files consistent across reconnects. A second hostname on the same host cannot survive a host outage.

## Local setup

Start the [Python service](SETUP.md) with its default loopback listeners. From the repository root, use Caddy 2 to inspect the configuration without starting a proxy.

```sh
caddy adapt --config deploy/Caddyfile.example --adapter caddyfile --validate >/dev/null
```

The example listens only on IPv4 loopback, uses a local certificate authority, skips installing its root certificate and disables HTTP redirects. If the ports are available to your service account, run it as a standalone process with `caddy run --config deploy/Caddyfile.example --adapter caddyfile`. Stop with Ctrl+C. Keep it separate from any existing Caddy instance.

| Client request under `/agents/agent_a` | Destination |
| --- | --- |
| WebSocket upgrade at the exact prefix | `8080/ws` |
| GET `/pair/request` and `/pair/poll` | Pairing on port 8080 |
| GET `/healthz`, `/roles`, `/sessions`, `/tasks`, `/widget_summary`, `/v1/access` | Authenticated API on port 8080 |
| POST `/_upload/upload` | `9080/upload` |
| GET or HEAD `/_upload/upload/{day}/{name}` or `/upload/{day}/{name}` | `9080/upload/{day}/{name}` |
| Anything else, including pairing approval and revocation | 404 |

Approve pairing locally with `server/manage.py`. Keep the administrator token on the host. Polling URLs include sensitive pairing IDs. Device credentials travel in Authorization headers. Exclude raw request URLs, headers and bodies from logs on **every** proxy and disable caching.

## Connect an Android client

The example names are reserved for documentation. For a phone, first configure two names that resolve on your trusted network, certificates trusted by Android and a listener bound to the intended private interface. Keep both Python ports private. Restrict gateway access to trusted devices. Never disable TLS verification to make a local certificate work.

Use your own names in the [Android build](SETUP.md) from `app/`.

```sh
flutter build apk --debug \
  --dart-define=PA_PUBLIC_ORIGIN=https://primary.example.test \
  --dart-define=PA_BACKUP_ORIGIN=https://backup.example.test:8443
```

With trusted TLS, a GET of `/agents/agent_a/healthz` without a token should return 401 through either route. A POST to `/agents/agent_a/pair/approve` should return 404. Do not send credentials to an unverified destination. If an upload times out, check its outcome before submitting again.

## Switching behavior

- Two consecutive qualifying connection failures select the other configured route for a subsequent dial. The next reconnect after 15 minutes on standby can try the primary again. A network change resets the preference.
- The confirmed session label changes only after a successful handshake. An authorization error does not count as a route outage.
- A small allowlist of read-only HTTP requests may retry once through the other gateway on network or availability errors. That retry leaves the active session alone.
- Avoid duplicating uploads after an ambiguous error. Inspect the original result first.
