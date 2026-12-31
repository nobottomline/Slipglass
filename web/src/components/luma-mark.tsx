// A viewfinder corner that draws the L, with the light it frames.
export function LumaMark({ size = 18, className }: { size?: number; className?: string }) {
  return <svg width={size} height={size} viewBox="0 0 20 20" className={className} aria-hidden>
    <path d="M4 3v9.5A3.5 3.5 0 0 0 7.5 16H17" fill="none" stroke="currentColor" strokeWidth="2.75" strokeLinecap="round" />
    <circle cx="13" cy="7.25" r="3.9" fill="currentColor" />
  </svg>
}

export function LumaAppIcon({ size = 24 }: { size?: number }) {
  return <span className="grid shrink-0 place-items-center bg-solid text-on-solid"
    style={{ width: size, height: size, borderRadius: size * 0.26 }} role="img" aria-label="LumaKey">
    <LumaMark size={size * 0.62} />
  </span>
}
