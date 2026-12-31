import { Check, ChevronDown, ChevronLeft, ChevronRight, Copy, RotateCcw, ScanSearch, Square } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react'
import type { Entry, Shot } from './content'
import { IconAction } from './controls'
import { Rich, Tex } from './math'
import { ShotArt } from './shots'

export interface MarkLink {
  active: string | null
  onHover: (mark: string | null) => void
  onOpen: (mark: string) => void
}

/** Keeps the newest item at the top of its pane while it is being written, until the reader scrolls. */
export function useFollow(pane: RefObject<HTMLElement | null>, key: string, active: boolean) {
  const released = useRef(false)
  const target = useRef<HTMLElement | null>(null)
  useEffect(() => {
    const view = pane.current
    if (!view || (!active && !target.current)) return
    if (active) {
      const next = view.querySelector<HTMLElement>('[data-latest]')
      if (next !== target.current) released.current = false
      target.current = next
    }
    if (target.current && !released.current) {
      const still = matchMedia('(prefers-reduced-motion: reduce)').matches
      view.scrollTo({ top: target.current.offsetTop - 2, behavior: still ? 'auto' : 'smooth' })
    }
    // One last scroll follows the finished item, then the pane is the reader's again.
    if (!active) target.current = null
  }, [active, key, pane])
  return () => { released.current = true }
}

export function Sheet({ entries, marks, onRetry, onStop, onSelect, onVerify, onNote }: {
  entries: Entry[]
  marks: MarkLink | null
  onRetry: (id: number) => void
  onStop: (id: number) => void
  onSelect: (id: number, index: number) => void
  onVerify: (() => void) | null
  onNote: (text: string) => void
}) {
  const pane = useRef<HTMLDivElement>(null)
  const working = entries.find(entry => entry.state === 'working')
  const latest = working ?? entries.at(-1)
  const release = useFollow(pane, `${latest?.id}:${latest?.shown}`, !!working)
  return <div ref={pane} className="cv-pane cv-sheet" onWheel={release} tabIndex={-1}>
    {entries.map((entry, i) => <SheetEntry key={entry.id} entry={entry} index={i + 1} latest={entry === latest}
      marks={i === 0 ? marks : null} onRetry={() => onRetry(entry.id)} onStop={() => onStop(entry.id)}
      onSelect={index => onSelect(entry.id, index)} onVerify={i === 0 ? onVerify : null} onNote={onNote} />)}
  </div>
}

