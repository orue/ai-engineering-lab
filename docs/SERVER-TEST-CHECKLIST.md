# Server test checklist

What the unit tests and CI can't show about the tiered catalog: none of the items below has been verified on a server unless it's ticked. Commands run from the repository on the server, after `git pull`.

Note the runtime, OS, CPU architecture and RAM of each server you use. For a failure, keep the output of `systemctl --user status <service>` and `journalctl --user -xeu <service>` (Podman) or `docker logs <container>` (Docker).

## 1. Install, health, update, remove

Do each row on Podman and again on Docker. **Switch active runtime** moves between them; testing the switch with these stacks installed is worth doing once.

For each stack: install it, run `./scripts/health.sh`, open its URL, run **Update containers → Update All**, remove it with **Keep data**, reinstall it and check the data is still there. Then remove it with its data and check nothing named after it is left (`./scripts/reset.sh --dry-run`).

| Stack (install in this order) | Also check | Podman | Docker |
|---|---|---|---|
| `postgres` | pgAdmin opens with the server listed and connects | [ ] | [ ] |
| `object-storage` | the buckets exist | [ ] | [x] |
| `llm` | a chat request to LiteLLM (port 4000) answers | [ ] | [x] |
| `jupyter` | the starter notebook runs from top to bottom | [ ] | [x] |
| `dashboard` | states match `health.sh` after installing and removing a stack | [ ] | [ ] |
| `langfuse` | a LiteLLM call shows up as a trace; a file upload in the UI works from your browser | [ ] | [ ] |
| `monitoring` | all four Grafana dashboards show data | [ ] | [ ] |
| `monitoring-agent` | logs reach Loki with container names (`./tests/probe-journal.sh` if they don't) | [ ] | [ ] |
| `pipelines` | all four containers stay up; you can sign in as `admin` | [ ] | [ ] |
| `metabase` | the setup page opens; a question over the lab's PostgreSQL through the `metabase_reader` role works | [ ] | [ ] |
| `n8n` | the owner account works from another computer once `N8N_URL` is set; a saved credential still decrypts after a restart | [ ] | [ ] |
| `open-webui` | the first account is the admin; a chat with `default` answers through LiteLLM | [ ] | [ ] |
| `qdrant` | the web UI accepts `QDRANT_API_KEY`; without the key the API answers 401 | [ ] | [ ] |
| `mongodb` | no CPU warning; Compass connects as `admin`; without the password `show dbs` is refused | [ ] | [ ] |
| `streaming` | `SHOW wal_level` is `logical` after **Update All**; a Debezium connector from its guide is `RUNNING` and an insert shows up in Kafka UI; a Kafka client on another computer can use `<server>:9092` | [ ] | [ ] |
| `mlflow` | a run logged from JupyterLab shows in the UI with its artifact, which is in the `mlflow` bucket; memory stays under 1 GB | [ ] | [ ] |
| `forgejo` | log in as `ailab`; push over HTTP and SSH (2222); the workflow from its guide passes on the runner; a job can't see `/var/run/docker.sock`; a job with `container.options: --privileged -v /:/host` gets neither (not checked by anyone yet). Under rootful Docker there is no runner | [ ] | [ ] |
| `lakehouse` | the migrate container runs before Lakekeeper and isn't listed by `health.sh`; the `lakehouse` warehouse is in the UI; the guide's table reads from PyIceberg, Trino and Spark Connect; after a reboot it still reads | [ ] | [ ] |
| `vllm` | needs an NVIDIA GPU with 8 GB or more. The installer suggests a model for it; `model: vllm` answers through LiteLLM; nothing listens on 8000 on the host; the entry is still in `litellm-config.yaml` after **Update All** | [ ] | [ ] |
| `zenml` | x86_64 only. Log in as the admin; the guide's pipeline from JupyterLab completes and its artifacts are in the `zenml` bucket; after a restart the run is still there and the client still logged in | [ ] | [ ] |

- [ ] Docker rootless, at least for `monitoring-agent` and `pipelines`.
- [ ] A server with an NVIDIA GPU: `llm` uses it, and the agent starts the GPU exporter. Skip without one.
- [ ] An arm64 server, if you have one.

## 2. Starter pipeline

With `postgres`, `llm`, `jupyter`, `pipelines` and `langfuse` installed, follow [its README](../examples/starter-pipeline/README.md).

- [ ] `deploy.sh` finishes, and `starter_pipeline` appears in Airflow.
- [ ] Every task succeeds, including the dbt tests.
- [ ] Running the DAG a second time succeeds.
- [ ] The notebook answers, and the call is a trace in Langfuse.
- [ ] `run_eval.py` records traces and scores in Langfuse.
- [ ] Note the server's RAM, and whether anything was killed for running out of memory.

## 3. External object storage

Use a second Garage or a real provider ([OBJECT-STORAGE.md](OBJECT-STORAGE.md)) with `S3_PROVIDER=external`.

- [ ] The installer's access check passes and Garage isn't installed.
- [ ] The notebook reads and writes through `ailab_storage`.
- [ ] Langfuse works with it.

## 4. Two servers

See [MULTI-SERVER.md](MULTI-SERVER.md).

- [ ] **Set up multi-server mode** scans both and proposes a placement.
- [ ] The cross-server ports it offers to open are enough for the stacks to reach each other.
- [ ] With `monitoring` on one and `monitoring-agent` on both, Grafana shows both hosts, their containers and their logs.

## 5. Backup and cleanup

- [ ] **Back up now**, then restore, with `pipelines` and `langfuse` installed: the `airflow`, `lab` and `langfuse` databases are in the dump.
- [ ] On a server that ran the old stacks: `./scripts/reset.sh --leftovers --dry-run` changes nothing; `--leftovers` offers a backup, asks per volume, and is safe to run twice.
- [ ] A server with a public IP: web UIs aren't reachable from outside by default.
- [ ] The menu opens immediately with everything installed.
