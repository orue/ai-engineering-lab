import { Children, isValidElement, useEffect, useState, type ReactNode } from "react";
import Markdown, { type Components } from "react-markdown";
import remarkGfm from "remark-gfm";
import { StackName } from "@/components/StackName";
import { hostsOf, type Lab } from "@/model";
import type { Server, Stack } from "@/types";

const OSES = ["macOS", "Windows", "Debian", "Fedora"] as const;
type Os = (typeof OSES)[number];

/** The one picked in the address, else a guess. Most Linux browsers don't name
 *  their distribution, so those get Debian. */
function chosenOs(picked: string | null): Os {
  const named = OSES.find((os) => os.toLowerCase() === picked);
  if (named) return named;
  const agent = navigator.userAgent;
  if (/Win/.test(agent)) return "Windows";
  if (/Fedora/.test(agent)) return "Fedora";
  return /Linux/.test(agent) && !/Android/.test(agent) ? "Debian" : "macOS";
}

// Every other page is reached from a link in one of these.
const GUIDES: [path: string, title: string][] = [
  ["guides/getting-started", "Getting started"],
  ["guides/learning-path", "Learning path"],
  ["guides/operating-the-lab", "Operating the lab"],
  ["guides/troubleshooting", "Troubleshooting"],
  ["README", "All documentation"],
];

const slug = (text: string) => text.toLowerCase().replace(/[^\p{L}\p{N}\s_-]/gu, "").trim().replace(/\s/g, "-");

const textOf = (node: ReactNode): string =>
  Children.toArray(node)
    .map((c) => (typeof c === "string" || typeof c === "number" ? String(c)
      : isValidElement<{ children?: ReactNode }>(c) ? textOf(c.props.children) : ""))
    .join("");

/** A link written for the repo, as an address in the dashboard; null when the page isn't published. */
function docHref(from: string, href: string) {
  const [file, anchor] = href.split("#");
  const url = new URL(file, `http://docs.invalid/docs/${from}.md`);
  if (url.host !== "docs.invalid" || !url.pathname.startsWith("/docs/") || !url.pathname.endsWith(".md")) return null;
  return `#/docs/${url.pathname.slice(6, -3)}${anchor ? `?at=${anchor}` : ""}`;
}

const scrollTo = (id: string) => document.getElementById(id)?.scrollIntoView();

