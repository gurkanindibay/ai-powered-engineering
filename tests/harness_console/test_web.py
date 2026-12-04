"""HTTP endpoint, SSE, loopback-only, and CSRF/Origin security tests for web.py."""
from __future__ import annotations

import json
import re
import socket
import threading
import unittest
import urllib.error
import urllib.request
from unittest import mock

from scripts.harness_console.store import ConsoleError
from scripts.harness_console.web import create_server
from scripts.harness_console import websocket as ws
from tests.harness_console.fixtures import SyntheticHarnessEnv


class ConsoleWebTests(unittest.TestCase):
    def setUp(self) -> None:
        self.env = SyntheticHarnessEnv()
        self.service = self.env.make_service()
        self.server = create_server(self.service, host="127.0.0.1", port=0)
        self.port = self.server.server_address[1]
        self.base_url = f"http://127.0.0.1:{self.port}"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2.0)
        self.service.close()
        self.env.cleanup()

    def _request(
        self,
        path: str,
        *,
        method: str = "GET",
        body: bytes | None = None,
        headers: dict[str, str] | None = None,
    ) -> tuple[int, dict[str, str], bytes]:
        req = urllib.request.Request(
            f"{self.base_url}{path}",
            data=body,
            method=method,
            headers=headers or {},
        )
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                return resp.status, dict(resp.headers.items()), resp.read()
        except urllib.error.HTTPError as err:
            try:
                return err.code, dict(err.headers.items()), err.read()
            finally:
                err.close()

    def test_refuses_non_loopback_bind(self) -> None:
        with self.assertRaises(ConsoleError):
            create_server(self.service, host="0.0.0.0", port=0)
        with self.assertRaises(ConsoleError):
            create_server(self.service, host="192.168.1.50", port=0)

    def test_get_endpoints_and_sse_stream(self) -> None:
        status, _, body = self._request("/")
        self.assertEqual(status, 200)
        self.assertIn(b"Harness Control Console", body)
        self.assertIn(b"Service status &amp; controls", body)
        html = body.decode("utf-8")
        self.assertIn('id="status-bar"', html)
        self.assertIn('id="pause-toggle"', html)
        tabs = re.findall(r'data-tab="(\w+)"', html)
        self.assertEqual(tabs, ["overview", "reviews", "providers", "policies", "activity"])
        for panel in tabs:
            self.assertEqual(html.count(f'data-panel="{panel}"'), 1)
        self.assertLess(html.index('id="attention-body"'), html.index('id="board-body"'))
        self.assertEqual(html.count('id="receipts-body"'), 1)
        self.assertIn('id="detail-drawer"', html)
        for control in ("detail-takeover", "detail-kill", "detail-approve", "detail-handover", "detail-steer"):
            self.assertIn(f'id="{control}"', html)
        for removed in ("ctl-issue", "ctl-run", "Operator Intervention", "Gate Tier", "IDE Pickup Queue", "Coordinator log stream", "Correlated Tokens"):
            self.assertNotIn(removed, html)
        self.assertIn("Require human approval for risk level", html)
        self.assertIn("Waiting for an IDE session", html)

        status, _, body = self._request("/healthz")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)["status"], "ok")

        status, _, body = self._request("/api/status")
        self.assertEqual(status, 200)
        payload = json.loads(body)
        self.assertEqual(payload["board"]["items"][0]["issue"], 550)

        status, _, body = self._request("/api/overview")
        self.assertEqual(status, 200)
        overview = json.loads(body)
        self.assertEqual(set(overview["sections"]), {"needs_attention", "provider_quota", "review_dispatch"})

        status, _, body = self._request(f"/api/timeline?issue=550&run={self.env.run_id}")
        self.assertEqual(status, 200)
        self.assertGreaterEqual(len(json.loads(body)["events"]), 2)

        status, _, body = self._request("/api/pickups")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)["count"], 1)

        status, headers, body = self._request("/api/stream?issue=550&once=1")
        self.assertEqual(status, 200)
        self.assertIn("text/event-stream", headers.get("Content-Type", ""))
        self.assertIn(b"event: log\n", body)
        self.assertIn(b"event: status\n", body)
        self.assertNotIn(b"SECRET_SHOULD_BE_REDACTED", body)

    def test_unknown_api_get_route_is_not_treated_as_registered_post_route(self) -> None:
        status, _, body = self._request("/api/not-a-route")
        self.assertEqual(status, 404, body)

    def _ws_connect(self, origin: str | None) -> tuple[socket.socket, bytes]:
        sock = socket.create_connection(("127.0.0.1", self.port), timeout=5)
        lines = [
            "GET /api/ws HTTP/1.1",
            f"Host: 127.0.0.1:{self.port}",
            "Upgrade: websocket",
            "Connection: Upgrade",
            "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==",
            "Sec-WebSocket-Version: 13",
        ]
        if origin:
            lines.append(f"Origin: {origin}")
        sock.sendall(("\r\n".join(lines) + "\r\n\r\n").encode("ascii"))
        data = b""
        while b"\r\n\r\n" not in data:
            data += sock.recv(1024)
        return sock, data

    def test_websocket_pushes_changed_on_connect(self) -> None:
        sock, head = self._ws_connect(self.base_url)
        try:
            self.assertTrue(head.startswith(b"HTTP/1.1 101"))
            self.assertIn(ws.accept_key("dGhlIHNhbXBsZSBub25jZQ==").encode("ascii"), head)
            rest = head.split(b"\r\n\r\n", 1)[1]
            while len(rest) < 2:
                rest += sock.recv(1024)
            self.assertEqual(rest[0], 0x81)
            while len(rest) < 2 + rest[1]:
                rest += sock.recv(1024)
            message = json.loads(rest[2:2 + rest[1]])
            self.assertEqual(message["type"], "changed")
        finally:
            sock.close()

    def test_websocket_rejects_missing_origin(self) -> None:
        sock, head = self._ws_connect(None)
        try:
            self.assertIn(b" 403 ", head.split(b"\r\n", 1)[0])
        finally:
            sock.close()

    def _ws_send(self, sock: socket.socket, opcode: int, payload: bytes = b"") -> None:
        mask = b"\x01\x02\x03\x04"
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        sock.sendall(bytes([0x80 | opcode, 0x80 | len(payload)]) + mask + masked)

    def _ws_recv_exactly(self, sock: socket.socket, size: int) -> bytes:
        data = bytearray()
        while len(data) < size:
            chunk = sock.recv(size - len(data))
            if not chunk:
                break
            data.extend(chunk)
        return bytes(data)

    def _ws_recv_frame(self, sock: socket.socket) -> tuple[int, bytes]:
        header = self._ws_recv_exactly(sock, 2)
        self.assertEqual(len(header), 2)
        length = header[1] & 0x7F
        if length == 126:
            length = int.from_bytes(self._ws_recv_exactly(sock, 2), "big")
        elif length == 127:
            length = int.from_bytes(self._ws_recv_exactly(sock, 8), "big")
        payload = self._ws_recv_exactly(sock, length)
        self.assertEqual(len(payload), length)
        return header[0] & 0x0F, payload

    def _ws_recv_opcode(self, sock: socket.socket, opcode: int) -> bytes:
        while True:
            frame_opcode, payload = self._ws_recv_frame(sock)
            if frame_opcode == opcode:
                return payload

    def _ws_drain_first_push(self, sock: socket.socket, head: bytes) -> None:
        rest = head.split(b"\r\n\r\n", 1)[1]
        while len(rest) < 2 or len(rest) < 2 + rest[1]:
            rest += sock.recv(1024)

    def test_websocket_answers_ping_with_pong_and_close_with_close(self) -> None:
        sock, head = self._ws_connect(self.base_url)
        try:
            self._ws_drain_first_push(sock, head)
            self._ws_send(sock, ws.OP_PING, b"hi")
            self.assertEqual(self._ws_recv_opcode(sock, ws.OP_PONG), b"hi")
            self._ws_send(sock, ws.OP_CLOSE)
            self._ws_recv_opcode(sock, ws.OP_CLOSE)
        finally:
            sock.close()

    def test_websocket_rejects_cross_origin(self) -> None:
        sock, head = self._ws_connect("http://evil.example")
        try:
            self.assertTrue(head.startswith(b"HTTP/1.0 403") or head.startswith(b"HTTP/1.1 403"))
        finally:
            sock.close()

    def test_attention_anchors_resolve_to_the_tab_holding_them(self) -> None:
        _, _, body = self._request("/")
        html = body.decode("utf-8")
        rules = re.findall(r"startsWith\('([\w-]+)'\)\) return '(\w+)'", html)

        def tab_for(anchor: str) -> str:
            return next((tab for prefix, tab in rules if anchor.startswith(prefix)), "overview")

        def tab_holding(container: str) -> str:
            at = html.index(f'id="{container}"')
            return re.findall(r'data-panel="(\w+)"', html[:at])[-1]

        # Every anchor `_attention_section` emits, with the element that holds it.
        anchors = {
            "pool-codex": "quota-body",
            "review-pr-12": "review-body",
            "review-service": "review-body",
            "pickup-h1": "pickups-body",
            "issue-550": "board-body",
            "board-body": "board-body",
        }
        for anchor, container in anchors.items():
            self.assertEqual(tab_for(anchor), tab_holding(container), anchor)
        self.assertEqual(html.count("Go fix it"), 0)

    def test_services_status_and_lifecycle_action_routes(self) -> None:
        status, _, body = self._request("/api/services")
        self.assertEqual(status, 200)
        payload = json.loads(body)
        self.assertEqual(set(payload["services"]), {"console", "coordinator", "review_dispatcher", "pr_merge_coordinator"})
        self.assertEqual(payload["services"]["console"]["status"], "running")

        with mock.patch.object(self.service, "service_lifecycle_action", return_value={"ok": True, "status": "scheduled"}) as action:
            status, _, body = self._request(
                "/api/services/action",
                method="POST",
                body=b'{"service":"coordinator","action":"restart"}',
                headers={"Content-Type": "application/json", "Origin": self.base_url},
            )
            self.assertEqual(status, 409)
            confirmation = json.loads(body)["confirmation"]["phrase"]
            status, _, body = self._request(
                "/api/services/action",
                method="POST",
                body=json.dumps({"service": "coordinator", "action": "restart", "confirm": confirmation}).encode(),
                headers={"Content-Type": "application/json", "Origin": self.base_url},
            )
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)["status"], "scheduled")
        action.assert_called_once_with(name="coordinator", action="restart")

    def test_ui_warns_when_coordinator_is_down_and_hints_unmanaged_console(self) -> None:
        _, _, body = self._request("/")
        html = body.decode() if isinstance(body, bytes) else body
        self.assertIn('id="sb-coordinator"', html)
        self.assertIn("The coordinator is not running; this request will wait until it starts.", html)
        self.assertIn("coordinator-warning", html)
        self.assertIn("item.hint", html)

    def test_coordinator_down_notice_is_limited_to_coordinator_commands(self) -> None:
        _, _, body = self._request("/")
        html = body.decode() if isinstance(body, bytes) else body
        match = re.search(r"COORDINATOR_COMMANDS = new Set\(\[(.*?)\]\)", html, re.DOTALL)
        self.assertIsNotNone(match, "COORDINATOR_COMMANDS set is not defined in the served HTML")
        endpoints = set(re.findall(r"'(/api/[^']+)'", match.group(1)))
        self.assertEqual(
            endpoints,
            {
                "/api/pause", "/api/resume", "/api/steer", "/api/handover", "/api/approve",
                "/api/set-gate", "/api/pin", "/api/unpin", "/api/dispatch",
            },
        )
        self.assertNotIn("/api/provider-check", endpoints)
        self.assertNotIn("/api/kill", endpoints)

    def test_passive_console_traffic_never_runs_provider_checks(self) -> None:
        with mock.patch.object(self.service, "probe_providers") as probe:
            for path in ("/api/status", "/api/overview", "/api/review-service", "/api/services"):
                status, _, _ = self._request(path)
                self.assertEqual(status, 200)
        probe.assert_not_called()

    def test_explicit_provider_check_and_review_activation_use_typed_routes(self) -> None:
        with mock.patch.object(self.service, "check_provider_quota", return_value={"ok": True, "scope": "claude"}) as check:
            status, _, body = self._request(
                "/api/provider-check",
                method="POST",
                body=b'{"provider":"claude","force":true}',
                headers={"Content-Type": "application/json", "Origin": self.base_url},
            )
        self.assertEqual(status, 200)
        check.assert_called_once_with(provider="claude", force=True, actor="web-operator", transport="web")
        self.assertTrue(json.loads(body)["ok"])

        with mock.patch.object(self.service, "activate_review_service", return_value={"ok": True, "status": "starting"}) as activate:
            status, _, body = self._request(
                "/api/review-service/activate",
                method="POST",
                body=b"{}",
                headers={"Content-Type": "application/json", "Origin": self.base_url},
            )
        self.assertEqual(status, 200)
        activate.assert_called_once_with(actor="web-operator", transport="web")
        self.assertEqual(json.loads(body)["status"], "starting")

        with mock.patch.object(self.service, "recheck_review_round", return_value={"ok": True, "status": "queued", "pr": 560}) as recheck:
            status, _, body = self._request(
                "/api/review-recheck",
                method="POST",
                body=b'{"pr":560,"head":"untrusted"}',
                headers={"Content-Type": "application/json", "Origin": self.base_url},
            )
        self.assertEqual(status, 200)
        recheck.assert_called_once_with(pr=560, actor="web-operator", transport="web")
        self.assertEqual(json.loads(body)["status"], "queued")

        with mock.patch.object(self.service, "reconcile_review_round", return_value={"ok": True, "status": "reconciled_no_review"}) as reconcile:
            status, _, body = self._request(
                "/api/review-reconcile",
                method="POST",
                body=b'{"pr":560,"round_id":"560@head:success:new:","outcome":"no_review"}',
                headers={"Content-Type": "application/json", "Origin": self.base_url},
            )
        self.assertEqual(status, 200)
        reconcile.assert_called_once_with(pr=560, round_id="560@head:success:new:", outcome="no_review", actor="web-operator", transport="web")
        self.assertEqual(json.loads(body)["status"], "reconciled_no_review")

    def test_csrf_host_origin_referer_and_content_type_guards(self) -> None:
        # 1. DNS rebinding Host header rejected.
        status, _, _ = self._request("/api/status", headers={"Host": "evil.example:9096"})
        self.assertEqual(status, 403)

        # 2. Cross-origin Origin rejected on POST.
        status, _, _ = self._request(
            "/api/pause",
            method="POST",
            body=b'{"all":true}',
            headers={"Content-Type": "application/json", "Origin": "https://evil.example"},
        )
        self.assertEqual(status, 403)

        # 3. Cross-port loopback Origin rejected on POST.
        status, _, _ = self._request(
            "/api/pause",
            method="POST",
            body=b'{"all":true}',
            headers={"Content-Type": "application/json", "Origin": f"http://127.0.0.1:{self.port + 1}"},
        )
        self.assertEqual(status, 403)

        # 4. Cross-site Referer or Sec-Fetch-Site rejected on POST.
        status, _, _ = self._request(
            "/api/pause",
            method="POST",
            body=b'{"all":true}',
            headers={"Content-Type": "application/json", "Sec-Fetch-Site": "cross-site"},
        )
        self.assertEqual(status, 403)

        status, _, _ = self._request(
            "/api/pause",
            method="POST",
            body=b'{"all":true}',
            headers={"Content-Type": "application/json", "Referer": "http://localhost:9999/attack"},
        )
        self.assertEqual(status, 403)

        # 5. Non-JSON Content-Type rejected (415) so browser simple-requests fail.
        status, _, _ = self._request(
            "/api/pause",
            method="POST",
            body=b"all=true",
            headers={"Content-Type": "application/x-www-form-urlencoded", "Origin": self.base_url},
        )
        self.assertEqual(status, 415)

        # 6. OPTIONS preflight rejected (405).
        status, _, _ = self._request("/api/pause", method="OPTIONS")
        self.assertEqual(status, 405)

    def test_post_interventions_with_same_origin(self) -> None:
        headers = {
            "Content-Type": "application/json",
            "Origin": self.base_url,
            "Sec-Fetch-Site": "same-origin",
        }
        for path, body in (
            ("/api/pause", {"issue": 550}),
            ("/api/steer", {"issue": 550, "note": "Keep decimal strings"}),
            ("/api/handover", {"issue": 550, "to": "codex"}),
            ("/api/set-budget", {"provider": "copilot-deepseek", "usd": "35.00",
                                 "confirm": "set copilot budget to 35.00"}),
            ("/api/set-gate", {"tier": "critical", "require_approval": True}),
            ("/api/approve", {"issue": 550, "confirm": "approve issue #550"}),
            ("/api/resume", {"issue": 550}),
            ("/api/kill", {"run_id": self.env.run_id, "confirm": f"kill run {self.env.run_id}"}),
        ):
            status, _, resp = self._request(path, method="POST", body=json.dumps(body).encode("utf-8"), headers=headers)
            self.assertEqual(status, 200, f"{path} returned {resp!r}")
            self.assertTrue(json.loads(resp)["ok"])

        status, _, cmds_raw = self._request("/api/commands?limit=20")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(cmds_raw)["count"], 8)

    def _post(self, path: str, body: dict) -> tuple[int, dict]:
        headers = {"Content-Type": "application/json", "Origin": self.base_url, "Sec-Fetch-Site": "same-origin"}
        status, _, raw = self._request(path, method="POST", body=json.dumps(body).encode("utf-8"), headers=headers)
        return status, json.loads(raw)

    def _command_count(self) -> int:
        return json.loads(self._request("/api/commands?limit=50")[2])["count"]

    def test_interrupting_actions_require_a_confirmation_that_names_the_target(self) -> None:
        for path, body, phrase in (
            ("/api/kill", {"issue": 550}, "kill issue #550"),
            ("/api/takeover", {"issue": 550}, "takeover issue #550"),
            ("/api/takeover", {"issue": 550, "release_claim": True}, "takeover issue #550 releasing its claim"),
            ("/api/set-budget", {"usd": "40"}, "set copilot budget to 40.00"),
            ("/api/approve", {"run_id": self.env.run_id}, f"approve run {self.env.run_id}"),
        ):
            for attempt in (body, {**body, "confirm": True}, {**body, "confirm": "kill issue #551"}):
                status, reply = self._post(path, attempt)
                self.assertEqual((status, reply["code"]), (409, "confirmation_required"), f"{path} {attempt}")
                self.assertEqual(reply["confirmation"]["phrase"], phrase)
        self.assertEqual(self._command_count(), 0)

    def test_confirmation_describes_the_interrupted_work_and_budget_change(self) -> None:
        details = " ".join(self._post("/api/kill", {"issue": 550})[1]["confirmation"]["details"])
        self.assertIn("ses_550", details)
        self.assertIn("feature/issue-550", details)
        budget = self._post("/api/set-budget", {"usd": "40"})[1]["confirmation"]["details"]
        self.assertEqual(budget, ["Current paid overflow cap: $25.00", "New cap: $40.00"])

    def test_confirmed_budget_is_the_stored_budget(self) -> None:
        body = {"usd": "10.005"}
        phrase = self._post("/api/set-budget", body)[1]["confirmation"]["phrase"]
        status, reply = self._post("/api/set-budget", {**body, "confirm": phrase})
        self.assertEqual(status, 200, reply)
        self.assertEqual(phrase, f"set copilot budget to {reply['budget_usd']}")

    def test_confirmed_takeover_runs_and_leaves_a_receipt(self) -> None:
        status, reply = self._post("/api/takeover", {"issue": 550, "confirm": "takeover issue #550"})
        self.assertEqual(status, 200, reply)
        receipts = json.loads(self._request("/api/receipts")[2])["receipts"]
        self.assertEqual((receipts[0]["command"], receipts[0]["state"]), ("takeover", "pending"))

    def test_detail_route_scopes_to_one_issue_or_run(self) -> None:
        status, _, raw = self._request("/api/detail?issue=550")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(raw)["scope"], "issue #550")
        self.assertEqual(self._request("/api/detail")[0], 400)
        self.assertEqual(self._request("/api/detail?run=missing")[0], 400)


if __name__ == "__main__":
    unittest.main()
