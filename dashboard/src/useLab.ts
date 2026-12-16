import { useEffect, useState } from "react";
import type { Lab } from "./model";
import { SCHEMA, type Catalog, type Servers, type Status } from "./types";

async function getJson<T>(url: string): Promise<T> {
  const res = await fetch(url, { cache: "no-store" });
  if (!res.ok) throw new Error(`${url}: ${res.status}`);
  const data = await res.json();
  if (data.schema !== SCHEMA) throw new Error(`${url} has another format. Run ./scripts/update.sh on the server.`);
  return data as T;
}

async function load(): Promise<Lab> {
  const [catalog, servers] = await Promise.all([getJson<Catalog>("catalog.json"), getJson<Servers>("servers.json")]);
  const status = await Promise.all(
    servers.servers.map(async (s) => {
      // This server's own file; the others push theirs into status/.
      const url = s.name === servers.this_server ? "status.json" : `status/${encodeURIComponent(s.name)}.json`;
      return [s.name, await getJson<Status>(url).catch(() => null)] as const;
    }),
  );
  return {
    catalog,
    servers: servers.servers,
    multi: servers.mode === "multi",
    thisServer: servers.this_server,
    status: Object.fromEntries(status),
  };
}

export function useLab() {
  const [lab, setLab] = useState<Lab | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    const refresh = () =>
      load().then(
        (next) => live && (setLab(next), setError(null)),
        (e: Error) => live && setError(e.message),
      );
    refresh();
    const timer = setInterval(() => document.hidden || refresh(), 30_000);
    return () => {
      live = false;
      clearInterval(timer);
    };
  }, []);

  return { lab, error };
}
