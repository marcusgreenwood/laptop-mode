"""Exercise the optional bridge with no desktop access, account or network."""
import io
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import desk_dive
import host_directory


class BridgeTests(unittest.TestCase):
    def test_island_uses_outcome_instead_of_reply_text(self):
        for status, expected in [("completed", "completed"), ("failed", "failed")]:
            session = desk_dive.Session()
            session.process = process = Mock()
            session.timer = Mock()
            process.stdout = io.StringIO(json.dumps({
                "method": "turn/completed", "params": {"turn": {"status": status}}
            }) + "\n")
            with patch.object(desk_dive.os, "killpg"):
                session.run(process, "test")
            self.assertEqual(session.reply["outcome"], expected)
            self.assertEqual(session.reply["state"], "ready")
        session.handle({"action": "stop"})
        self.assertEqual(session.reply["outcome"], "stopped")
        session.finish("Done")
        self.assertEqual(session.reply["outcome"], "failed")

    def test_benson_is_explicit_and_separate(self):
        self.assertNotIn("mcp_servers.benson.command", " ".join(desk_dive.command()))
        args = desk_dive.command(True)
        self.assertIn('mcp_servers.benson.args=["--mcp"]', args)
        self.assertNotIn("mcp_servers.deskdive.command", " ".join(args))
        session = desk_dive.Session()
        with patch.object(session, "start") as start:
            session.handle({"action":"runBenson","prompt":"Open Finder"})
            start.assert_called_once_with("Open Finder", task_grant=True, benson=True)
        session.send = Mock()
        session.benson = session.task_grant = True
        def ask(name, **args):
            session.ask({"id":8,"params":{"_meta":{"tool_name":name,"tool_params":args}}})
        ask("benson_click", ax_id=4)
        ask("benson_screenshot")
        self.assertEqual(session.task_screens, 1)
        ask("benson_click", text="Test")
        self.assertFalse(session.task_grant)
        self.assertFalse(session.benson)
        self.assertEqual(session.send.call_count, 2)
        for tool in ["benson_web_search","benson_fetch_url","benson_open_url","desktop_act"]:
            session.benson = session.task_grant = True
            ask(tool)
            self.assertFalse(session.task_grant)
        self.assertEqual(session.send.call_count, 2)

    def test_run_task_grant_expires(self):
        session = desk_dive.Session()
        session.send = Mock()
        def ask(tool):
            session.ask({"id":7, "params":{"_meta":{"tool_name":tool}}})
        with patch.object(desk_dive.Path, "is_file", return_value=True), \
             patch.object(desk_dive.subprocess, "Popen"), \
             patch.object(desk_dive.threading, "Thread"), \
             patch.object(desk_dive.threading, "Timer"), \
             patch.object(desk_dive.os, "killpg"):
            session.handle({"action":"runTask","prompt":"Open Finder"})
            for tool in desk_dive.TOOLS:
                ask(tool)
                self.assertEqual(session.reply["state"], "running")
                self.assertIsNone(session.request)
            self.assertEqual(session.send.call_count, len(desk_dive.TOOLS))
            session.handle({"action":"stop"})
            self.assertFalse(session.task_grant)
            self.assertEqual(session.task_screens, 0)
            session.handle({"action":"run","prompt":"Check status"})
            session.handle({"action":"runTask","prompt":"Open Finder"})
            ask("desktop_act")
            self.assertEqual(session.reply["state"], "approval")
            session.finish("Done")
            session.handle({"action":"runTask","prompt":"Look"})
            for _ in range(33):
                ask("desktop_observe")
            self.assertEqual(session.reply["state"], "ready")
            self.assertFalse(session.task_grant)
            self.assertIn("32", session.reply["message"])

    def test_action_feedback(self):
        nack = {"status":"nack", "reason":"Stale observation"}
        for result in ({"structuredContent":nack},
                       {"content":[{"type":"text", "text":json.dumps(nack)}]}):
            self.assertIn("fresh view", desk_dive.action_failure({"result":result}))
        feedback = desk_dive.action_failure({"status":"failed", "error":{
            "message":"Action rejected: session is currently paused. private text"}})
        self.assertIn("paused", feedback)
        self.assertNotIn("private", feedback)
        self.assertEqual(desk_dive.action_failure({"result":{"structuredContent":{"status":"reviewing"}}}),
                         desk_dive.LOCAL_REVIEW)
        for status in ("executed", "verified"):
            self.assertIsNone(desk_dive.action_failure({"status":"completed", "result":{
                "structuredContent":{"status":status}}}))

    def test_phone_only_actions(self):
        self.assertIn('mcp_servers.deskdive.args=["mcp", "--headless"]', desk_dive.command())
        self.assertNotIn("overlay_annotate", desk_dive.TOOLS)
        session = desk_dive.Session()
        def ask(args):
            session.ask({"id":7, "params":{"_meta":{"tool_name":"desktop_act","tool_params":args}}})
            self.assertEqual(session.reply["state"], "approval")
            return session.reply["message"]
        self.assertIn('Open "Finder"', ask({"update":{"semantic_action":{
            "intent":"launch_app","target":"Finder","expected_effect":"Finder opens"}}}))
        click = {"target":{"point":{"x":0.1,"y":0.4}}, "button":"right","count":2}
        self.assertIn("Right click × 2", ask({"action":{"click":click}}))
        self.assertIn("40.00%", ask({"action":{"click":click}}))
        self.assertIn("extra", ask({"action":{"click":click},"extra":"retain this"}))

    def test_unpaired_requests(self):
        for header in ("", "Origin: https://example.com\r\n", "Tailscale-Funnel-Request: 1\r\n"):
            request = Mock()
            request.makefile.return_value = io.BytesIO((
                "POST / HTTP/1.1\r\nContent-Type: application/json\r\n"
                "Content-Length: 2\r\n" + header + "\r\n{}").encode())
            with patch.object(host_directory, "session", Mock()) as session, \
                 patch.object(host_directory, "desk_dive", create=True) as module:
                module.PAIR.read_text.return_value = json.dumps({"token":"1"*64})
                host_directory.Handler(request, ("127.0.0.1", 0), None)
                session.handle.assert_not_called()
                self.assertIn(b"403", request.sendall.call_args_list[0].args[0])

    def test_approval_is_one_use(self):
        session = desk_dive.Session()
        session.process = Mock()
        session.request = {"id": 42}
        session.reply = {"state": "approval", "approval": "test"}
        session.handle({"action":"allow", "approval":"stale"})
        session.process.stdin.write.assert_not_called()
        for _ in range(2):
            session.handle({"action":"decline", "approval":"test"})
        session.process.stdin.write.assert_called_once()
        reply = json.loads(session.process.stdin.write.call_args.args[0])
        self.assertEqual(reply["id"], 42)
        self.assertEqual(reply["result"]["action"], "decline")

    def test_screen_consent_bound_to_display_and_task(self):
        session = desk_dive.Session()
        session.send = Mock()
        def ask(tool="desktop_observe", monitor="one"):
            session.ask({"id": 7, "params": {"message": "Request", "_meta": {
                "tool_name": tool, "tool_params": {"monitor_id": monitor}}}})
            return session.reply.get("approval")
        token = ask()
        session.handle({"action":"allowScreens", "approval":token, "maxScreens":2})
        self.assertIsNone(ask())
        self.assertEqual(session.send.call_count, 2)
        session.observed({"status":"completed","result":{"content":[{"type":"image"}]}})
        self.assertEqual(session.shots, 1)
        token = ask()
        self.assertIsNotNone(token)
        session.handle({"action":"allowScreens", "approval":token})
        action = ask("desktop_act")
        self.assertIsNotNone(action)
        with self.assertRaises(ValueError):
            session.handle({"action":"allowScreens", "approval":action})
        session.handle({"action":"decline", "approval":action})
        other = ask(monitor="two")
        self.assertIsNotNone(other)
        session.handle({"action":"allow", "approval":other})
        session.finish("Done")
        self.assertIsNotNone(ask())
        self.assertEqual(session.shots, 0)

    def test_failed_capture_stops_retries(self):
        session = desk_dive.Session()
        session.observed({"status":"failed", "error":{"message":"permission denied"}})
        self.assertIn("Screen Recording", session.reply["message"])
        self.assertEqual(session.reply["state"], "ready")

    def test_single_session_and_bounded_input(self):
        session = desk_dive.Session()
        with patch.object(session, "start") as start:
            for prompt in ["  ", None, "é"*2049]:
                with self.assertRaises(ValueError):
                    session.handle({"action":"run","prompt":prompt})
            session.process = Mock()
            session.handle({"action":"run", "prompt":"another"})
            start.assert_not_called()
        self.assertNotIn("session_resume", desk_dive.TOOLS)


if __name__ == "__main__":
    unittest.main()
