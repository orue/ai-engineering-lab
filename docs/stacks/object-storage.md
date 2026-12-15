# Object storage (Garage)

**For:** learners (what S3 is and how to use it), engineers (S3 for notebooks and other stacks, or your own provider), production readers (see [Production notes](#production-notes)).

| | |
|---|---|
| Tier | 1: minimum |
| Learning phase | 3-lakehouse |
| RAM (estimate) | about 500 MB (memory limit 512 MB) |
| Depends on | nothing |
| Needed by | JupyterLab, Langfuse |
| Skills | object storage, S3 API, data lake |
| Cloud equivalent | S3 |
| Verified on a real server | Docker: yes. Podman: no (including the health-check change in 53d2b20). External S3 provider: no |

## What it is

**Object storage** keeps files ("objects") in named folders called **buckets**, and you reach them over an HTTP API instead of a file system. Amazon's version is **S3**, and most tools speak its API. **Garage** is a small open-source server that speaks it too.

Here it runs as a single node with three buckets: `lakehouse`, `mlflow` and `langfuse`.

**Garage has no web page.** You use it with an S3 client: Python's `boto3`, DuckDB, the `aws` CLI, and so on. The JupyterLab quickstart notebook does this for you.

## Install

Menu: **Install a stack → Object storage**. Or:

```bash
./scripts/install-object-storage.sh
```

The installer generates the secrets and an S3 key in `.env`, assigns the storage layout (a 100 GB capacity setting for the single node), creates the key and the buckets, and gives the key read, write and owner rights on them.

## Check it works

Commands use `docker`; on Podman use `podman`. Rootful Docker may need `sudo`.

```bash
docker exec ailab-garage /garage status
```

Expect one node in the list with a role assigned (not `NO ROLE ASSIGNED`).

```bash
docker exec ailab-garage /garage bucket list
```

Expect `lakehouse`, `mlflow` and `langfuse`.

```bash
docker inspect --format '{{.State.Health.Status}}' ailab-garage
```

Expect `healthy`.

The easiest full test is the first cells of `work/quickstart.ipynb` in [JupyterLab](jupyter.md): it writes an object and reads it back.

## Reach it

| What | Address | Credentials |
|---|---|---|
| S3 API | `http://<server>:3900` | `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY` in `.env` |
| Admin API | `http://127.0.0.1:3903`, on the server only | `GARAGE_ADMIN_TOKEN` in `.env` |

Settings every client needs:

| Setting | Value |
|---|---|
| Endpoint | `http://<server>:3900` |
| Region | `garage` |
| Addressing | **path-style** (`host/bucket/key`), not virtual-host |
| Buckets | `lakehouse`, `mlflow`, `langfuse` |

Region and path-style are the two settings people forget. Without them most clients fail with a signature or DNS error.

The admin API is published on `127.0.0.1` only, on purpose. From your computer, use an SSH tunnel: `ssh -L 3903:127.0.0.1:3903 <user>@<server>`. See [Accessing the lab](../guides/accessing-the-lab.md).

Open `.env` with **Edit settings (.env)** to see the key. Do not paste it elsewhere.

## How it connects

| | |
|---|---|
| Container | `ailab-garage` |
| Ports | 3900 (S3), 3903 (admin, `127.0.0.1` only). The RPC port 3901 is not published |
| Networks | `ailab-object-storage` (private) and `ailab-net` |
| Volumes | `ailab-garage-data` (objects), `ailab-garage-meta` (metadata) |
| `.env` keys | `S3_*` (what stacks read), `GARAGE_S3_ACCESS_KEY`, `GARAGE_S3_SECRET_KEY`, `GARAGE_RPC_SECRET`, `GARAGE_ADMIN_TOKEN` |
| Image | `dxflrs/garage:v2.6.0` |

**Stacks read only the `S3_*` variables**, never the `GARAGE_*` ones. That is what lets you swap the provider. Containers on `ailab-net` reach it at `ailab-garage:3900`.

| Variable | Meaning |
|---|---|
| `S3_PROVIDER` | `garage` (default) or `external` |
| `S3_ENDPOINT`, `S3_REGION`, `S3_URL_STYLE` | How to reach it. The installer fills them for Garage |
| `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | The key |
| `S3_BUCKET_LAKEHOUSE`, `S3_BUCKET_MLFLOW`, `S3_BUCKET_LANGFUSE` | Bucket names |

## Swap or extend

**Use your own S3 provider** (AWS, Cloudflare R2, Backblaze and others): set `S3_PROVIDER=external` and the other `S3_*` values, then run the installers. Garage is then not installed. The full steps, a provider table, cost and key advice are in [Object storage](../OBJECT-STORAGE.md). *Only tested against a second Garage, not a real cloud provider.*

**More buckets:** the installer creates only the three above. To make another:

```bash
docker exec ailab-garage /garage bucket create my-bucket
```

Then grant the key access (replace `<key>` with the value of `S3_ACCESS_KEY_ID`):

```bash
docker exec ailab-garage /garage bucket allow --read --write --owner my-bucket --key <key>
```

Handle the key as a secret; do not leave it in your shell history on a shared server.

## Backup and removal

- **Back up:** menu **Back up now** saves both volumes. Details: [Backup](../BACKUP.md). *Unverified.*
- **External provider:** backups do **not** cover its data.
- **Remove, keep data:** volumes stay, and reinstalling reuses the same buckets.
- **Remove, delete everything:** deletes every object. It cannot be undone.
- Switching providers does **not** copy data.

## Common failures

| Symptom | Cause | Fix |
|---|---|---|
| Installer times out waiting for Garage; it never gets healthy | The Garage image has no shell, so a shell-based health check can never run. Fixed in 53d2b20 | `git pull`, then run the installer again |
| `SignatureDoesNotMatch` or a DNS error for `bucket.host` | Region or addressing wrong | Region `garage`, path-style |
| Cannot reach `:3903` from your computer | It listens on `127.0.0.1` only | SSH tunnel, as above |
| Browser shows an error or nothing useful at `:3900` | Expected: it is an API, not a web page | Use an S3 client |
| `NO ROLE ASSIGNED` in `garage status` | The layout was not applied | Run the installer again |

## Production notes

- **Single node, replication factor 1.** One disk failure loses data. The layout capacity is fixed at 100 GB in the installer.
- The S3 API is plain HTTP on port 3900 with one shared key for the lab.
- Rootful Docker's published ports bypass UFW.
- Garage's own backup story is volume copies only, and restore is unverified.
- Choose an external provider if you need durability, but note egress costs and the key advice in [Object storage](../OBJECT-STORAGE.md#keys).
- More in [Known limits for production](../guides/production-limits.md).
