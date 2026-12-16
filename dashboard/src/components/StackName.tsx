import { Box } from "lucide-react";
import {
  siApacheairflow, siApachekafka, siApachespark, siForgejo, siGrafana, siJupyter, siMetabase, siMlflow, siMongodb,
  siN8n, siOllama, siPostgresql, siQdrant, siVllm,
} from "simple-icons";
import { Logo } from "./Logo";
import type { Stack } from "@/types";

// The main product of each stack. The logos are their owners' trademarks. A
// stack that isn't here gets a generic box: Simple Icons has no Garage,
// Langfuse, Alloy, Open WebUI or ZenML.
const BRANDS: Record<string, { path: string }> = {
  postgres: siPostgresql,
  llm: siOllama,
  jupyter: siJupyter,
  pipelines: siApacheairflow,
  monitoring: siGrafana,
  lakehouse: siApachespark,
  streaming: siApachekafka,
  vllm: siVllm,
  qdrant: siQdrant,
  mlflow: siMlflow,
  metabase: siMetabase,
  forgejo: siForgejo,
  n8n: siN8n,
  mongodb: siMongodb,
};

const SIZE = "mr-1.5 inline-block size-[1em] shrink-0 align-[-0.125em]";

/** In the text's color, so it reads in both themes and on any background. */
function StackIcon({ id }: { id: string }) {
  // The dashboard is the lab's own page, so it wears the lab's mark.
  if (id === "dashboard") return <span className={SIZE} aria-hidden="true"><Logo size="100%" /></span>;
  const brand = BRANDS[id];
  if (!brand) return <Box className={SIZE} aria-hidden="true" />;
  return (
    <svg className={SIZE} viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" focusable="false">
      <path d={brand.path} />
    </svg>
  );
}

export function StackName({ stack }: { stack: Stack }) {
  return <><StackIcon id={stack.key} />{stack.name}</>;
}
