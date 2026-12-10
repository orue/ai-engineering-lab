# Starter pipeline

A small end-to-end pipeline on the lab's own stacks:

1. **Ingest:** dlt loads 100 posts from `jsonplaceholder.typicode.com` into `raw.posts` in the `lab` database.
2. **Transform:** dbt (run through Cosmos) builds `analytics.posts` and tests it.
3. **Embed:** the posts are embedded through LiteLLM into `analytics.post_embeddings` (pgvector).
4. **Ask:** a notebook finds the nearest posts to a question and answers from them. With Langfuse installed, every model call is traced.

## You need

PostgreSQL, the LLM gateway, JupyterLab and Pipelines on one server. Langfuse is optional. The Ollama and notebook steps assume PostgreSQL and the gateway run on that server too.

If the LLM gateway was installed before Pipelines was added to the lab, run `./scripts/install-llm.sh` again so LiteLLM gets the `embed` model.

## Run it

On the server, from the repository:

```bash
./examples/starter-pipeline/deploy.sh
```

It copies the DAG into Airflow and the notebook into JupyterLab, and pulls the embedding model (about 270 MB). If it says to restart JupyterLab, run `./scripts/install-jupyter.sh`.

1. Open Airflow (port 8085, user `admin`, password `AIRFLOW_ADMIN_PASSWORD` in `.env`), unpause `starter_pipeline` and trigger it. The DAG appears within a few minutes of the copy.
2. Open JupyterLab (port 8888, token `JUPYTER_TOKEN`) and run `work/starter-pipeline/ask.ipynb`.

`.env` is `~/.config/containers/systemd/.env`.

## Evals

`eval/run_eval.py` asks the questions in `eval/eval_set.jsonl` through LiteLLM and passes an answer that contains the expected text. It needs only Python. With the three `LANGFUSE_*` variables it also records each answer and its score in Langfuse.

```bash
env_value() { grep "^$1=" ~/.config/containers/systemd/.env | cut -d= -f2-; }
```

```bash
LITELLM_BASE_URL=http://localhost:4000/v1 LITELLM_API_KEY="$(env_value LITELLM_MASTER_KEY)" LANGFUSE_HOST=http://localhost:3001 LANGFUSE_PUBLIC_KEY="$(env_value LANGFUSE_PUBLIC_KEY)" LANGFUSE_SECRET_KEY="$(env_value LANGFUSE_SECRET_KEY)" python3 examples/starter-pipeline/eval/run_eval.py
```

It exits 1 below a pass rate of `EVAL_MIN_PASS` (default 0.6). Small CPU models can miss questions.

To run it on pull requests, copy [`.github/workflows/lab-evals.yml`](.github/workflows/lab-evals.yml) into your repository's `.github/workflows/`; the steps to enable it are at the top of the file. It does nothing until you do.

## Test

```bash
python3 -m unittest discover -s examples/starter-pipeline/eval -v
```
