// The lab's mark (assets/logo/ailab-glyph-*.svg): three installed stacks and an
// empty slot. Colors follow the theme through the --logo-* variables.
export function Logo({ size = 22 }: { size?: number | string }) {
  return (
    <svg width={size} height={size} viewBox="28 28 144 144" aria-hidden="true" focusable="false">
      <g transform="rotate(45 100 100)">
        <rect x="52" y="52" width="44" height="44" rx="10" fill="var(--logo-a)" />
        <rect x="104" y="52" width="44" height="44" rx="10" fill="var(--logo-b)" />
        <rect x="52" y="104" width="44" height="44" rx="10" fill="var(--logo-c)" />
        <rect x="106.5" y="106.5" width="39" height="39" rx="7.5" fill="none" stroke="var(--logo-slot)" strokeWidth="5" />
      </g>
    </svg>
  );
}
