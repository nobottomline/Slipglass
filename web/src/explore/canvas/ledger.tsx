import * as Collapsible from '@radix-ui/react-collapsible'
import { ArrowLeft, ChevronDown } from 'lucide-react'
import { useEffect, useRef, useState, type RefObject } from 'react'
import { renderPlot } from '../../lib/plot'
import { PLOT, SOURCE, STEPS, type Note } from './content'
import { Segments } from './controls'
import { Rich, Tex } from './math'
import { useFollow, type MarkLink } from './sheet'
import { ScanPage, TextPage } from './shots'

export function Ledger({ notes, marks, focus }: {
  notes: Note[]
  marks: MarkLink
  /** The note a mark on the sheet asked for. `turn` changes on every request. */
  focus: { mark: string; turn: number } | null
}) {
  const pane = useRef<HTMLDivElement>(null)
  const opener = useRef<HTMLElement | null>(null)
  const back = useRef<HTMLButtonElement>(null)
  const [page, setPage] = useState(false)
  const latest = notes.at(-1)
  const release = useFollow(pane, `${latest?.id}:${latest?.working}`, !!latest?.working)

  useEffect(() => {
    if (!focus) return
    setPage(false)
    const note = pane.current?.querySelector<HTMLElement>(`[data-note="${focus.mark}"]`)
    if (note) pane.current!.scrollTo({ top: note.offsetTop - 2, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' })
  }, [focus])

  const open = () => {
    opener.current = document.activeElement as HTMLElement
    setPage(true)
    requestAnimationFrame(() => back.current?.focus({ preventScroll: true }))
  }
  const close = () => {
    setPage(false)
    requestAnimationFrame(() => opener.current?.focus({ preventScroll: true }))
  }
  const cite = (label: string) => <button type="button" className="cv-cite" onClick={open}
    aria-label={`Open source ${label}: ${SOURCE.title}, page ${SOURCE.page}`}>{label}</button>

  return <aside className="cv-ledger" aria-label="Verification ledger">
    <div ref={pane} className="cv-pane" inert={page} onWheel={release} tabIndex={-1}>
      {notes.map(note => <article key={note.id} className="cv-note" data-note={note.mark} data-latest={note === latest || undefined}
        data-active={marks.active === note.mark || undefined} aria-busy={note.working}
        onPointerEnter={() => marks.onHover(note.mark)} onPointerLeave={() => marks.onHover(null)}>
        <span className="cv-note-mark" aria-hidden>({note.mark})</span>
        <div className="cv-body">
          {note.question && <p className="cv-note-question">{note.question}</p>}
          {note.working
            ? <div className="cv-lead" data-state="pending"><span className="cv-status" role="status">Checking</span></div>
            : <>
              <h3>{note.title}</h3>
              <p><Rich body={note.body} cite={cite} /></p>
              <dl className="cv-rows">
                {note.rows.map((row, i) => <div key={i}><dt><Tex tex={row.left} /></dt><dd><Tex tex={row.right} /></dd></div>)}
              </dl>
              {note.plot && <Plot />}
            </>}
        </div>
      </article>)}
      <Collapsible.Root className="cv-steps">
        <Collapsible.Trigger className="cv-steps-trigger">
          <span>How this was checked</span><span className="cv-steps-count">{STEPS.length} steps</span>
          <ChevronDown size={14} strokeWidth={1.7} aria-hidden className="cv-turn" />
        </Collapsible.Trigger>
        <Collapsible.Content className="cv-steps-content">
          <ol>{STEPS.map(step => <li key={step.text}>{step.text}{step.code && <code>{step.code}</code>}</li>)}</ol>
        </Collapsible.Content>
      </Collapsible.Root>
      <button type="button" className="cv-source" onClick={open}>
        <span className="cv-cite" aria-hidden>1</span><span>{SOURCE.title}</span><span>p. {SOURCE.page}</span>
      </button>
    </div>
    <SourcePage open={page} back={back} onBack={close} />
  </aside>
}

function Plot() {
  const host = useRef<HTMLDivElement>(null)
  useEffect(() => { host.current?.replaceChildren(renderPlot(PLOT)) }, [])
  return <div ref={host} className="cv-plot" />
}

function SourcePage({ open, back, onBack }: { open: boolean; back: RefObject<HTMLButtonElement | null>; onBack: () => void }) {
  const [view, setView] = useState<'scan' | 'text'>('scan')
  return <section className="cv-source-page" data-open={open || undefined} inert={!open} aria-label={`${SOURCE.title}, page ${SOURCE.page}`}
    onKeyDown={event => { if (event.key === 'Escape') { event.stopPropagation(); onBack() } }}>
    <header>
      <button ref={back} type="button" className="cv-quiet" onClick={onBack}><ArrowLeft size={14} strokeWidth={1.7} aria-hidden />Back</button>
      <p><span>{SOURCE.title}</span><span>p. {SOURCE.page}</span></p>
      <Segments label="Page view" value={view} onChange={setView} options={[{ value: 'scan', label: 'Scan' }, { value: 'text', label: 'Text' }]} />
    </header>
    <div className="cv-source-body">{view === 'scan' ? <ScanPage /> : <TextPage />}</div>
  </section>
}
