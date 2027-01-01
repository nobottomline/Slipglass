// Two overlapping glass panes — the Slipglass mark.
export function SlipglassMark({ size = 18, className }: { size?: number; className?: string }) {
  return <svg width={size} height={size} viewBox="0 0 20 20" className={className} aria-hidden>
    <rect x="2.5" y="2.5" width="9.5" height="11.5" rx="2.4" fill="currentColor" fillOpacity="0.24" stroke="currentColor" strokeWidth="1.5" strokeOpacity="0.6" />
    <rect x="8" y="6" width="9.5" height="11.5" rx="2.4" fill="currentColor" />
  </svg>
}
