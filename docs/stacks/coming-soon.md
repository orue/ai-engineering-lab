# Coming soon

These stacks are in the catalog as **planned**. They have no installer and cannot be selected, so there are no guides for them yet.

| Stack | What it will be | Tier | Phase | Cloud equivalent |
|---|---|---|---|---|
| Lakehouse | An Iceberg lakehouse: Lakekeeper catalog, Spark and Trino | optional | 3-lakehouse | Glue + EMR + Athena |
| Streaming | Kafka 4 in KRaft mode, Kafka Connect with Debezium, and Kafka UI | optional | 4-streaming | MSK + DMS |
| vLLM | Larger models on an NVIDIA GPU | optional | 5-ai | SageMaker endpoints |
| Qdrant | A dedicated vector database | optional | 5-ai | OpenSearch / Pinecone |
| MLflow | Experiment tracking and a model registry | optional | 6-mlops | SageMaker / Vertex AI |
| Metabase | Charts and dashboards over your data | optional | 1-sql | QuickSight |
| Forgejo | A Git server with CI runners | optional | 6-mlops | GitHub + Actions |
| n8n | Visual workflow automation | optional | 2-pipelines | Step Functions |
| Open WebUI | A chat interface for the models behind the gateway | optional | 5-ai | none |
| MongoDB | A document database | optional | 1-sql | DocumentDB |
| ZenML | A server for ML pipelines | optional | 6-mlops | SageMaker Pipelines |

Until then, the installed stacks cover these phases: see the [learning path](../guides/learning-path.md). The object storage buckets `lakehouse` and `mlflow` already exist, so those stacks will have somewhere to write.

Source: `PLANNED_STACKS` and the catalog arrays in `scripts/lib-ai-engineering-lab.sh`. Dates are not promised.
