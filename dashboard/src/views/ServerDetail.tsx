import { Lane } from "@/components/Server";
import { StackName } from "@/components/StackName";
import { StateText } from "@/components/state";
import { clock, gb, installedOn, ramOf, serviceUrl, type Lab } from "@/model";
import type { Stack } from "@/types";

export function ServerDetail({ lab, name, open }: { lab: Lab; name: string; open: (s: Stack) => void }) {
  const server = lab.servers.find((s) => s.name === name);
  if (!server) return <p>There is no server called {name}. <a className="underline" href="#/">Back to the overview</a></p>;
  const p = server.profile;
  const stacks = installedOn(lab, server);
  return (
    <>
      <a className="text-elsewhere underline" href="#/">All servers</a>
      <Lane lab={lab} server={server} scale={ramOf(lab, server)} open={open} />
      <h3 className="mt-6 mb-2">Services</h3>
      {stacks.length === 0 ? <p className="text-muted">Nothing installed here.</p> : (
        <ul className="divide-y divide-line rounded-lg border border-line bg-panel">
          {stacks.flatMap((stack) => stack.services
            // Optional containers (the GPU exporter) have no state where they don't run.
            .filter((s) => lab.status[server.name]?.stacks[stack.key]?.services?.[s.unit])
            .map((s) => (
            <li key={s.unit} className="grid grid-cols-[1fr_auto] items-center gap-3 px-3 py-2 sm:grid-cols-[1fr_10rem_6rem]">
              <span className="min-w-0 break-words">{s.name} <span className="text-muted">in <StackName stack={stack} /></span></span>
              <StateText state={lab.status[server.name]?.stacks[stack.key]?.services?.[s.unit] ?? "unknown"} />
              <span className="font-mono max-sm:hidden">
                {s.port && s.protocol === "http"
                  ? <a className="text-elsewhere underline" href={serviceUrl(lab, server, s.port)}>:{s.port}</a>
                  : s.port ? `:${s.port}` : ""}
              </span>
            </li>
          )))}
        </ul>
      )}
      {p && (
        <>
          <h3 className="mt-6 mb-2">Last scan</h3>
          <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1">
            <dt className="text-muted">Processor</dt><dd>{p.cpu_model ?? "unknown"}</dd>
            <dt className="text-muted">Memory</dt><dd>{p.ram_total_mb ? gb(p.ram_total_mb) : "unknown"}</dd>
            <dt className="text-muted">Free disk</dt><dd>{p.disk_free_storage_gb === null ? "unknown" : `${p.disk_free_storage_gb} GB`}</dd>
            <dt className="text-muted">Graphics</dt><dd>{p.gpu_model ?? (p.gpu === "none" ? "none" : "unknown")}</dd>
            <dt className="text-muted">Scanned</dt><dd>{p.scanned_at ? clock(p.scanned_at) : "unknown"}</dd>
          </dl>
        </>
      )}
    </>
  );
}
