# Coming soon

These stacks are in the catalog as planned. They have no installer yet, so you can't select them and there are no guides.

| Stack | What it will be | Phase | Cloud equivalent |
|---|---|---|---|
| Lakehouse | Iceberg with a Lakekeeper catalog, Spark and Trino | 3-lakehouse | Glue + EMR + Athena |
| Streaming | Kafka 4 (KRaft), Kafka Connect with Debezium, Kafka UI | 4-streaming | MSK + DMS |
| vLLM | Larger models on an NVIDIA GPU | 5-ai | SageMaker endpoints |
| Qdrant | A dedicated vector database | 5-ai | OpenSearch / Pinecone |
| MLflow | Experiment tracking and a model registry | 6-mlops | SageMaker / Vertex AI |
| Metabase | Charts and dashboards over your data | 1-database | QuickSight |
| Forgejo | A Git server with CI runners | 6-mlops | GitHub + Actions |
| n8n | Visual workflow automation | 2-pipelines | Step Functions |
| Open WebUI | A chat interface for the gateway's models | 5-ai | none |
| MongoDB | A document database | 1-database | DocumentDB |
| ZenML | A server for ML pipelines | 6-mlops | SageMaker Pipelines |

All are optional tier. No dates are promised. The `lakehouse` and `mlflow` buckets already exist in object storage, ready for them. For what you can do today, see the [learning path](../guides/learning-path.md).
