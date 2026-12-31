import { ArrowLeft, Check, ChevronRight, Copy, Equal, FileText, SquareTerminal } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { flushSync } from 'react-dom'
import { plain, type Finding, type Source } from './content'
import { Blocks, type OpenSource } from './math'
import { Fold, IconButton, Segments } from './parts'
import { useCopy, useFollow } from './quick'

const KINDS = { page: FileText, run: SquareTerminal, compare: Equal }

function FindingView({ finding, live, first, onCite }: { finding: Finding; live: boolean; first: boolean; onCite: OpenSource }) {
  const [open, setOpen] = useState(false)
  const [copied, copy] = useCopy()
  const { report } = finding.topic
  const blocks = report.blocks.slice(0, finding.shown)
  const done = finding.shown === report.blocks.length
  return <article className="fx-finding" data-item={finding.id} data-testid="finding" aria-busy={live}>
    <h2>{finding.question}</h2>
    {report.checks.length > 0 ? <>
      <button type="button" className="fx-verdict" data-testid="steps" aria-expanded={open} onClick={() => setOpen(!open)}>
        <span className="fx-seal" data-done={done || undefined}><Check size={12} strokeWidth={3} aria-hidden /></span>
        <strong>{done ? report.verdict : live ? 'Checking' : 'Stopped before the end'}</strong>
        <span>{report.checks.length} {report.checks.length === 1 ? 'check' : 'checks'}</span>
        <ChevronRight size={14} strokeWidth={2} aria-hidden />
      </button>
      <Fold open={open}>
        <ol className="fx-checks">
          {report.checks.map(({ kind, label, detail }) => {
            const Icon = KINDS[kind]
            return <li key={label}>
              <Icon size={15} strokeWidth={1.75} aria-hidden />
              <span>{label}</span>
              <span data-kind={kind}>{detail}</span>
            </li>
          })}
        </ol>
      </Fold>
    </> : first && <p className="fx-verdict-text">{report.verdict}</p>}
    <div className="fx-answer"><Blocks blocks={blocks} onCite={onCite} /></div>
    {done && <footer>
      {report.source && <button type="button" className="fx-source-chip" onClick={event => onCite(event.currentTarget)}>
        <span>1</span>{report.source.title}<em>p. {report.source.page}</em>
      </button>}
      <IconButton icon={copied ? Check : Copy} label={copied ? 'Copied' : 'Copy report'} onClick={() => copy(plain(blocks))} />
    </footer>}
  </article>
}

const OPEN = { duration: 420, easing: 'cubic-bezier(0.32, 0.72, 0, 1)', fill: 'both' } as const

// The page grows out of the citation that was clicked and folds back into it.
function SourcePage({ source, from, onClosed }: { source: Source; from: HTMLElement; onClosed: () => void }) {
  const sheet = useRef<HTMLElement>(null)
  const veil = useRef<HTMLDivElement>(null)
  const motion = useRef<Animation[]>([])
  const [view, setView] = useState<'scan' | 'text'>('scan')

  useLayoutEffect(() => {
    const el = sheet.current!
    const box = el.getBoundingClientRect()
    const pill = from.getBoundingClientRect()
    // The preview may be drawn scaled down.
    const scale = box.width / el.offsetWidth || 1
    const clamp = (value: number, size: number) => Math.min(Math.max(value / scale, 0), size)
    const top = clamp(pill.top - box.top, el.offsetHeight)
    const left = clamp(pill.left - box.left, el.offsetWidth)
    const right = clamp(box.right - pill.right, el.offsetWidth)
    const bottom = clamp(box.bottom - pill.bottom, el.offsetHeight)
    const calm = matchMedia('(prefers-reduced-motion: reduce)').matches
    const timing = calm ? { duration: 140, fill: 'both' } as const : OPEN
    motion.current = [
      el.animate(calm ? [{ opacity: 0 }, { opacity: 1 }] : [
        { clipPath: `inset(${top}px ${right}px ${bottom}px ${left}px round 6px)`, opacity: 0, offset: 0 },
        { opacity: 1, offset: 0.2 },
        // Past the edges, so the shadow is not cut off.
        { clipPath: 'inset(-40px -40px -40px -40px round 52px)', opacity: 1, offset: 1 },
      ], timing),
      veil.current!.animate([{ opacity: 0 }, { opacity: 1 }], timing),
    ]
    el.querySelector('button')!.focus({ preventScroll: true })
    return () => { for (const item of motion.current) item.cancel() }
  }, [from])

  // Runs the same motion backwards from whatever frame is on screen.
  const close = () => {
    const [main] = motion.current
    if (main.playbackRate < 0) return
    for (const item of motion.current) {
      item.playbackRate = -1.5
      item.play()
    }
    main.onfinish = onClosed
  }

  // WebKit does not focus clicked controls, so the key may arrive with nothing focused.
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') close() }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  return <div className="fx-page-layer">
    <div ref={veil} className="fx-veil" onClick={close} />
    <section ref={sheet} className="fx-page" role="dialog" aria-label={`${source.title}, page ${source.page}`} data-testid="source-page">
      <header>
        <button type="button" className="fx-back" onClick={close}><ArrowLeft size={15} strokeWidth={2} aria-hidden />Back</button>
        <Segments label="Page view" testId="page-view" value={view} onChange={setView}
          options={[{ value: 'scan', label: 'Scan' }, { value: 'text', label: 'Text' }]} />
      </header>
      <div className="fx-page-views" data-view={view}>
        <div className="fx-scan" inert={view !== 'scan'} tabIndex={0} role="region" aria-label="Scanned page">
          <div><h3>{source.heading}</h3><Blocks blocks={source.body} /><p className="fx-folio">{source.page}</p></div>
        </div>
        <div className="fx-text" inert={view !== 'text'} tabIndex={0} role="region" aria-label="Recognized text">
          <h3>{source.title}</h3><p className="fx-meta">Page {source.page}, recognized on this Mac</p>
          <Blocks blocks={source.body} />
        </div>
      </div>
    </section>
  </div>
}

export function Research({ findings, live, follow, visible }: {
  findings: Finding[]
  live: string | null
  follow: string | null
  visible: boolean
}) {
  const scroller = useRef<HTMLDivElement>(null)
  const [page, setPage] = useState<{ source: Source; from: HTMLElement } | null>(null)
  useFollow(scroller, follow)
  useEffect(() => { if (!visible) setPage(null) }, [visible])
  return <>
    <div ref={scroller} className="fx-scroll" inert={!!page} data-testid="research-scroll">
      <div className="fx-report">
        {findings.map((finding, index) => <FindingView key={finding.id} finding={finding} live={finding.id === live} first={index === 0}
          onCite={from => finding.topic.report.source && setPage({ source: finding.topic.report.source, from })} />)}
      </div>
    </div>
    {page && <SourcePage {...page} onClosed={() => {
      // The report has to stop being inert before it can take focus back.
      flushSync(() => setPage(null))
      page.from.focus({ preventScroll: true })
    }} />}
  </>
}
