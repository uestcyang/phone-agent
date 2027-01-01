"""Run the public transport through a restart on loopback, with no provider account."""
import asyncio
import json
import secrets
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

from aiohttp import ClientSession
from aiohttp.test_utils import TestServer

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "server"))
from server import Service

# This fixed synthetic executor appends one byte per invocation across both
# service instances. It cannot select a command from the incoming message.
EXECUTOR = """
import json, sys
from pathlib import Path
request = json.load(sys.stdin)
with Path(sys.argv[1]).open("ab") as counter:
    counter.write(b"x")
Path("result.txt").write_text(request["text"], encoding="utf-8")
print(json.dumps({"text": "ready", "files": ["result.txt"]}))
"""


def check(ok, message):
    if not ok:
        raise RuntimeError(message)


async def frame(ws, kind):
    value = await ws.receive_json(timeout=5)
    check(value["type"] == kind, f"Expected {kind} frame")
    return value


async def exercise(root, client):
    admin = secrets.token_urlsafe(32)
    async def manage(url, *args):
        task = await asyncio.create_subprocess_exec(
            sys.executable, "-IB", str(Path(__file__).resolve().parents[1] / "server" / "manage.py"),
            "--origin", str(url("/")), *args, env={"PA_ADMIN_TOKEN": admin},
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
        )
        try:
            out, _ = await task.communicate()
        finally:
            if task.returncode is None:
                task.kill()
                await task.wait()
        check(task.returncode == 0 and json.loads(out)["ok"], "Local management command failed")

    counter = root / "runs"
    command = [sys.executable, "-IB", "-c", EXECUTOR, str(counter)]

    def endpoint():
        service = Service(root / "state", admin, command, timeout=5)
        return TestServer(service.app, host="127.0.0.1")

    async with endpoint() as first:
        url = first.make_url
        async with client.get(url("/pair/request")) as response:
            request = await response.json()
        pairing = {"pairing_id": request["pairing_id"]}
        await manage(url, request["code"])
        async with client.get(url("/pair/poll"), params=pairing) as response:
            device = await response.json()
        headers = {"Authorization": "Bearer " + device["token"]}
        async with client.ws_connect(url("/ws"), headers=headers) as ws:
            await ws.send_json({"type": "hello"})
            sid = (await frame(ws, "session"))["sid"]
            message = {"sid": sid, "client_message_id": secrets.token_hex(16),
                       "text": "one portable result"}
            await ws.send_json(message)
            ack = await frame(ws, "message_ack")
            check(ack["durable"] and ack["sid"] == sid and
                  ack["client_message_id"] == message["client_message_id"], "Missing receipt")

        # Simulate a client disconnect before reading the result. Wait until the
        # server finishes the job before stopping it, without resubmitting work.
        while True:
            async with client.get(url("/tasks"), headers=headers) as response:
                [task] = (await response.json())["items"]
            check(task["id"] == message["client_message_id"], "Unexpected task")
            if task["state"] == "finished":
                break
            check(task["state"] in {"queued", "started"}, "Executor failed")
            await asyncio.sleep(0.02)

    # A fresh service and HTTP listener reopen the same durable state.
    async with endpoint() as second:
        url = second.make_url
        async with client.ws_connect(url("/ws"), headers=headers) as ws:
            await ws.send_json({"type": "hello", "sid": sid, "last_seq": 0})
            session = await frame(ws, "session")
            check(session["resumed"] and session["sid"] == sid, "Session did not resume")
            start = await frame(ws, "replay_start")
            replay = [await ws.receive_json(timeout=5) for _ in range(start["count"])]
            await frame(ws, "replay_end")
            [reply] = [f for f in replay if f["type"] == "assistant" and f["qid"] == ack["qid"]]
            check(replay[-1]["type"] == "done", "Incomplete replay")
            await ws.send_json(message)
            duplicate = await frame(ws, "message_ack")
            check(duplicate["durable"] and duplicate["qid"] == ack["qid"] and
                  duplicate["status"] == "finished", "Retry did not match the original task")
            [artifact] = reply["media_attachments"]
            download = url(artifact["url"])
            async with client.get(download, headers=headers) as response:
                check(response.status == 200 and await response.read() == message["text"].encode(),
                      "Replayed artifact did not match")

        await manage(url, "--revoke", device["device_id"])
        async with client.get(download, headers=headers) as response:
            check(response.status == 401, "Revoked device retained access")

    check(counter.read_bytes() == b"x", "Expected exactly one executor invocation")


async def main():
    with tempfile.TemporaryDirectory() as tmp, patch.dict("os.environ", PA_RUNNER_ENV_JSON="{}"):
        async with ClientSession() as client, asyncio.timeout(20):
            await exercise(Path(tmp).resolve(), client)
    print("PASS | paired once | resumed after restart | one execution | artifact verified | revoked")


if __name__ == "__main__":
    asyncio.run(main())
