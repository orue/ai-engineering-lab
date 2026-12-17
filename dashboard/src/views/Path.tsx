import { Backup, Freshness } from "@/components/Server";
import { StackName } from "@/components/StackName";
import { StateText } from "@/components/state";
import {
  hostsOf, isExternal, machine, nextStack, percent, PHASE_LABEL, ramOf, stateOn, usedRam, type Lab,
} from "@/model";
import type { Stack, State } from "@/types";

// What to show for a stack on several servers: the one that needs a look.
const WORST: State[] = ["failed", "partial", "stopped", "running"];

export function Path({ lab, open }: { lab: Lab; open: (s: Stack) => void }) {
  const next = nextStack(lab);
  const available = lab.catalog.stacks.filter((s) => s.status === "available");
  const have = (s: Stack) => hostsOf(lab, s).length > 0 || isExternal(lab, s);

  return (
    <div className="grid gap-8 md:grid-cols-[1fr_17rem]">
      <ol>
        {lab.catalog.phases.filter((p) => p !== "platform").map((phase, i) => {
          const all = lab.catalog.stacks.filter((s) => s.phase === phase);
          const installable = all.filter((s) => s.status === "available");
          const done = installable.filter(have);
          return (
            <li key={phase} className="grid grid-cols-[3rem_1fr] gap-x-4">
              <div className="flex flex-col items-center" aria-hidden="true">
                <span className={`grid size-9 place-items-center rounded-full border-2 font-mono font-semibold ${done.length ? "border-accent bg-accent text-on-fill" : "border-line"}`}>
                  {i + 1}
                </span>
                <span className="w-0.5 flex-1 bg-line" />
              </div>
              <div className="min-w-0 pb-7">
                <h2 className="text-xl">{PHASE_LABEL[phase] ?? phase}</h2>
                <p className="mb-1 text-muted">
                  {installable.length ? `${done.length} of ${installable.length} installed` : "Nothing to install yet"}
                </p>
                <ul>
                  {all.map((s) => {
                    const hosts = hostsOf(lab, s);
                    const states = hosts.map((h) => stateOn(lab, h, s));
                    const state: State = s.status === "planned" ? "planned"
                      : WORST.find((w) => states.includes(w)) ?? (isExternal(lab, s) ? "external" : "not-installed");
                    return (
                      <li key={s.key}>
                        <button type="button" onClick={() => open(s)}
                          className={`grid w-full grid-cols-[1fr_auto] items-baseline gap-3 rounded-md px-2.5 py-2 text-left hover:bg-panel sm:grid-cols-[1fr_9rem_6rem] ${next?.key === s.key ? "border-2 border-dashed border-accent" : ""} ${s.status === "planned" ? "text-muted" : ""}`}>
                          <span className="min-w-0">
                            <span className="font-mono"><StackName stack={s} /></span>
                            {next?.key === s.key && <span className="ml-2 text-accent">start this next</span>}
                            <span className="block text-muted">{s.skills.join(", ").replace(/-/g, " ")}</span>
                          </span>
                          <StateText state={state} />
                          <span className="font-mono text-muted max-sm:hidden">
                            {!lab.multi ? "" : hosts.length > 1 ? `${hosts.length} servers` : hosts[0]?.name}
                          </span>
                        </button>
                      </li>
                    );
                  })}
                </ul>
              </div>
            </li>
          );
        })}
      </ol>
      <aside className="flex flex-col gap-3 self-start max-md:-order-1 md:sticky md:top-4" aria-label="Progress">
        <div className="rounded-lg border border-line bg-panel p-3.5">
          <p className="font-mono text-xl font-semibold">{available.filter(have).length} of {available.length}</p>
          <p className="text-muted">stacks installed</p>
        </div>
        {lab.servers.map((server) => {
          const pct = percent(usedRam(lab, server), ramOf(lab, server));
          return (
            <div key={server.name} className="rounded-lg border border-line bg-panel p-3.5">
              <h3><a className="hover:underline" href={`#/server/${encodeURIComponent(server.name)}`}>{server.name}</a></h3>
              <p className="text-muted">{machine(server)}</p>
              <div className="mt-1.5 h-1.5 overflow-hidden rounded bg-sunk" aria-hidden="true">
                <div className="h-full bg-accent" style={{ width: `${Math.min(pct, 100)}%` }} />
              </div>
              <p className="font-mono">{pct}% of RAM</p>
              <p><Backup lab={lab} server={server} /></p>
              <Freshness lab={lab} server={server} />
            </div>
          );
        })}
      </aside>
    </div>
  );
}
