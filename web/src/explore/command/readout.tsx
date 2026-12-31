import { AudioLines, Check, ChevronRight, Copy, FileText, Pencil, RotateCcw } from 'lucide-react'
import { useLayoutEffect, useRef, useState } from 'react'
import { versionText, type DocId, type Trace, type Turn } from './content'
import { Thumb } from './launcher'
import { IconButton, Rich, Tex } from './parts'
import { Scope } from './scope'
import { useApp, useCopied, type Pane } from './state'

export interface OpenDoc { doc: DocId; title: string; page: number }

function CopyButton({ text, label }: { text: string; label: string }) {
  const { note } = useApp()
  const [copied, copy] = useCopied(note)
  return <IconButton icon={copied ? Check : Copy} label={copied ? 'Copied' : label} size={13} onClick={() => copy(text)} />
}

function Query({ pane, turn, onOpen }: { pane: Pane; turn: Turn; onOpen: (doc: OpenDoc) => void }) {
  const { session, root } = useApp()
  const [editing, setEditing] = useState<string | null>(null)
  const save = () => {
    const text = editing!.trim()
    setEditing(null)
    if (text && text !== turn.text) session.revise(pane, turn, text)
  }
  return <div className="query">
    {turn.image && <button type="button" className="pill" title="Open screenshot"
      onClick={() => onOpen({ doc: turn.image!.doc, title: turn.image!.label, page: 1 })}><Thumb />{turn.image.label}</button>}
    {turn.audio && <span className="pill"><AudioLines size={12} strokeWidth={2} aria-hidden /><span className="tabular">{turn.audio}</span></span>}
    {editing === null ? <h3>{turn.text || 'Solve this'}</h3>
      : <input autoFocus value={editing} aria-label="Edit question" onChange={event => setEditing(event.target.value)}
        onKeyDown={event => {
          if (event.nativeEvent.isComposing || (event.key !== 'Enter' && event.key !== 'Escape')) return
          event.preventDefault()
          // The field is about to unmount. Keep the keyboard inside the window.
          root?.focus({ preventScroll: true })
          if (event.key === 'Enter') save()
          else setEditing(null)
        }} />}
    <span className="query-actions">
      <CopyButton text={turn.text} label="Copy question" />
      <IconButton icon={Pencil} label="Edit question" size={13} disabled={session.busy(pane)}
        onClick={() => setEditing(turn.text)} />
    </span>
  </div>
}

function TraceRow({ trace }: { trace: Trace[] }) {
  const [open, setOpen] = useState(false)
  const total = trace.reduce((sum, step) => sum + step.seconds, 0)
  return <div className="trace">
    <button type="button" aria-expanded={open} onClick={() => setOpen(!open)}>
      <ChevronRight size={12} strokeWidth={2} aria-hidden />{trace.length} steps · {total.toFixed(1)}s
    </button>
    {open && <ol>{trace.map(step => <li key={step.text}><span>{step.text}</span><span>{step.seconds.toFixed(1)}s</span></li>)}</ol>}
  </div>
}

function Result({ pane, turn, onOpen }: { pane: Pane; turn: Turn; onOpen: (doc: OpenDoc) => void }) {
  const { session, root } = useApp()
  const version = turn.versions[turn.selected]
  if (turn.state === 'working') return <div className="result" aria-busy="true">
    <div className="final final-working"><span className="placeholder" /></div>
    <div className="ledger ledger-working" aria-hidden>{[0, 1].map(row => <div key={row}><span className="placeholder" /><span className="placeholder" /></div>)}</div>
  </div>
  if (turn.state === 'stopped') return <div className="result">
    <div className="final final-stopped"><span>Stopped before an answer arrived.</span>
      <button type="button" className="text-button" onClick={() => { root?.focus({ preventScroll: true }); session.revise(pane, turn, turn.text) }}>
        <RotateCcw size={13} strokeWidth={1.9} aria-hidden />Retry
      </button>
    </div>
  </div>
  return <div className="result">
    <div className="final">
      <div className="final-value"><Tex tex={version.final} /></div>
      {turn.versions.length > 1 && <div className="versions" role="group" aria-label="Answer version">
        {turn.versions.map((_, index) => <button key={index} type="button" aria-pressed={index === turn.selected}
          onClick={() => session.select(pane, turn.id, index)}>v{index + 1}</button>)}
      </div>}
      <CopyButton text={versionText(version)} label="Copy answer" />
    </div>
    {version.trace && <TraceRow trace={version.trace} />}
    {version.steps && <dl className="ledger">{version.steps.map(step => <div key={step.label}>
      <dt>{step.label}</dt><dd><Tex tex={step.tex} /></dd>
    </div>)}</dl>}
    {version.note && <p className="note"><Rich text={version.note} /></p>}
    {version.citation && <button type="button" className="citation"
      onClick={() => onOpen({ doc: 'rules', title: 'Scoring rules.pdf', page: version.citation!.page })}>
      <b>[1]</b><FileText size={13} strokeWidth={1.75} aria-hidden />
      <span className="citation-name">Scoring rules.pdf</span><span>· p.{version.citation.page}</span>
    </button>}
    {version.plot && <Scope />}
  </div>
}

export function Thread({ pane, onOpen }: { pane: Pane; onOpen: (doc: OpenDoc) => void }) {
  const { session, config } = useApp()
  const turns = session.threads[pane]
  const scroller = useRef<HTMLDivElement>(null)
  const count = useRef(turns.length)
  const last = turns.at(-1)
  // A new question moves to the top of the pane. Its answer then fills in below without moving it.
  useLayoutEffect(() => {
    const added = turns.length > count.current
    count.current = turns.length
    const element = scroller.current!
    const article = element.querySelector<HTMLElement>('article:last-of-type')
    if (added && article) element.scrollTop = article.offsetTop - 12
  }, [turns.length])
  return <div className="thread" ref={scroller}>
    {turns.map(turn => <article key={turn.id} data-live={(turn === last && turn.id >= 10) || undefined}>
      <Query pane={pane} turn={turn} onOpen={onOpen} />
      <Result pane={pane} turn={turn} onOpen={onOpen} />
    </article>)}
    {!turns.length && <div className="blank">
      <p>{pane === 'quick' ? 'Ask below, or press ⌘K for actions.'
        : config.folder ? `Ask a question to search the ${config.folder} folder. Answers link to the page they came from.`
          : 'Choose a course folder in Settings to search your files.'}</p>
    </div>}
  </div>
}
