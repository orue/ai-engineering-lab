import { Fragment } from "react";
import { Backup } from "@/components/Server";
import { StackName } from "@/components/StackName";
import { StateText } from "@/components/state";
import {
  gb, isInstalled, isStale, machine, nextStack, percent, PHASE_LABEL, ramOf, stateOn, usedRam, type Lab,
} from "@/model";
import type { Stack } from "@/types";

export interface Filters { tier: string; role: string; planned: boolean }

export function Catalog({ lab, open, filters, setFilters }: {
  lab: Lab; open: (s: Stack) => void; filters: Filters; setFilters: (f: Filters) => void;
}) {
  const next = nextStack(lab);
  const shown = lab.catalog.stacks.filter((s) =>
    (filters.planned || s.status === "available") &&
    (!filters.tier || s.tier === filters.tier) &&
    (!filters.role || s.role === filters.role));
  const roles = [...new Set(lab.catalog.stacks.map((s) => s.role))];
  const columns = lab.servers.length + 4;
  const anyPlanned = lab.catalog.stacks.some((s) => s.status === "planned");

  return (
    <>
      <div className="mb-3 flex flex-wrap items-center gap-4">
        <Select label="Tier" value={filters.tier} onChange={(tier) => setFilters({ ...filters, tier })}
          options={lab.catalog.tiers.map((t) => [t.id, t.label])} />
        <Select label="Role" value={filters.role} onChange={(role) => setFilters({ ...filters, role })}
          options={roles.map((r) => [r, r])} />
        {anyPlanned && (
          <label className="flex items-center gap-2">
            <input type="checkbox" checked={filters.planned}
              onChange={(e) => setFilters({ ...filters, planned: e.target.checked })} />
            Show coming soon
          </label>
        )}
      </div>
      <div className="relative overflow-x-auto rounded-lg border border-line bg-panel">
        <table className="w-full border-collapse text-left [&_td]:border-b [&_td]:border-line [&_td]:px-3 [&_td]:py-2 [&_th]:border-b [&_th]:border-line [&_th]:px-3 [&_th]:py-2 [&_th]:align-top">
          <thead>
            <tr>
              <th scope="col">Stack</th>
              {lab.servers.map((server) => {
                const pct = percent(usedRam(lab, server), ramOf(lab, server));
                const status = lab.status[server.name];
                return (
                  <th key={server.name} scope="col" className="min-w-40">
                    <a href={`#/server/${encodeURIComponent(server.name)}`} className="hover:underline">{server.name}</a>
                    <span className="block font-sans text-sm font-normal text-muted">{machine(server)}</span>
                    <span className="block font-sans text-sm font-normal text-muted">
                      {pct}% of RAM <br /> <Backup lab={lab} server={server} />
                      {status && isStale(status) && <span className="block font-semibold text-partial">stale</span>}
                    </span>
                    <span className="mt-1.5 block h-1.5 overflow-hidden rounded bg-sunk" aria-hidden="true">
                      <span className="block h-full bg-accent" style={{ width: `${Math.min(pct, 100)}%` }} />
                    </span>
                  </th>
                );
              })}
              <th scope="col">Tier</th>
              <th scope="col">RAM</th>
              <th scope="col">Cloud equivalent</th>
            </tr>
          </thead>
          <tbody>
            {lab.catalog.phases.map((phase) => {
              const rows = shown.filter((s) => s.phase === phase);
              if (!rows.length) return null;
              return (
                <Fragment key={phase}>
                  <tr><th colSpan={columns} scope="colgroup" className="bg-sunk text-sm">{PHASE_LABEL[phase] ?? phase}</th></tr>
                  {rows.map((s) => (
                    <tr key={s.key} className={s.status === "planned" ? "text-muted" : ""}>
                      <th scope="row">
                        <button type="button" className="text-left font-semibold underline-offset-4 hover:underline" onClick={() => open(s)}><StackName stack={s} /></button>
                        {next?.key === s.key && <span className="ml-2 text-accent">next</span>}
                      </th>
                      {lab.servers.map((server) => {
                        const state = stateOn(lab, server, s);
                        return (
                          <td key={server.name}>
                            {isInstalled(state) || state === "external" || state === "planned"
                              ? <StateText state={state} />
                              : <span className="text-muted"><span aria-hidden="true">·</span><span className="sr-only">not here</span></span>}
                          </td>
                        );
                      })}
                      <td className="text-muted">{s.tier}</td>
                      <td className="font-mono whitespace-nowrap">{gb(s.ram_mb)}</td>
                      <td className="text-muted">{s.cloud_equivalent}</td>
                    </tr>
                  ))}
                </Fragment>
              );
            })}
            {shown.length === 0 && <tr><td colSpan={columns}>No stack matches these filters.</td></tr>}
          </tbody>
        </table>
      </div>
    </>
  );
}

function Select({ label, value, onChange, options }: {
  label: string; value: string; onChange: (v: string) => void; options: string[][];
}) {
  return (
    <label className="flex items-center gap-2">
      {label}
      <select className="rounded-md border border-line bg-panel px-2 py-1 text-text" value={value} onChange={(e) => onChange(e.target.value)}>
        <option value="">All</option>
        {options.map(([id, text]) => <option key={id} value={id}>{text}</option>)}
      </select>
    </label>
  );
}
