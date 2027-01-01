"""Approve a pairing or revoke a device on the local host."""
import argparse
import json
import os
import urllib.error
import urllib.parse
import urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("code", nargs="?", help="Pairing code displayed by the phone")
    action.add_argument("--revoke", metavar="DEVICE_ID", help="Revoke the specified device")
    parser.add_argument("--origin", default="http://127.0.0.1:8080")
    parser.add_argument("--text-only", action="store_true",
                        help="Disable attachment uploads and artifact downloads for this pairing")
    args = parser.parse_args()
    if args.text_only and args.revoke:
        parser.error("--text-only applies to approval only")
    url = urllib.parse.urlsplit(args.origin)
    if (url.scheme not in ("http", "https") or url.hostname not in ("localhost", "127.0.0.1", "::1")
            or url.username is not None or url.query or url.fragment or url.path not in ("", "/")):
        parser.error("Use the local server's loopback origin")
    token = os.environ.get("PA_ADMIN_TOKEN", "")
    if len(token) < 24:
        raise SystemExit("PA_ADMIN_TOKEN must be configured")
    if args.revoke is not None:
        if not args.revoke or not args.revoke.isascii():
            parser.error("Provide the device ID returned at approval")
        payload = {"device_id": args.revoke}
        endpoint = "/pair/revoke"
    else:
        payload = {"code": args.code, "file_transfer": not args.text_only}
        endpoint = "/pair/approve"
    body = json.dumps(payload).encode()
    req = urllib.request.Request(args.origin.rstrip("/") + endpoint, data=body, method="POST",
                                 headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    if args.revoke is None:
        health = urllib.request.Request(args.origin.rstrip("/") + "/healthz",
                                        headers={"Authorization": "Bearer " + token})
        with opener.open(health, timeout=10) as response:
            capabilities = json.load(response).get("capabilities", {})
        if capabilities.get("device_file_policy") is not True:
            raise SystemExit("Upgrade the server to 0.2 before approving a device.")
    with opener.open(req, timeout=10) as response:
        result = json.load(response)
    if args.revoke is None and result.get("file_transfer") is not (not args.text_only):
        raise SystemExit("Unconfirmed scope. Check server compatibility and revoke the pairing before use.")
    print(json.dumps(result))


if __name__ == "__main__":
    try:
        main()
    except urllib.error.HTTPError as e:
        raise SystemExit(f"Local service refused the request (HTTP {e.code}).") from None
    except (OSError, ValueError):
        raise SystemExit("Cannot confirm the response. Check the local server and pairing status.") from None
