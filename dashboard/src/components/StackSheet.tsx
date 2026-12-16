import * as Dialog from "@radix-ui/react-dialog";
import { X } from "lucide-react";
import { StackName } from "./StackName";
import { StateText } from "./state";
import { gb, hostsOf, serviceUrl, stateOn, type Lab } from "@/model";
import type { Stack } from "@/types";

export function StackSheet({ lab, stack, onClose }: { lab: Lab; stack: Stack | undefined; onClose: () => void }) {
  return (
    <Dialog.Root open={!!stack} onOpenChange={(open) => !open && onClose()}>
      <Dialog.Portal>
        <Dialog.Overlay className="fixed inset-0 bg-black/50" />
        <Dialog.Content className="fixed inset-y-0 right-0 w-full max-w-md overflow-y-auto overscroll-contain border-l border-line bg-panel p-5 text-text">
          {stack && <Body lab={lab} stack={stack} />}
          <Dialog.Close className="absolute top-4 right-4 rounded-md border border-line p-2" aria-label="Close">
            <X size={16} aria-hidden="true" />
          </Dialog.Close>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}

function Body({ lab, stack }: { lab: Lab; stack: Stack }) {
  const hosts = hostsOf(lab, stack);
  return (
    <>
      <Dialog.Title className="mr-12 font-mono text-lg font-semibold"><StackName stack={stack} /></Dialog.Title>
      <Dialog.Description className="mt-2">{stack.summary}</Dialog.Description>
      {hosts.length === 0 ? (
        <p className="mt-4 text-muted">
          {stack.status === "planned" ? "Coming soon." : "Not installed. In the lab menu choose Install a stack."}
        </p>
      ) : (
        <ul className="mt-4 space-y-3">
          {hosts.map((server) => {
            const state = stateOn(lab, server, stack);
            const links = state === "running" || state === "partial"
              ? stack.services.filter((s) => s.port && s.protocol === "http") : [];
            return (
              <li key={server.name} className="rounded-md border border-line p-3">
                <div className="flex justify-between gap-3">
                  <span className="font-mono font-semibold">{server.name}</span>
                  <StateText state={state} />
                </div>
                {links.map((s) => (
                  <a key={s.unit} className="mt-1 block text-elsewhere underline" href={serviceUrl(lab, server, s.port!)}>
                    {s.name} :{s.port}
                  </a>
                ))}
              </li>
            );
          })}
        </ul>
      )}
      <dl className="mt-4 grid grid-cols-[auto_1fr] gap-x-4 gap-y-1">
        <dt className="text-muted">RAM</dt><dd>about {gb(stack.ram_mb)}</dd>
        <dt className="text-muted">Needs</dt><dd>{stack.depends.join(", ") || "nothing"}</dd>
        <dt className="text-muted">Skills</dt><dd>{stack.skills.join(", ").replace(/-/g, " ")}</dd>
        <dt className="text-muted">Cloud</dt><dd>{stack.cloud_equivalent}</dd>
      </dl>
      <ul className="mt-4 space-y-1">
        {stack.status === "available" && (
          <>
            <li><a className="underline" href={`#/docs/stacks/${stack.key}`}>Use it in the lab</a></li>
            <li><a className="underline" href={`#/docs/access/${stack.key}`}>From your computer</a></li>
          </>
        )}
        {stack.docs_url.startsWith("https://") && (
          <li><a className="text-elsewhere underline" href={stack.docs_url} target="_blank" rel="noopener noreferrer">Official documentation ↗</a></li>
        )}
      </ul>
    </>
  );
}