function components(path: string): Components {
  const heading = (Tag: "h1" | "h2" | "h3") =>
    ({ children }: { children?: ReactNode }) => <Tag id={slug(textOf(children))}>{children}</Tag>;
  return {
    h1: heading("h1"),
    h2: heading("h2"),
    h3: heading("h3"),
    a: ({ href = "", children }) => {
      if (/^https?:\/\//.test(href)) return <a href={href} target="_blank" rel="noopener noreferrer">{children}</a>;
      // The address bar is the router's, so a jump within the page is a button.
      if (href.startsWith("#"))
        return <button type="button" className="underline" onClick={() => scrollTo(href.slice(1))}>{children}</button>;
      const to = docHref(path, href);
      return to ? <a href={to}>{children}</a> : <>{children}</>;
    },
    table: ({ children }) => <div className="overflow-x-auto"><table>{children}</table></div>,
  };
}

/** An access page is an intro, then one "## <system>" section for each of OSES. */
function forOs(text: string, os: Os) {
  const [intro, ...rest] = text.split(new RegExp(`^## (${OSES.join("|")})$`, "m"));
  const at = rest.indexOf(os);
  return at < 0 ? text : `${intro}\n${rest[at + 1]}`;
}

function usePage(path: string) {
  const [page, setPage] = useState<{ path: string; text: string | null }>();
  useEffect(() => {
    let live = true;
    fetch(`docs/${path}.md`, { cache: "no-store" })
      .then((res) => (res.ok ? res.text() : Promise.reject()))
      .then(
        (text) => live && setPage({ path, text }),
        () => live && setPage({ path, text: null }),
      );
    return () => { live = false; };
  }, [path]);
  return page?.path === path ? page.text : undefined;
}

interface Props {
  lab: Lab;
  path: string;
  params: URLSearchParams;
  setParam: (changes: Record<string, string>) => void;
}

export default function Docs({ lab, path, params, setParam }: Props) {
  if (!path) return <Index lab={lab} />;
  if (!/^[\w-]+(\/[\w-]+)*$/.test(path)) return <p>No such page.</p>;
  return <Page lab={lab} path={path} params={params} setParam={setParam} />;
}

function Index({ lab }: { lab: Lab }) {
  return (
    <div className="space-y-8">
      <section>
        <h2 className="mb-3 text-base">Stacks</h2>
        <ul className="divide-y divide-line border-y border-line">
          {lab.catalog.stacks.filter((s) => s.status === "available").map((s) => (
            <li key={s.key} className="flex flex-wrap items-baseline gap-x-5 gap-y-1 py-3">
              <span className="w-56 font-mono font-semibold"><StackName stack={s} /></span>
              <a className="underline" href={`#/docs/stacks/${s.key}`}>Use it in the lab</a>
              <a className="underline" href={`#/docs/access/${s.key}`}>From your computer</a>
              <Official stack={s} />
            </li>
          ))}
        </ul>
      </section>
      <section>
        <h2 className="mb-3 text-base">The whole lab</h2>
        <ul className="space-y-2">
          <li><a className="underline" href="#/docs/access/README">Reach every service from macOS, Windows or Linux</a></li>
          {GUIDES.map(([to, title]) => <li key={to}><a className="underline" href={`#/docs/${to}`}>{title}</a></li>)}
        </ul>
      </section>
      <p className="text-sm text-muted">
        Stack icons are from <Credit href="https://simpleicons.org">Simple Icons</Credit>, shown in one color. The logos
        are trademarks of their owners and don’t imply endorsement. The Forgejo logo is by the Forgejo
        project, <Credit href="https://codeberg.org/forgejo/meta/src/branch/readme/branding/README.md#logo">under
        CC BY-SA 4.0</Credit>.
      </p>
    </div>
  );
}

function Credit({ href, children }: { href: string; children: ReactNode }) {
  return <a className="underline" href={href} target="_blank" rel="noopener noreferrer">{children}</a>;
}

function Official({ stack }: { stack: Stack }) {
  if (!stack.docs_url.startsWith("https://")) return null;
  return <a className="text-elsewhere underline" href={stack.docs_url} target="_blank" rel="noopener noreferrer">Official documentation ↗</a>;
}

/** The server's own address. Through a tunnel the browser says localhost, which
 *  would be wrong in an ssh command, so then it stays "<server>". */
function addressOf(server: Server) {
  if (server.address) return server.address;
  return /^(localhost|127\.|\[::1\])/.test(location.hostname) ? "<server>" : location.hostname;
}

function Page({ lab, path, params, setParam }: Props) {
  const text = usePage(path);
  const [section, key] = path.split("/");
  const isAccess = section === "access";
  const stack = isAccess || section === "stacks" ? lab.catalog.stacks.find((s) => s.key === key) : undefined;
  // "<server>" in a page becomes the address of a server that runs the stack.
  const hosts = stack ? hostsOf(lab, stack) : lab.servers.length === 1 ? lab.servers : [];
  const server = hosts.find((v) => v.name === params.get("server")) ?? hosts[0];
  const os = chosenOs(params.get("os"));

  const at = params.get("at");
  useEffect(() => {
    if (text && at) scrollTo(at);
  }, [text, at]);

  let shown = text ?? "";
  if (isAccess) shown = forOs(shown, os);
  if (server) shown = shown.replaceAll("<server>", addressOf(server));

  return (
    <article className="max-w-3xl">
      <p className="mb-4"><a className="underline" href="#/docs">All docs</a></p>
      {stack && (
        <nav aria-label={`${stack.name} documentation`} className="mb-5 flex flex-wrap items-baseline gap-x-5 gap-y-2 border-b border-line pb-3">
          {[["stacks", "Use it in the lab"], ["access", "From your computer"]].map(([id, label]) => (
            <a key={id} href={`#/docs/${id}/${stack.key}`} aria-current={section === id ? "page" : undefined}
              className={section === id ? "border-b-2 border-accent font-semibold" : "text-muted"}>
              {label}
            </a>
          ))}
          <Official stack={stack} />
        </nav>
      )}
      <div className="mb-4 flex flex-wrap items-center gap-x-5 gap-y-2">
        {isAccess && (
          <div role="group" aria-label="Operating system" className="flex flex-wrap gap-2">
            {OSES.map((name) => (
              <button key={name} type="button" aria-pressed={os === name} onClick={() => setParam({ os: name.toLowerCase() })}
                className={`rounded-md border px-3 py-1 ${os === name ? "border-accent bg-sunk font-semibold" : "border-line bg-panel"}`}>
                {name}
              </button>
            ))}
          </div>
        )}
        {hosts.length > 1 && (
          <label>
            Server{" "}
            <select value={server?.name} onChange={(e) => setParam({ server: e.target.value })}
              className="rounded-md border border-line bg-panel px-2 py-1">
              {hosts.map((v) => <option key={v.name}>{v.name}</option>)}
            </select>
          </label>
        )}
      </div>
      {text === undefined ? <p role="status">Loading…</p>
        : text === null ? <p role="alert">This page isn’t published. Run ./scripts/update.sh on the dashboard’s server.</p>
        : <div className="doc"><Markdown remarkPlugins={[remarkGfm]} components={components(path)}>{shown}</Markdown></div>}
    </article>
  );
}
