"""Tests for run_eval.py against a fake OpenAI-style endpoint; no network, no LLM."""

import http.server
import json
import os
import subprocess
import sys
import threading
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run_eval  # noqa: E402


class Handler(http.server.BaseHTTPRequestHandler):
    requests: list = []

    def do_POST(self):  # noqa: N802
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        Handler.requests.append((self.path, body))
        if self.path.endswith("/chat/completions"):
            question = body["messages"][-1]["content"]
            answer = "2" if "qui est esse" in question else "I don't know"
            out = {"choices": [{"message": {"content": answer}}]}
        else:
            out = {"successes": []}
        data = json.dumps(out).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


class EvalTests(unittest.TestCase):
    def setUp(self):
        Handler.requests = []
        self.server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{self.server.server_port}"

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def test_score_ignores_case(self):
        self.assertEqual(run_eval.score("The answer is QUI EST ESSE.", "qui est esse"), 1.0)
        self.assertEqual(run_eval.score("no idea", "2"), 0.0)

    def test_eval_set_is_well_formed(self):
        items = run_eval.load_items(os.path.join(HERE, "eval_set.jsonl"))
        self.assertGreaterEqual(len(items), 5)
        for item in items:
            self.assertEqual(set(item), {"question", "context", "expect"})

    def run_main(self, min_pass, extra=None):
        env = {**os.environ, "LITELLM_BASE_URL": self.base + "/v1", "LITELLM_API_KEY": "k",
               "EVAL_MIN_PASS": min_pass, **(extra or {})}
        return subprocess.run([sys.executable, os.path.join(HERE, "run_eval.py")], env=env,
                              capture_output=True, text=True)

    def test_exit_code_follows_the_pass_rate(self):
        low = self.run_main("0.9")
        self.assertEqual(low.returncode, 1, low.stdout + low.stderr)
        self.assertIn("pass rate", low.stdout)
        high = self.run_main("0.0")
        self.assertEqual(high.returncode, 0, high.stdout + high.stderr)

    def test_scores_go_to_langfuse_when_configured(self):
        done = self.run_main("0.0", {"LANGFUSE_HOST": self.base, "LANGFUSE_PUBLIC_KEY": "pk", "LANGFUSE_SECRET_KEY": "sk"})
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        ingestion = [b for p, b in Handler.requests if p.endswith("/api/public/ingestion")]
        self.assertEqual(len(ingestion), 1)
        types = [e["type"] for e in ingestion[0]["batch"]]
        self.assertEqual(types.count("trace-create"), types.count("score-create"))
        self.assertGreater(types.count("score-create"), 0)

    def test_missing_settings_is_an_error(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith("LITELLM_")}
        done = subprocess.run([sys.executable, os.path.join(HERE, "run_eval.py")], env=env, capture_output=True, text=True)
        self.assertEqual(done.returncode, 2)


if __name__ == "__main__":
    unittest.main()
