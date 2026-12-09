#!/usr/bin/env python3
"""Score an eval set against a LiteLLM endpoint and, when Langfuse is configured,
record each answer as a trace with a score. Standard library only.

Environment:
  LITELLM_BASE_URL   e.g. http://server:4000/v1   (required)
  LITELLM_API_KEY    the LiteLLM key              (required)
  EVAL_MODEL         model name, default "default"
  EVAL_MIN_PASS      pass rate needed to exit 0, default 0.6
  LANGFUSE_HOST, LANGFUSE_PUBLIC_KEY, LANGFUSE_SECRET_KEY   optional: push traces and scores

Each line of the eval set: {"question", "context", "expect"}; an answer passes
when it contains `expect`, ignoring case.
"""

from __future__ import annotations

import base64
import json
import os
import sys
import urllib.request
import uuid


def load_items(path: str) -> list[dict]:
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def score(answer: str, expect: str) -> float:
    return 1.0 if expect.strip().lower() in answer.lower() else 0.0


def _post(url: str, payload: dict, headers: dict) -> dict:
    request = urllib.request.Request(
        url,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json", **headers},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=120) as response:
        return json.loads(response.read() or b"{}")


def ask(base_url: str, api_key: str, model: str, item: dict) -> str:
    result = _post(
        f"{base_url.rstrip('/')}/chat/completions",
        {
            "model": model,
            "temperature": 0,
            "messages": [
                {"role": "system", "content": "Answer using only the context. Be brief."},
                {"role": "user", "content": f"Context:\n{item['context']}\n\nQuestion: {item['question']}"},
            ],
        },
        {"Authorization": f"Bearer {api_key}"},
    )
    return result["choices"][0]["message"]["content"] or ""


def push_to_langfuse(host: str, public: str, secret: str, results: list[dict]) -> None:
    """One trace and one score per answer, through Langfuse's ingestion API."""
    token = base64.b64encode(f"{public}:{secret}".encode()).decode()
    batch = []
    for r in results:
        trace_id = str(uuid.uuid4())
        batch.append({"id": str(uuid.uuid4()), "type": "trace-create", "timestamp": r["time"],
                      "body": {"id": trace_id, "name": "lab-eval", "input": r["question"], "output": r["answer"]}})
        batch.append({"id": str(uuid.uuid4()), "type": "score-create", "timestamp": r["time"],
                      "body": {"id": str(uuid.uuid4()), "traceId": trace_id, "name": "keyword_match", "value": r["score"]}})
    _post(f"{host.rstrip('/')}/api/public/ingestion", {"batch": batch}, {"Authorization": f"Basic {token}"})


def main(argv: list[str]) -> int:
    path = argv[1] if len(argv) > 1 else os.path.join(os.path.dirname(__file__), "eval_set.jsonl")
    base_url, api_key = os.environ.get("LITELLM_BASE_URL"), os.environ.get("LITELLM_API_KEY")
    if not base_url or not api_key:
        print("Set LITELLM_BASE_URL and LITELLM_API_KEY.", file=sys.stderr)
        return 2
    model = os.environ.get("EVAL_MODEL", "default")
    from datetime import datetime, timezone

    results = []
    for item in load_items(path):
        answer = ask(base_url, api_key, model, item)
        results.append({"question": item["question"], "answer": answer, "score": score(answer, item["expect"]),
                        "time": datetime.now(timezone.utc).isoformat()})
        print(f"{'PASS' if results[-1]['score'] else 'FAIL'}  {item['question'][:60]}")
    rate = sum(r["score"] for r in results) / len(results)
    print(f"pass rate {rate:.2f} ({len(results)} questions)")
    host, public, secret = (os.environ.get(k) for k in ("LANGFUSE_HOST", "LANGFUSE_PUBLIC_KEY", "LANGFUSE_SECRET_KEY"))
    if host and public and secret:
        push_to_langfuse(host, public, secret, results)
        print("Traces and scores sent to Langfuse.")
    return 0 if rate >= float(os.environ.get("EVAL_MIN_PASS", "0.6")) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
