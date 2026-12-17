import { Lane } from "@/components/Server";
import { StackName } from "@/components/StackName";
import { gb, nextStack, ramOf, serverFor, type Lab } from "@/model";
import type { Stack } from "@/types";

export function Overview({ lab, open }: { lab: Lab; open: (s: Stack) => void }) {
  const scale = Math.max(...lab.servers.map((s) => ramOf(lab, s)));
  const next = nextStack(lab);
  const count = lab.servers.length;
  return (
    <>
      <p className="mb-4">
        <strong>{lab.multi ? "Multi-server lab" : "Single-server lab"}</strong>
        <span className="text-muted"> · {lab.multi ? `${count} ${count === 1 ? "server" : "servers"}` : "everything runs on one machine"}</span>
      </p>
      {next && !serverFor(lab, next) && (
        <p className="mb-2">
          Next would be{" "}
          <button type="button" className="text-accent underline" onClick={() => open(next)}><StackName stack={next} /></button>
          , but no server has about {gb(next.ram_mb)} free.
        </p>
      )}
      {lab.servers.map((server) => <Lane key={server.name} lab={lab} server={server} scale={scale} open={open} />)}
    </>
  );
}
