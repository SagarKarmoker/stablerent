/** Inline SVG arrows (no unicode arrows, no emoji). Slide on parent-link hover via CSS. */
export function ArrowRight({ size = 16 }: { size?: number }) {
  return (
    <svg className="arrow-icon" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M5 12h14" />
      <path d="m13 6 6 6-6 6" />
    </svg>
  );
}

export function ArrowExternal({ size = 14 }: { size?: number }) {
  return (
    <svg className="arrow-icon arrow-icon-external" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M7 17 17 7" />
      <path d="M8 7h9v9" />
    </svg>
  );
}
