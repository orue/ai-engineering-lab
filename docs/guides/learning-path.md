# Learning path

For people learning the tools. A route through the lab's six learning phases, using only what you can install today. Some phases are thin or empty because their stacks aren't built yet. Stacks marked *not verified* haven't been run on a real server, so expect rough edges ([status](status.md)).

| Phase | Topic | You can install | Coming soon |
|---|---|---|---|
| 1-database | Databases and SQL | PostgreSQL + pgAdmin; Metabase, MongoDB (not verified) | |
| 2-pipelines | Moving and transforming data | Pipelines, n8n (not verified) | |
| 3-lakehouse | Storage for analytics | Object storage; Lakehouse (not verified) | |
| 4-streaming | Real-time data | Streaming (not verified) | |
| 5-ai | Models, apps, evaluation | LLM gateway, JupyterLab; Langfuse, Open WebUI, Qdrant, vLLM (not verified) | |
| 6-mlops | Running ML for real | Monitoring, Monitoring agent, MLflow, Forgejo (not verified) | ZenML |

The install order isn't the phase order. JupyterLab needs Object storage and the LLM gateway, so those come early. Follow the steps below.

## 1. Install Tier 1

Follow [Getting started](getting-started.md). Open the Dashboard and find each stack by phase. That's your map.

## 2. Databases (phase 1)

[PostgreSQL + pgAdmin](../stacks/postgres.md), PostgreSQL verified on Docker. In pgAdmin's Query Tool:

- Create a table, insert rows, query them with `JOIN` and `GROUP BY`.
- Find slow queries. `pg_stat_statements` is on:

```sql
SELECT query, calls, mean_exec_time FROM pg_stat_statements ORDER BY mean_exec_time DESC LIMIT 5;
```

- Put `EXPLAIN ANALYZE` in front of a query, add an index, and compare.
- Try vector search with pgvector:

```sql
CREATE TABLE items (id serial PRIMARY KEY, embedding vector(3));
```

```sql
INSERT INTO items (embedding) VALUES ('[1,2,3]'), ('[4,5,6]');
```

```sql
SELECT id FROM items ORDER BY embedding <-> '[1,2,4]' LIMIT 1;
```

## 3. Object storage (phase 3)

[Object storage](../stacks/object-storage.md), verified on Docker. You learn what S3 is, how buckets and keys work, and why analytics tools like Parquet files in buckets.

Run the first cells of `work/quickstart.ipynb` in JupyterLab: it writes an object, writes a Parquet file with DuckDB, reads it with Polars and creates an Iceberg table. Then list the bucket with an S3 client of your own.

Then add [Lakehouse](../stacks/lakehouse.md) (not verified, about 16 GB of RAM): a catalog over those files, so the same Iceberg table answers PyIceberg, Trino's SQL and Spark.

## 4. AI (phase 5)

[LLM gateway](../stacks/llm.md) and [JupyterLab](../stacks/jupyter.md), verified on Docker.

- Run the quickstart's first cell: a chat call to the model `default`.
- Call the gateway with `curl` ([how](../stacks/llm.md#check-it)) and read the JSON.
- Build a small agent with LangGraph or Pydantic AI. Both are in the notebook image.
- Score answers with Ragas.
- Change `OLLAMA_DEFAULT_MODEL`, run the installer again, and see that your code doesn't change.

## 5. Pipelines (phase 2)

[Pipelines](../stacks/pipelines.md), not verified. Install it and run the [starter pipeline](../../examples/starter-pipeline/README.md). It loads data, transforms and tests it, embeds it into pgvector and answers questions over it, which ties phases 1, 2 and 5 together.

## 6. Trace your AI app

[Langfuse](../stacks/langfuse.md), not verified. Make a call through the gateway and find its trace. Run the starter pipeline's `run_eval.py` and read the scores.

## 7. Monitor it (phase 6)

[Monitoring](../stacks/monitoring.md) and [Monitoring agent](../stacks/monitoring-agent.md), not verified. Install both, open the four dashboards, and watch the gateway's memory while you send it requests. Stop a service and see what changes. There are no alerts yet.

## Phase 4

[Streaming](../stacks/streaming.md), not verified. Install it, follow "Capture a table", and watch a row you change in PostgreSQL arrive in Kafka UI.

## Then

Build your own project: load a dataset you care about, keep it as Parquet in a bucket, put embeddings in pgvector and answer questions through the gateway. Back it up and test a restore ([Operating the lab](operating-the-lab.md)). Then read [Known limits for production](production-limits.md) to see what separates this from a production system.
