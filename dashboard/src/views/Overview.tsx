import { Lane } from "@/components/Server";
import { StackName } from "@/components/StackName";
import { gb, nextStack, ramOf, serverFor, type Lab } from "@/model";
import type { Stack } from "@/types";

export function Overview({ lab, open }: { lab: Lab; open: (s: Stack) => void }) {
  const scale = Math.max(...lab.servers.map((s) => ramOf(lab, s)));
  const next = nextStack(lab);
  return (
    <>
      <p className="mb-4">Mode: <strong>{lab.multi ? "Multi-server" : "Single-server"}</strong></p>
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
