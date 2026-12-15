# Learning path

**For:** learners who want to become AI engineers, and anyone who wants a plan for what to do with the lab.

The catalog groups stacks into six learning **phases**. This page walks through them using only what you can install today. Some phases are thin or empty, because their stacks are not built yet. It says so.

**Read first:** stacks marked *not verified* have not been run on a real server. They are worth trying, but expect rough edges. See [status](status.md).

## The six phases

| Phase | Topic | Installable today | Coming soon |
|---|---|---|---|
| 1-sql | Databases and SQL | PostgreSQL + CloudBeaver, Dashboard | Metabase, MongoDB |
| 2-pipelines | Moving and transforming data | Pipelines (not verified) | n8n |
| 3-lakehouse | Storage for analytics | Object storage | Lakehouse |
| 4-streaming | Real-time data | nothing | Streaming |
| 5-ai | Models, apps and evaluation | LLM gateway, JupyterLab, Langfuse (not verified) | vLLM, Qdrant, Open WebUI |
| 6-mlops | Running ML in production | Monitoring, Monitoring agent (not verified) | MLflow, Forgejo, ZenML |

The install order is not the phase order. Object storage and the LLM gateway come before the pipelines work because JupyterLab needs them. Follow the route below.

## A route through the lab

### Step 1: install Tier 1

Follow [Getting started](getting-started.md). You get PostgreSQL, Object storage, the LLM gateway, JupyterLab and the Dashboard.

Open the Dashboard and find each stack by phase. That is your map.

### Step 2: phase 1, SQL

Stack: [PostgreSQL + CloudBeaver](../stacks/postgres.md). **Verified on Docker.**

You learn: SQL, data modeling, finding slow queries, vector search.

Try, in CloudBeaver's SQL editor:

1. Create a table, insert a few rows and query them with `JOIN` and `GROUP BY`.
2. See which queries are slow. `pg_stat_statements` is already on:

```sql
SELECT query, calls, mean_exec_time FROM pg_stat_statements ORDER BY mean_exec_time DESC LIMIT 5;
```

3. Put `EXPLAIN ANALYZE` in front of a query, add an index, and compare.
4. Try vector search. `pgvector` is installed:

```sql
CREATE TABLE items (id serial PRIMARY KEY, embedding vector(3));
```

```sql
INSERT INTO items (embedding) VALUES ('[1,2,3]'), ('[4,5,6]');
```

```sql
SELECT id FROM items ORDER BY embedding <-> '[1,2,4]' LIMIT 1;
```

Cloud equivalent: RDS / Aurora.

### Step 3: phase 3, object storage

Stack: [Object storage](../stacks/object-storage.md). **Verified on Docker.**

You learn: what S3 is, buckets and keys, path-style addressing, and why analytics tools like Parquet files in buckets.

Try: run the first cells of `work/quickstart.ipynb` in JupyterLab. They write an object, write a Parquet file with DuckDB, read it with Polars and create an Iceberg table. Then list the bucket with an S3 client of your own.

Note: the Lakehouse stack (Iceberg catalog, Spark, Trino) is not built. The `lakehouse` bucket is ready for it. Phase 3 is only the storage layer today.

Cloud equivalent: S3.

### Step 4: phase 5, AI

Stacks: [LLM gateway](../stacks/llm.md) and [JupyterLab](../stacks/jupyter.md). **Verified on Docker.**

You learn: calling a model through an OpenAI-compatible API, why a gateway sits in front, and building small agents and evaluations.

Try:
1. Run the quickstart's first cell: a chat call to the model `default`.
2. Call the gateway with `curl` (see the [LLM gateway guide](../stacks/llm.md#check-it-works)) and read the JSON.
3. Build a small agent with LangGraph or Pydantic AI, both installed in the notebook image.
4. Score answers with Ragas.
5. Switch `OLLAMA_DEFAULT_MODEL` to a different model and run the installer again. Your code does not change.

Cloud equivalents: Bedrock / Azure OpenAI; SageMaker Studio.

### Step 5: phase 2, pipelines

Stack: [Pipelines](../stacks/pipelines.md). **Not verified.**

You learn: orchestration, DAGs, dbt models and tests, loading data with dlt.

Try: install Pipelines, then run the [starter pipeline](../../examples/starter-pipeline/README.md). It loads data, transforms and tests it, embeds it into pgvector and answers questions over it. That ties phases 1, 2 and 5 together.

Cloud equivalent: MWAA / Cloud Composer.

### Step 6: observe your AI app

Stack: [Langfuse](../stacks/langfuse.md). **Not verified.**

You learn: tracing, cost, and evaluating LLM calls.

Try: after installing it, make a call through the gateway and find the trace. Run the starter pipeline's `run_eval.py` and read the scores.

Cloud equivalent: LangSmith.

### Step 7: phase 6, run it like a service

Stacks: [Monitoring](../stacks/monitoring.md) and [Monitoring agent](../stacks/monitoring-agent.md). **Not verified.**

You learn: metrics, logs, dashboards, and how monitoring reads containers.

Try: install both, open the four dashboards, and watch the LLM gateway's memory while you send it requests. Then stop a service and see what changes.

There are no alerts yet, so that part of the topic is not covered.

Cloud equivalents: CloudWatch and its agent.

### Phase 4, streaming

Nothing to install yet. Kafka, Connect with Debezium and Kafka UI are planned.

## What to do next

- Build your own project on the lab: load a dataset you care about, keep it in Parquet in a bucket, put embeddings in pgvector, and answer questions through the gateway.
- Back it up and test a restore. See [Operating the lab](operating-the-lab.md).
- Read [Known limits for production](production-limits.md) to see what separates this from a production system.
