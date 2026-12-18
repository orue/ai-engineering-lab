#!/usr/bin/env python3
"""Sample data for `npm run dev`: made-up servers around the real catalog.

Usage: ../../scripts/catalog.sh > catalog.json && python3 generate.py
"""
import datetime
import json
import pathlib

here = pathlib.Path(__file__).parent
catalog = json.loads((here / "catalog.json").read_text())
now = datetime.datetime.now(datetime.timezone.utc)


def stamp(minutes_ago=0):
    return (now - datetime.timedelta(minutes=minutes_ago)).strftime("%Y-%m-%dT%H:%M:%SZ")


def profile(cpus, ram, model, gpu_model=None):
    return {"scanned_at": stamp(2000), "arch": "x86_64", "cpu_model": model, "cpus": cpus,
            "ram_total_mb": ram, "disk_free_storage_gb": 210, "gpu": "nvidia" if gpu_model else "none",
            "gpu_model": gpu_model, "gpu_count": 1 if gpu_model else 0,
            "gpu_vram_mb": 12282 if gpu_model else 0, "os_id": "ubuntu", "os_version": "24.04"}


installed = {
    "atlas": {"llm": "running", "jupyter": "stopped", "monitoring-agent": "running"},
    "brisa": {"postgres": "running", "object-storage": "running", "langfuse": "failed",
              "dashboard": "running", "monitoring": "partial", "monitoring-agent": "running"},
    "cobre": {"monitoring-agent": "running"},
}
machines = {"atlas": ("192.168.1.20", profile(16, 32000, "AMD Ryzen 7 7700", "RTX 4070")),
            "brisa": ("192.168.1.21", profile(8, 16000, "Intel Core i5-12400")),
            "cobre": ("192.168.1.22", profile(4, 8000, "Intel N100"))}

servers = [{"name": n, "address": a, "profile": p,
            "placed": [k for k in installed[n] if k != "monitoring-agent"]} for n, (a, p) in machines.items()]
(here / "servers.json").write_text(json.dumps(
    {"schema": 2, "generated": stamp(), "mode": "multi", "this_server": "brisa",
     "registry_serial": 7, "servers": servers}, indent=1) + "\n")

(here / "status").mkdir(exist_ok=True)
for name, states in installed.items():
    stacks = {}
    for stack in catalog["stacks"]:
        if stack["status"] != "available":
            continue
        key = stack["key"]
        elsewhere = any(key in other for n, other in installed.items() if n != name)
        state = states.get(key, "elsewhere" if elsewhere else "not-installed")
        stacks[key] = {"state": state}
        if key in states:
            units = [s["unit"] for s in stack["services"] if not s["unit"].startswith("ailab-gpu")]
            each = {"partial": "running"}.get(state, state)
            stacks[key]["services"] = {u: each for u in units}
            if state == "partial":
                stacks[key]["services"][units[0]] = "stopped"
    day_ago = int(now.timestamp()) - 86400
    status = {"schema": 2, "updated": stamp(200 if name == "cobre" else 0), "lab_version": catalog["version"],
              "runtime": "docker" if name == "cobre" else "podman", "this_server": name,
              "host_ram_mb": machines[name][1]["ram_total_mb"],
              "backup": None if name == "cobre" else {
                  "result": "ok" if name == "brisa" else "failed", "last_run": day_ago, "last_ok": day_ago},
              "stacks": stacks}
    path = here / ("status.json" if name == "brisa" else f"status/{name}.json")
    path.write_text(json.dumps(status, indent=1) + "\n")
