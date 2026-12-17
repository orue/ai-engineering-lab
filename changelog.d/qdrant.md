### Qdrant

- **Qdrant**, a vector database (optional). Web UI at `http://<server>:6333/dashboard`, REST on 6333, gRPC on 6334. The installer makes `QDRANT_API_KEY` in `.env`; JupyterLab and Pipelines on other servers can reach it on 6333. See [docs/stacks/qdrant.md](docs/stacks/qdrant.md).
