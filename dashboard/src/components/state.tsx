import { STATE_LABEL, stateColor } from "@/model";
import type { State } from "@/types";

/** Glyph plus word, so color is never the only sign. */
export function StateText({ state, children }: { state: State; children?: React.ReactNode }) {
  const [glyph, word] = STATE_LABEL[state];
  return (
    <span className="font-mono" style={{ color: stateColor(state) }}>
      <span aria-hidden="true">{glyph} </span>
      {children ?? word}
    </span>
  );
}
