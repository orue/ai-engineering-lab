# Qdrant

A database for vectors: lists of numbers an embedding model makes from text or images. You store them with some data attached, then ask for the ones closest to a new vector. That's the search step in RAG (answering from your own documents).

**Not verified on a real server.** This page follows the installer and definitions, not a real run.

Learning this? Read top to bottom. Know the tool already? Go to [How it fits](#how-it-fits). Deploying it for others? Read [For production](#for-production) first.

| | |
|---|---|
| Tier / phase | 3 (optional) / 5-ai |
| You learn | Vector search, retrieval for RAG |
| RAM | about 1.5 GB (hard limit 2 GB) |
| Depends on | nothing |
| Works with | JupyterLab, Pipelines |
| Cloud equivalent | OpenSearch / Pinecone |

PostgreSQL already has pgvector, which is enough for small projects. Qdrant is the dedicated tool: faster filters, quantization, and an API built for search.

## Install

Menu: **Install a stack → Qdrant**, or:

```bash
./scripts/install-qdrant.sh
```

It generates `QDRANT_API_KEY` in `.env`. Every request needs it.

## Check it

```bash
./scripts/health.sh
```

`ailab-qdrant` should be running and healthy. Then open `http://<server>:6333/dashboard` and paste the key.

## Use it from JupyterLab

JupyterLab gets `.env` when its container is created, so recreate it once after installing Qdrant. Podman:

```bash
systemctl --user restart ailab-jupyter
```

Docker (a plain `docker restart` keeps the old settings):

```bash
cd ~/.config/ai-engineering-lab/compose/jupyter && docker compose up -d
```

The client isn't in the image yet, so install it in a cell:

```python
%pip install -q qdrant-client
```

```python
import os
from qdrant_client import QdrantClient
from qdrant_client.models import Distance, PointStruct, VectorParams

client = QdrantClient(url="http://ailab-qdrant:6333", api_key=os.environ["QDRANT_API_KEY"])

if not client.collection_exists("demo"):
    client.create_collection("demo", vectors_config=VectorParams(size=4, distance=Distance.COSINE))

client.upsert("demo", points=[
    PointStruct(id=1, vector=[0.9, 0.1, 0.0, 0.0], payload={"text": "cats"}),
    PointStruct(id=2, vector=[0.0, 0.1, 0.9, 0.0], payload={"text": "cars"}),
])

hits = client.query_points("demo", query=[0.8, 0.2, 0.0, 0.0], limit=1).points
print(hits[0].payload)  # {'text': 'cats'}
```

The client warns that the key goes over plain HTTP. Inside the server that's fine. Real vectors come from an embedding model, with the same `size` as the collection.

If JupyterLab runs on another server, use `http://<qdrant server>:6333` and copy `QDRANT_API_KEY` into that server's `.env`.

## How it fits

- Container `ailab-qdrant`, networks `ailab-qdrant` and `ailab-net`.
- Port 6333 for REST and the web UI, 6334 for gRPC.
- Volume `ailab-qdrant-data` holds collections and snapshots.
- Image `qdrant/qdrant:v1.20.4`. Telemetry is off.
- The key is written from `.env` into `qdrant.env` on each install and update. Edit `.env`, not that file.

## Back up and remove

**Back up now** saves the data volume (untested for restore). Stop Qdrant first for a clean copy, or make a snapshot in the web UI, which lands in the same volume.

Keep data keeps the volume. Delete everything removes it.

## When it breaks

| Problem | Fix |
|---|---|
| `401 Unauthorized` | Wrong or missing key. It's `QDRANT_API_KEY` in `.env` |
| `KeyError: 'QDRANT_API_KEY'` in JupyterLab | Recreate JupyterLab ([above](#use-it-from-jupyterlab)) |
| Killed, or restarts under load | The 2 GB limit. Use smaller collections or on-disk storage |
| gRPC from your computer fails | Port 6334 isn't open. Open Qdrant again with `./scripts/ufw-setup.sh`: the rule is now `6333,6334/tcp`. An older `6333/tcp` rule can stay. Or use a tunnel ([access guide](../access/qdrant.md)) |

## For production

One key gives full access, over plain HTTP. Qdrant also supports a read-only key, TLS and per-collection tokens; none are set up here. See [Known limits](../guides/production-limits.md).