function SheetEntry({ entry, index, latest, marks, onRetry, onStop, onSelect, onVerify, onNote }: {
  entry: Entry
  index: number
  latest: boolean
  marks: MarkLink | null
  onRetry: () => void
  onStop: () => void
  onSelect: (index: number) => void
  onVerify: (() => void) | null
  onNote: (text: string) => void
}) {
  const body = useRef<HTMLDivElement>(null)
  // Retry rewrites the answer in place. Holding the old height keeps everything below it still.
  const [held, setHeld] = useState(0)
  const working = entry.state === 'working'
  useLayoutEffect(() => { if (!working) setHeld(0) }, [working])
  const answer = entry.versions[entry.selected]
  const count = entry.versions.length

  return <article className="cv-entry" data-latest={latest || undefined} aria-busy={working}>
    <span className="cv-folio" aria-hidden>{String(index).padStart(2, '0')}</span>
    <div className="cv-body">
      <h2 className="cv-question">{entry.question}</h2>
      {entry.shots.length > 0 && <Shots shots={entry.shots} name={entry.shots[0].kind === 'worksheet' && entry.shots.length === 1 ? 'Captured window' : entry.shots.length === 1 ? 'Pasted image' : `${entry.shots.length} images`} />}
      {!entry.shots.length && entry.origin && <p className="cv-origin">{entry.origin}</p>}

      <div ref={body} style={held ? { minHeight: held } : undefined}>
        <div className="cv-lead" data-state={entry.shown > 0 ? 'set' : working ? 'pending' : 'none'}
          data-active={!!marks && marks.active === answer.leadMark || undefined}>
          {entry.shown > 0
            ? <><span className="cv-result"><Tex tex={`\\boldsymbol{${answer.lead}}`} /></span>{marks && answer.leadMark && <MarkButton mark={answer.leadMark} marks={marks} />}</>
            : <span className="cv-status" role="status">{working ? 'Working it out' : 'Stopped before an answer'}</span>}
        </div>
        <div className="cv-derivation">
          {answer.blocks.slice(0, Math.max(0, entry.shown - 1)).map((block, i) => block.kind === 'text'
            ? <p key={`${entry.selected}-${i}`}><Rich body={block.body} /></p>
            : <div key={`${entry.selected}-${i}`} className="cv-equation"
              data-active={!!marks && !!block.mark && marks.active === block.mark || undefined}>
              <Tex tex={block.tex} display />
              {marks && block.mark && <MarkButton mark={block.mark} marks={marks} />}
            </div>)}
        </div>
      </div>

      <footer className="cv-colophon">
        {working
          ? <button type="button" className="cv-quiet" onClick={onStop}><Square size={11} fill="currentColor" strokeWidth={0} aria-hidden />Stop</button>
          : <>
            {entry.shown > 0 && <CopyButton text={answer.copy} onNote={onNote} />}
            <button type="button" className="cv-quiet" onClick={() => { setHeld(body.current?.offsetHeight ?? 0); onRetry() }}>
              <RotateCcw size={13} strokeWidth={1.7} aria-hidden />Retry
            </button>
            {onVerify && <button type="button" className="cv-quiet" onClick={onVerify}>
              <ScanSearch size={13} strokeWidth={1.7} aria-hidden />Verify
            </button>}
            {entry.state === 'stopped' && entry.shown > 0 && <span className="cv-stopped">Stopped early</span>}
            {count > 1 && <div className="cv-versions" role="group" aria-label="Answer versions">
              <IconAction icon={ChevronLeft} label="Previous answer" disabled={entry.selected === 0} onClick={() => onSelect(entry.selected - 1)} />
              <span aria-live="polite">{entry.selected + 1} / {count}</span>
              <IconAction icon={ChevronRight} label="Next answer" disabled={entry.selected === count - 1} onClick={() => onSelect(entry.selected + 1)} />
            </div>}
          </>}
      </footer>
    </div>
  </article>
}

/** Set like an equation number. It ties a line on the sheet to its note in the ledger. */
function MarkButton({ mark, marks }: { mark: string; marks: MarkLink }) {
  return <button type="button" className="cv-mark" data-active={marks.active === mark || undefined}
    aria-label={`Show ledger note ${mark}`} onClick={() => marks.onOpen(mark)}
    onPointerEnter={() => marks.onHover(mark)} onPointerLeave={() => marks.onHover(null)}
    onFocus={() => marks.onHover(mark)} onBlur={() => marks.onHover(null)}>({mark})</button>
}

function Shots({ shots, name }: { shots: Shot[]; name: string }) {
  const [open, setOpen] = useState(false)
  return <div className="cv-shots">
    <button type="button" className="cv-shot-strip" aria-expanded={open} onClick={() => setOpen(!open)}>
      {shots.map((shot, i) => <span key={i} className="cv-thumb"><ShotArt shot={shot} /></span>)}
      <span className="cv-shot-name">{name}</span>
      <ChevronDown size={14} strokeWidth={1.7} aria-hidden className="cv-turn" data-open={open || undefined} />
    </button>
    <div className="cv-fold" data-open={open || undefined} inert={!open}>
      <div>{shots.map((shot, i) => <figure key={i} className="cv-shot-large"><ShotArt shot={shot} label={name} /></figure>)}</div>
    </div>
  </div>
}

function CopyButton({ text, onNote }: { text: string; onNote: (text: string) => void }) {
  const [copied, setCopied] = useState(false)
  useEffect(() => {
    if (!copied) return
    const timer = setTimeout(() => setCopied(false), 1600)
    return () => clearTimeout(timer)
  }, [copied])
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(text)
      setCopied(true)
    } catch {
      onNote('The browser blocked the clipboard. Select the answer and press ⌘C.')
    }
  }
  const Icon = copied ? Check : Copy
  return <button type="button" className="cv-quiet cv-copy" onClick={copy}>
    <Icon size={13} strokeWidth={1.7} aria-hidden /><span aria-live="polite">{copied ? 'Copied' : 'Copy'}</span>
  </button>
}
