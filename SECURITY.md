# Security and privacy boundaries

## Trust model

Run a single Core service on loopback. Keep its state directory private. Use a restricted OS account or container for the service and executor. A native CLI can act with all the permissions of its process and any credentials you provide. A text-only device can still send powerful prompts and receive sensitive text.

The local operator approves each pairing. The phone keeps a bearer credential in platform secure storage. The server stores its digest in SQLite. Anyone in possession of the bearer credential can act as the device until revocation. The credential proves possession only. Core provides no biometric identity check, hardware attestation or automatic transfer of trust to a new phone.

## Deployment checklist

- Treat the pairing code, polling ID and administrator token as secrets. Keep approval and revocation on the host. Never put the administrator token in the app.
- Restrict access to both gateways. Each can see requests and device tokens. Use certificates trusted by the client and keep verification enabled. Both paths must reach the same state and executor.
- Exclude URLs, headers, request bodies and results from proxy logs and caches. The client sends device credentials in headers. Pairing IDs still appear in polling URLs.
- Keep device access separate from OS permissions. The file policy controls Core uploads, attachments and downloads. A trusted executor may access other files and networks independently.
- Protect backups, local session caches and task history. Revocation blocks future authenticated access. It cannot recall previous downloads or undo completed work.
- Review the [upgrade notes](docs/SETUP.md#upgrade-from-01) before changing the endpoint, signing key or state directory.

The native device tunnel is disabled in Core. There are no default remote services. Keep generated assets, runtime state, personal paths, credentials, signing materials and deployment configuration out of forks and issue reports. Use synthetic input to report a problem privately to the maintainer.
