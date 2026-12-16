import { StackName } from "./StackName";
import { StateText } from "./state";
import {
  clock, day, gb, installedOn, isStale, machine, nextStack, percent, ramOf, serverFor, stateColor, stateOn,
  STATE_LABEL, usedRam, type Lab,
} from "@/model";
import type { Server, Stack } from "@/types";

export function Backup({ lab, server }: { lab: Lab; server: Server }) {
  const status = lab.status[server.name];
  if (!status) return null;
  const b = status.backup;
  if (!b) return <span>No backup yet</span>;
  if (b.result === "ok" && b.last_ok) return <span>Backed up {day(b.last_ok)}</span>;
  return <StateText state="failed">Backup failed{b.last_run ? ` ${day(b.last_run)}` : ""}</StateText>;
}

export function Freshness({ lab, server }: { lab: Lab; server: Server }) {
  const status = lab.status[server.name];
  if (!status) return <p className="font-semibold text-partial">No report yet</p>;
  if (!isStale(status)) return null;
  return <p className="font-semibold text-partial">No report since {clock(status.updated)}</p>;
}

/** One server: the facts, then a RAM bar as long as the machine is big. */
export function Lane({ lab, server, scale, open }: { lab: Lab; server: Server; scale: number; open: (s: Stack) => void }) {
  const total = ramOf(lab, server);
  const used = usedRam(lab, server);
  const stacks = installedOn(lab, server);
  const next = nextStack(lab);
  const nextHere = next && serverFor(lab, next)?.name === server.name ? next : null;
  const status = lab.status[server.name];
  const width = total && scale ? (total / scale) * 100 : 100;
  const share = (mb: number) => (total ? (mb / total) * 100 : 0);
  const faded = !status || isStale(status) ? "opacity-55" : "";

  return (
    <section className="grid gap-x-6 gap-y-3 border-b border-line py-5 md:grid-cols-[13rem_1fr]" aria-label={server.name}>
      <div className="text-sm text-muted">
        <h2 className="text-xl text-text">
          <a className="underline-offset-4 hover:underline" href={`#/server/${encodeURIComponent(server.name)}`}>{server.name}</a>
        </h2>
        {server.address && <p>{server.address}</p>}
        <p>{machine(server)}</p>
        <p>{[server.profile?.os_id === "ubuntu" && `Ubuntu ${server.profile.os_version}`, status?.runtime].filter(Boolean).join(", ")}</p>
        <p><Backup lab={lab} server={server} /></p>
        <Freshness lab={lab} server={server} />
      </div>
      <div className={`min-w-0 ${faded}`}>
        <div className="max-md:!w-full" style={{ width: `${width}%` }}>
          <div className="flex h-11 gap-0.5 overflow-hidden rounded border border-line bg-sunk p-0.5">
            {stacks.map((s) => {
              const state = stateOn(lab, server, s);
              const stopped = state === "stopped";
              return (
                <button
                  key={s.key}
                  type="button"
                  data-segment
                  onClick={() => open(s)}
                  title={`${s.name}, ${gb(s.ram_mb)}`}
                  aria-label={`${s.name}, ${STATE_LABEL[state][1]}, about ${gb(s.ram_mb)}`}
                  className={`min-w-1.5 overflow-hidden rounded-sm text-left font-mono text-xs font-semibold whitespace-nowrap text-on-fill ${stopped ? "hatched" : ""}`}
                  style={{ width: `${share(s.ram_mb)}%`, "--c": stateColor(state), background: stopped ? undefined : "var(--c)" } as React.CSSProperties}
                >
                  {(share(s.ram_mb) * width) / 100 > 9 && (
                    <span className={`ml-1.5 max-md:hidden ${stopped ? "rounded-sm bg-panel px-1 text-text" : ""}`}>
                      {STATE_LABEL[state][0]} {s.key}
                    </span>
                  )}
                </button>
              );
            })}
            {nextHere && (
              <button
                type="button"
                onClick={() => open(nextHere)}
                aria-label={`Next: ${nextHere.name}, about ${gb(nextHere.ram_mb)}`}
                className="overflow-hidden rounded-sm border-2 border-dashed border-accent font-mono text-xs font-semibold whitespace-nowrap text-accent"
                style={{ width: `${share(nextHere.ram_mb)}%` }}
              >
                <span className="max-md:hidden">+ {nextHere.key}</span>
              </button>
            )}
          </div>
        </div>
        <div className="mt-1.5 mb-2.5 flex flex-wrap justify-between gap-x-4 text-sm">
          <span className="font-mono">
            {total ? `${gb(used)} of ${gb(total)} (${percent(used, total)}%) estimated` : `${gb(used)} estimated`}
          </span>
          {nextHere && <span className="text-accent">Next: <StackName stack={nextHere} /> fits here</span>}
        </div>
        <ul className="flex flex-wrap gap-2">
          {stacks.map((s) => {
            const state = stateOn(lab, server, s);
            return (
              <li key={s.key}>
                <button
                  type="button"
                  onClick={() => open(s)}
                  className={`flex min-h-9 items-center gap-2 rounded-md border bg-panel px-2.5 py-1 text-left ${state === "failed" ? "border-failed" : "border-line"}`}
                >
                  <StateText state={state}><span className="text-text"><StackName stack={s} /></span></StateText>
                  {state !== "running"
                    ? <span className="font-mono" style={{ color: stateColor(state) }}>{STATE_LABEL[state][1]}</span>
                    : <span className="sr-only">running</span>}
                </button>
              </li>
            );
          })}
          {status && stacks.length === 0 && <li className="text-muted">Nothing installed here yet.</li>}
        </ul>
      </div>
    </section>
  );
}
