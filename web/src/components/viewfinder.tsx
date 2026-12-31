export type Aim = 'rest' | 'window' | 'image' | 'audio'

export function Viewfinder({ aim, className }: { aim: Aim; className?: string }) {
  return <svg className={'viewfinder shrink-0 ' + (className ?? '')} data-aim={aim} viewBox="0 0 120 88" width="120" height="88" aria-hidden>
    <rect className="vf-back" x="44" y="19" width="50" height="40" rx="8" />
    <g className="vf-frame">
      <path className="tl" d="M36 34v-6a8 8 0 0 1 8-8h6" />
      <path className="tr" d="M70 20h6a8 8 0 0 1 8 8v6" />
      <path className="br" d="M84 54v6a8 8 0 0 1-8 8h-6" />
      <path className="bl" d="M50 68h-6a8 8 0 0 1-8-8v-6" />
    </g>
    <circle className="vf-light" cx="60" cy="44" r="9" />
    <path className="vf-sound" d="M46 40v8M53 34v20M60 29v30M67 35v18M74 40v8" />
  </svg>
}

export function TileArt({ kind }: { kind: Exclude<Aim, 'rest'> }) {
  return <svg className="tile-art" viewBox="0 0 56 36" width="56" height="36" aria-hidden>
    {kind === 'window' && <>
      <rect className="soft" x="9" y="6" width="38" height="25" rx="4" />
      <path d="M9 12.5h38" />
      <path className="strong" d="M4 8V5a3 3 0 0 1 3-3h4M45 2h4a3 3 0 0 1 3 3v3M52 28v3a3 3 0 0 1-3 3h-4M11 34H7a3 3 0 0 1-3-3v-3" />
    </>}
    {kind === 'image' && <>
      <rect x="17" y="3" width="31" height="23" rx="4" />
      <rect className="over" x="9" y="9" width="33" height="24" rx="4" />
      <path className="strong" d="m12 29 8-9 6 6 4-4 8 7" />
      <circle className="dot" cx="33.5" cy="15.5" r="2.25" />
    </>}
    {kind === 'audio' && <path className="strong" d="M7 15v6M14 10v16M21 5v26M28 12v12M35 3v30M42 9v18M49 15v6" />}
  </svg>
}
