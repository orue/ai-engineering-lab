// The JSON contract: docs/stacks/dashboard.md. Fields may be added at the same
// schema number, so nothing here rejects what it doesn't know.
export const SCHEMA = 1;

export type State =
  | "running" | "partial" | "failed" | "stopped"
  | "not-installed" | "elsewhere" | "external" | "planned" | "unknown";

export interface Stack {
  key: string;
  name: string;
  status: "available" | "planned";
  tier: "minimum" | "recommended" | "optional";
  phase: string;
  role: string;
  summary: string;
  ram_mb: number;
  depends: string[];
  skills: string[];
  cloud_equivalent: string;
  docs_url: string;
  services: { unit: string; name: string; port: number | null; protocol: string }[];
}

export interface Catalog {
  schema: number;
  version: string;
  tiers: { id: Stack["tier"]; label: string; note: string }[];
  phases: string[];
  stacks: Stack[];
}

export interface Profile {
  scanned_at: string | null;
  cpu_model: string | null;
  cpus: number | null;
  ram_total_mb: number | null;
  disk_free_storage_gb: number | null;
  gpu: string | null;
  gpu_model: string | null;
  gpu_vram_mb: number | null;
  os_id: string | null;
  os_version: string | null;
}

export interface Server {
  name: string;
  address: string | null;
  placed: string[];
  profile: Profile | null;
}

export interface Servers {
  schema: number;
  mode: "single" | "multi";
  this_server: string;
  servers: Server[];
}

export interface Status {
  schema: number;
  updated: string;
  runtime: string;
  host_ram_mb: number;
  backup: { result: string; last_run: number | null; last_ok: number | null } | null;
  stacks: Record<string, { state: State; services?: Record<string, State> }>;
}
