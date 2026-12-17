import { Moon, Sun } from "lucide-react";
import { lazy, Suspense, useEffect, useState, useSyncExternalStore } from "react";
import lockupDark from "./assets/ailab-lockup-dark.svg";
import lockupLight from "./assets/ailab-lockup-light.svg";
import { StackName } from "./components/StackName";
import { StackSheet } from "./components/StackSheet";
import { StateText } from "./components/state";
import { installedOn, STATE_LABEL, stateOn, type Lab } from "./model";
import type { Stack } from "./types";
import { useLab } from "./useLab";
import { Catalog, type Filters } from "./views/Catalog";
import { Overview } from "./views/Overview";
import { Path } from "./views/Path";
import { ServerDetail } from "./views/ServerDetail";

// The markdown renderer is only fetched when a doc is opened.
const Docs = lazy(() => import("./views/Docs"));

const subscribe = (onChange: () => void) => {
  addEventListener("hashchange", onChange);
  return () => removeEventListener("hashchange", onChange);
};

const TABS = [["", "Overview"], ["catalog", "Catalog"], ["docs", "Docs"], ["path", "Learning path"]];

function storedTheme() {
  try {
    return localStorage.getItem("theme");
  } catch {
    return null;
  }
}

export function App() {
  const { lab, error } = useLab();
  const route = useSyncExternalStore(subscribe, () => location.hash.replace(/^#\/?/, ""));
  // Filters and the open stack live in the URL, so a view can be linked to.
  const [path, query = ""] = route.split("?");
  const [view, arg = ""] = path.split("/");
  const params = new URLSearchParams(query);
  const filters: Filters = {
    tier: params.get("tier") ?? "", role: params.get("role") ?? "", planned: params.get("planned") === "1",
  };
  const [theme, setTheme] = useState(
    () => storedTheme() ?? (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light"),
  );

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    document.querySelector('meta[name="theme-color"]')?.setAttribute("content", theme === "dark" ? "#24273a" : "#eff1f5");
  }, [theme]);

  const toggleTheme = () => {
    const next = theme === "dark" ? "light" : "dark";
    setTheme(next);
    try { localStorage.setItem("theme", next); } catch { /* private window */ }
  };
  const hashWith = (changes: Record<string, string>) => {
    const next = new URLSearchParams(query);
    for (const [key, value] of Object.entries(changes)) value ? next.set(key, value) : next.delete(key);
    return `#/${path}${next.size ? `?${next}` : ""}`;
  };
  const open = (s: Stack) => { location.hash = hashWith({ stack: s.key }); };
  const close = () => location.replace(hashWith({ stack: "" }));
  const setParam = (changes: Record<string, string>) => location.replace(hashWith(changes));
  const setFilters = (f: Filters) =>
    location.replace(hashWith({ tier: f.tier, role: f.role, planned: f.planned ? "1" : "" }));

  return (
    <div className="mx-auto max-w-6xl px-5 pb-16">
      <a href="#main" className="sr-only focus:not-sr-only" onClick={(e) => { e.preventDefault(); document.getElementById("main")?.focus(); }}>
        Skip to content
      </a>
      <header className="mb-6 flex flex-wrap items-center justify-between gap-x-6 gap-y-2 border-b border-line py-4">
        <h1 translate="no">
          {/* Copies of assets/logo/, which is outside the image's build context. */}
          <a href="#/" className="inline-block" aria-label="AI Engineering Lab, go to the overview">
            <img src={theme === "dark" ? lockupDark : lockupLight} alt="" width={661} height={200}
              className="-ml-1.5 h-16 w-auto max-w-full" />
          </a>
        </h1>
        <nav aria-label="Views" className="flex gap-4 max-sm:order-last max-sm:w-full">
          {TABS.map(([id, label]) => (
            <a key={id} href={`#/${id}`} aria-current={view === id ? "page" : undefined}
              className={`border-b-2 py-1 ${view === id ? "border-accent font-semibold" : "border-transparent text-muted"}`}>
              {label}
            </a>
          ))}
        </nav>
        <button type="button" onClick={toggleTheme} className="rounded-md border border-line bg-panel p-2"
          aria-label={theme === "dark" ? "Switch to light theme" : "Switch to dark theme"}>
          {theme === "dark" ? <Sun size={16} aria-hidden="true" /> : <Moon size={16} aria-hidden="true" />}
        </button>
      </header>
      <main id="main" tabIndex={-1}>
        {error && <p role="alert" className="mb-4 text-failed">Couldn’t read the lab’s files. {error}</p>}
        {!lab ? !error && <p role="status">Loading…</p> : (
          <>
            {view !== "server" && view !== "docs" && <Attention lab={lab} open={open} />}
            {view === "catalog" ? <Catalog lab={lab} open={open} filters={filters} setFilters={setFilters} />
              : view === "path" ? <Path lab={lab} open={open} />
              : view === "docs" ? (
                <Suspense fallback={<p role="status">Loading…</p>}>
                  <Docs lab={lab} path={path.split("/").slice(1).join("/")} params={params} setParam={setParam} />
                </Suspense>
              )
              : view === "server" ? <ServerDetail lab={lab} name={safeDecode(arg)} open={open} />
              : <Overview lab={lab} open={open} />}
            <StackSheet lab={lab} stack={lab.catalog.stacks.find((s) => s.key === params.get("stack"))} onClose={close} />
          </>
        )}
      </main>
    </div>
  );
}

function safeDecode(s: string) {
  try {
    return decodeURIComponent(s);
  } catch {
    return s;
  }
}

/** What isn't running, before anything else. */
function Attention({ lab, open }: { lab: Lab; open: (s: Stack) => void }) {
  const wrong = lab.servers.flatMap((server) =>
    installedOn(lab, server)
      .map((stack) => ({ server, stack, state: stateOn(lab, server, stack) }))
      .filter((x) => x.state !== "running"));
  if (!wrong.length) {
    const silent = lab.servers.some((s) => !lab.status[s.name]);
    return silent ? <p className="mb-5">Some servers haven’t reported yet.</p> : null;
  }
  return (
    <div className="mb-5 flex flex-wrap gap-x-5 gap-y-1">
      <span>Needs a look:</span>
      {wrong.map(({ server, stack, state }) => (
        <button key={server.name + stack.key} type="button" className="text-left underline underline-offset-4" onClick={() => open(stack)}>
          <StateText state={state}><StackName stack={stack} /> {STATE_LABEL[state][1]}{lab.multi ? ` on ${server.name}` : ""}</StateText>
        </button>
      ))}
    </div>
  );
}
