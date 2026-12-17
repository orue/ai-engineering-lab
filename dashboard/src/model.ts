import type { Catalog, Server, Servers, Stack, State, Status } from "./types";

export interface Lab {
  catalog: Catalog;
  servers: Server[];
  multi: boolean;
  thisServer: string;
  status: Record<string, Status | null>;
}

// The timer writes every minute, so five minutes of silence means trouble.
const STALE_AFTER_MS = 5 * 60_000;

export const PHASE_LABEL: Record<string, string> = {
  "1-database": "Database", "2-pipelines": "Pipelines", "3-lakehouse": "Lakehouse",
  "4-streaming": "Streaming", "5-ai": "AI", "6-mlops": "MLOps", platform: "Platform",
};

export const STATE_LABEL: Record<State, [glyph: string, word: string]> = {
  running: ["●", "running"],
  partial: ["◐", "partly running"],
  failed: ["✗", "failed"],
  stopped: ["○", "stopped"],
  elsewhere: ["→", "elsewhere"],
  external: ["↗", "external provider"],
  planned: ["⋯", "coming soon"],
  "not-installed": ["–", "not installed"],
  unknown: ["?", "no report"],
};

export const stateColor = (state: State) =>
  `var(--${state === "external" ? "elsewhere" : state === "not-installed" || state === "unknown" ? "planned" : state})`;

export const isInstalled = (s: State) => s === "running" || s === "partial" || s === "failed" || s === "stopped";

export function stateOn(lab: Lab, server: Server, stack: Stack): State {
  if (stack.status === "planned") return "planned";
  const status = lab.status[server.name];
  if (!status) return "unknown";
  return status.stacks[stack.key]?.state ?? "not-installed";
}

export const installedOn = (lab: Lab, server: Server) =>
  lab.catalog.stacks.filter((s) => isInstalled(stateOn(lab, server, s)));

export const hostsOf = (lab: Lab, stack: Stack) =>
  lab.servers.filter((v) => isInstalled(stateOn(lab, v, stack)));

export const isExternal = (lab: Lab, stack: Stack) =>
  lab.servers.some((v) => stateOn(lab, v, stack) === "external");

export const ramOf = (lab: Lab, server: Server) =>
  lab.status[server.name]?.host_ram_mb || server.profile?.ram_total_mb || 0;

export const usedRam = (lab: Lab, server: Server) =>
  installedOn(lab, server).reduce((sum, s) => sum + s.ram_mb, 0);

export const percent = (part: number, whole: number) => (whole ? Math.round((part * 100) / whole) : 0);

export const gb = (mb: number) => `${+(mb / 1024).toFixed(1)} GB`;

export const isStale = (status: Status, now = Date.now()) => now - Date.parse(status.updated) > STALE_AFTER_MS;

export const clock = (iso: string) =>
  new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));

export const day = (seconds: number) =>
  new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short" }).format(new Date(seconds * 1000));

/** The first stack nobody runs, by tier; what it needs comes first. */
export function nextStack(lab: Lab): Stack | null {
  const byKey = new Map(lab.catalog.stacks.map((s) => [s.key, s]));
  const rank = { minimum: 0, recommended: 1, optional: 2 };
  const missing = (s: Stack) => s.status === "available" && !hostsOf(lab, s).length && !isExternal(lab, s);
  let next = lab.catalog.stacks.filter(missing).sort((a, b) => rank[a.tier] - rank[b.tier])[0];
  const seen = new Set<string>();
  while (next && !seen.has(next.key)) {
    seen.add(next.key);
    const need = next.depends.map((k) => byKey.get(k)).find((d) => d && missing(d));
    if (!need) break;
    next = need;
  }
  return next ?? null;
}

/** Where to put it: where it's placed, else the most free RAM it fits in. */
export function serverFor(lab: Lab, stack: Stack): Server | null {
  const placed = lab.servers.find((v) => v.placed.includes(stack.key));
  if (placed) return placed;
  const free = (v: Server) => ramOf(lab, v) - usedRam(lab, v);
  return lab.servers.filter((v) => lab.status[v.name] && free(v) >= stack.ram_mb).sort((a, b) => free(b) - free(a))[0] ?? null;
}

export function machine(server: Server): string {
  const p = server.profile;
  if (!p) return "Not scanned yet";
  return [
    p.cpus && `${p.cpus} cores`,
    p.ram_total_mb && gb(p.ram_total_mb),
    p.gpu_model ?? (p.gpu === "none" ? "no GPU" : null),
  ].filter(Boolean).join(", ");
}

/** A link to a service, from the browser's side. */
export function serviceUrl(lab: Lab, server: Server, port: number): string {
  const host = server.name === lab.thisServer || !server.address ? location.hostname : server.address;
  return `http://${host}:${port}`;
}

export type { Catalog, Servers };
