import type { LucideIcon } from 'lucide-react'
import { useId, type CSSProperties, type ReactNode } from 'react'
import type { Shot } from './content'

export const icon = { size: 16, strokeWidth: 1.75, 'aria-hidden': true } as const

export function IconButton({ icon: Icon, label, keys, className = '', ...rest }: {
  icon: LucideIcon
  label: string
  keys?: string
  className?: string
  disabled?: boolean
  'aria-pressed'?: boolean
  onClick: () => void
}) {
  return <button type="button" className={`fx-icon ${className}`} aria-label={label} title={keys ? `${label}  ${keys}` : label} {...rest}>
    <Icon {...icon} />
  </button>
}

// Real radios, so arrow keys and screen readers work without extra code.
export function Segments<T extends string>({ label, value, options, onChange, className = '', testId }: {
  label: string
  value: T
  options: { value: T; label: string }[]
  onChange: (value: T) => void
  className?: string
  testId?: string
}) {
  const name = useId()
  const index = Math.max(0, options.findIndex(option => option.value === value))
  return <div role="radiogroup" aria-label={label} className={`fx-segments ${className}`} data-testid={testId}
    style={{ '--count': options.length, '--index': index } as CSSProperties}>
    <span className="fx-thumb" aria-hidden />
    {options.map(option => <label key={option.value}>
      <input type="radio" name={name} checked={option.value === value} onChange={() => onChange(option.value)} />
      <span>{option.label}</span>
    </label>)}
  </div>
}

export function Toggle({ label, checked, onChange }: { label: string; checked: boolean; onChange: (checked: boolean) => void }) {
  return <button type="button" role="switch" aria-checked={checked} aria-label={label} className="fx-toggle"
    onClick={() => onChange(!checked)}><span /></button>
}

export function Keys({ value }: { value: string }) {
  return <span className="fx-keys" aria-label={value}>
    {[...value.matchAll(/[⌃⌥⇧⌘]|[^⌃⌥⇧⌘]+/g)].map(([key]) => <kbd key={key}>{key}</kbd>)}
  </span>
}

// Height follows content through a grid track, so closing never needs a measurement.
export function Fold({ open, children }: { open: boolean; children: ReactNode }) {
  return <div className="fx-fold" data-open={open || undefined} inert={!open}><div>{children}</div></div>
}

export function ShotView({ shot }: { shot: Shot }) {
  if (shot.kind === 'image') return <img src={shot.url} alt={shot.name} />
  return <svg viewBox="0 0 300 200" role="img" aria-label={`Problem ${shot.problem}: ${shot.formula}`}>
    <rect width="300" height="200" fill="#fdfdfb" />
    <text x="24" y="46" fill="#4a5058" fontSize="19" fontWeight="600" fontFamily="-apple-system, sans-serif">Problem {shot.problem}</text>
    <text x="24" y="100" fill="#14181f" fontSize="35" fontStyle="italic" fontFamily="'Times New Roman', serif">{shot.formula}</text>
    <path d="M24 134h238M24 154h214M24 174h150" stroke="#cdd2d8" strokeWidth="6" strokeLinecap="round" />
  </svg>
}

export function Mark({ size = 18 }: { size?: number }) {
  return <svg className="fx-mark" width={size} height={size} viewBox="0 0 20 20" aria-hidden>
    <path d="M4 3v9.5A3.5 3.5 0 0 0 7.5 16H17" fill="none" stroke="currentColor" strokeWidth="2.75" strokeLinecap="round" />
    <circle cx="13" cy="7.25" r="3.9" fill="currentColor" />
  </svg>
}

export type Aim = 'rest' | 'window' | 'image' | 'audio'

// A viewfinder that previews the action under the pointer: it opens around a
// window, stacks a second frame for an image, and turns its light into sound.
export function Viewfinder({ aim }: { aim: Aim }) {
  return <svg className="fx-viewfinder" data-aim={aim} viewBox="0 0 120 88" width="120" height="88" aria-hidden>
    <rect className="fx-vf-back" x="44" y="19" width="50" height="40" rx="8" />
    <g className="fx-vf-frame">
      <path className="tl" d="M36 34v-6a8 8 0 0 1 8-8h6" />
      <path className="tr" d="M70 20h6a8 8 0 0 1 8 8v6" />
      <path className="br" d="M84 54v6a8 8 0 0 1-8 8h-6" />
      <path className="bl" d="M50 68h-6a8 8 0 0 1-8-8v-6" />
    </g>
    <circle className="fx-vf-light" cx="60" cy="44" r="9" />
    <path className="fx-vf-sound" d="M46 40v8M53 34v20M60 29v30M67 35v18M74 40v8" />
  </svg>
}

export function TileArt({ kind }: { kind: 'window' | 'image' | 'audio' }) {
  return <svg className="fx-tile-art" viewBox="0 0 56 36" width="56" height="36" aria-hidden>
    {kind === 'window' && <>
      <rect className="soft" x="9" y="6" width="38" height="25" rx="4" />
      <path className="line" d="M9 12.5h38" />
      <path className="strong" d="M4 8V5a3 3 0 0 1 3-3h4M45 2h4a3 3 0 0 1 3 3v3M52 28v3a3 3 0 0 1-3 3h-4M11 34H7a3 3 0 0 1-3-3v-3" />
    </>}
    {kind === 'image' && <>
      <rect className="line" x="17" y="3" width="31" height="23" rx="4" />
      <rect className="soft over" x="9" y="9" width="33" height="24" rx="4" />
      <path className="strong" d="m12 29 8-9 6 6 4-4 8 7" />
      <circle className="dot" cx="33.500" cy="15.500" r="2.250" />
    </>}
    {kind === 'audio' && <path className="strong" d="M7 15v6M14 10v16M21 5v26M28 12v12M35 3v30M42 9v18M49 15v6" />}
  </svg>
}
