import { Lane } from "@/components/Server";
import { ramOf, type Lab } from "@/model";
import type { Stack } from "@/types";

export function Overview({ lab, open }: { lab: Lab; open: (s: Stack) => void }) {
  const scale = Math.max(...lab.servers.map((s) => ramOf(lab, s)));
  return (
    <>
      <p className="mb-4">Mode: <strong>{lab.multi ? "Multi-server" : "Single-server"}</strong></p>
      {lab.servers.map((server) => <Lane key={server.name} lab={lab} server={server} scale={scale} open={open} />)}
    </>
  );
}
