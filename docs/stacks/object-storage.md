# Object storage (Garage)

S3-compatible storage. Files ("objects") live in named folders called buckets, and you reach them over an HTTP API. Garage is a small open-source server that speaks the S3 API.

Here it runs as one node with three buckets: `lakehouse`, `mlflow` and `langfuse`. **Garage has no web page.** Use an S3 client such as `boto3`, DuckDB or the `aws` CLI.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 1 (minimum) / 3-lakehouse |
| You learn | Object storage, the S3 API, how a data lake is laid out |
| RAM | about 500 MB |
| Depends on | nothing |
| Needed by | JupyterLab, Langfuse |
| Cloud equivalent | S3 |
| Verified | Docker yes. Podman no (including the health-check fix in 53d2b20). Real external providers no |

Commands use `docker`. On Podman, use `podman`.

## Install

Menu: **Install a stack → Object storage**, or:

```bash
./scripts/install-object-storage.sh
```

It generates the secrets and an S3 key in `.env`, sets up the single-node layout (100 GB), creates the key and the buckets, and gives the key access to them.

## Check it

```bash
docker exec ailab-garage /garage status
```

The node should have a role. `NO ROLE ASSIGNED` means the layout wasn't applied: run the installer again.

```bash
docker exec ailab-garage /garage bucket list
```

You should see the three buckets.

The easiest full test is the first cells of the quickstart notebook in [JupyterLab](jupyter.md). It writes an object and reads it back.

## Connect

| | |
|---|---|
| S3 API | `http://<server>:3900` |
| Region | `garage` |
| Addressing | path-style (`host/bucket/key`) |
| Key | `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY` in `.env` |
| Admin API | `http://127.0.0.1:3903`, on the server only. Token: `GARAGE_ADMIN_TOKEN` |

Region and path-style are the two settings people forget. Without them most clients fail with a signature or DNS error.

The admin API only listens on the server. From your computer, tunnel it: `ssh -L 3903:127.0.0.1:3903 <user>@<server>`.

## How it fits

- Container `ailab-garage`. Ports 3900 and 3903. The internal RPC port isn't published.
- Networks: private `ailab-object-storage` and `ailab-net`. Other containers use `ailab-garage:3900`.
- Volumes: `ailab-garage-data`, `ailab-garage-meta`. Image: `dxflrs/garage:v2.6.0`.
- Other stacks read only the `S3_*` variables in `.env`, never the `GARAGE_*` ones. That is what lets you swap in another provider.

## Use another provider

Set `S3_PROVIDER=external` and the other `S3_*` values, then run the installers. Garage is then not installed. Steps, a provider table and cost notes are in [Object storage](../OBJECT-STORAGE.md). It has only been tried against a second Garage, not a cloud provider.

## More buckets

The installer makes three. For another:

```bash
docker exec ailab-garage /garage bucket create my-bucket
```

```bash
docker exec ailab-garage /garage bucket allow --read --write --owner my-bucket --key <your access key id>
```

## Back up and remove

**Back up now** saves both volumes ([Backup](../BACKUP.md)), untested on a real server. It doesn't cover an external provider. Keep data leaves the buckets in place. Delete everything removes every object. Switching providers doesn't copy data.

## When it breaks

| Problem | Fix |
|---|---|
| Installer times out, Garage "unhealthy" | The image has no shell, and the old health check needed one. Fixed in 53d2b20. `git pull`, install again |
| `SignatureDoesNotMatch`, or DNS errors for `bucket.host` | Use region `garage` and path-style |
| Can't reach `:3903` from your computer | It only listens on the server. Use a tunnel |
| Browser shows an error at `:3900` | Expected. It's an API |

## For production

One node, replication factor 1 (only one copy of each object): a disk failure loses data. One shared key, plain HTTP. For durability use an external provider, and watch egress costs and key scope ([Object storage](../OBJECT-STORAGE.md#keys)). See [Known limits](../guides/production-limits.md).
