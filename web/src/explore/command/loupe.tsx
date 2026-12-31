import { ArrowLeft, ChevronLeft, ChevronRight, Minus, Plus } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import type { DocId } from './content'
import { IconButton, Segmented, Tex } from './parts'
import type { OpenDoc } from './readout'

interface Page { scan: ReactNode; text: string[]; cited?: number }

const RULES: Page[] = [
  {
    scan: <>
      <h1>Scoring rules</h1>
      <p className="paper-sub">First edition</p>
      <p>Look up the entry in the table and record the score beside it. Scores are rounded to the nearest whole number.</p>
      <table><thead><tr><th>Entry x</th><th>0</th><th>1</th><th>2</th><th>3</th><th>4</th></tr></thead>
        <tbody><tr><th>Score</th><td>−3</td><td>−6</td><td>−5</td><td>0</td><td>9</td></tr></tbody></table>
      <p><mark>Entries that fall between two columns use the revised rule on page 2.</mark></p>
    </>,
    text: [
      'Scoring rules. First edition.',
      'Look up the entry in the table and record the score beside it. Scores are rounded to the nearest whole number.',
      'Entry x: 0, 1, 2, 3, 4. Score: −3, −6, −5, 0, 9.',
      'Entries that fall between two columns use the revised rule on page 2.',
    ],
    cited: 3,
  },
  {
    scan: <>
      <h1>Revised rule</h1>
      <p className="paper-sub">Second edition, replaces the table on page 1</p>
      <p>Each entry reports one measurement, <i>x</i>. Its score is</p>
      <div className="paper-formula"><Tex tex="K(x)=2x^2-5x-3" /></div>
      <p><mark>An entry with <i>K</i>(<i>x</i>) = 0 is a zero entry. Report every zero entry as an exact fraction, not a rounded decimal.</mark></p>
      <p>Worked example. For <i>x</i> = 4 the score is 2 · 16 − 5 · 4 − 3 = 9.</p>
      <p>A negative score is recorded as it is. Do not round measurements before substituting them.</p>
    </>,
    text: [
      'Revised rule. Second edition, replaces the table on page 1.',
      'Each entry reports one measurement, x. Its score is K(x) = 2x² − 5x − 3.',
      'An entry with K(x) = 0 is a zero entry. Report every zero entry as an exact fraction, not a rounded decimal.',
      'Worked example. For x = 4 the score is 2 · 16 − 5 · 4 − 3 = 9.',
      'A negative score is recorded as it is. Do not round measurements before substituting them.',
    ],
    cited: 2,
  },
]

const problem = (number: number, task: string, tex: string, plain: string): Page[] => [{
  scan: <><h1>Problem {number}</h1><p>{task}</p><div className="paper-formula"><Tex tex={tex} /></div><p>Show each step and give exact values.</p></>,
  text: [`Problem ${number}. ${task}`, plain, 'Show each step and give exact values.'],
}]

function pagesOf(doc: DocId): Page[] {
  if (doc === 'rules') return RULES
  if (doc === 'problem') return problem(4, 'Find both roots of the equation.', '2x^2-5x-3=0', '2x² − 5x − 3 = 0')
  if (doc === 'integral') return problem(7, 'Evaluate the integral.', String.raw`\int_0^1 x\,e^x\,dx`, '∫₀¹ x eˣ dx')
  return [{ scan: <img src={doc.src} alt="Pasted screenshot" />, text: [] }]
}

const STOPS = [0.75, 1, 1.25, 1.5, 2, 2.5]

export function Loupe({ open, onClose }: { open: OpenDoc; onClose: () => void }) {
  const pages = pagesOf(open.doc)
  const [page, setPage] = useState(open.page)
  const [view, setView] = useState<'scan' | 'text'>('scan')
  const [stop, setStop] = useState(1)
  const [grabbing, setGrabbing] = useState(false)
  const back = useRef<HTMLButtonElement>(null)
  const viewport = useRef<HTMLDivElement>(null)
  const drag = useRef<{ x: number; y: number; left: number; top: number } | null>(null)
  const center = useRef({ x: 0.5, y: 0 })
  const current = pages[page - 1]
  const zoom = STOPS[stop]

  useEffect(() => {
    const before = document.activeElement as HTMLElement | null
    back.current?.focus({ preventScroll: true })
    return () => before?.isConnected ? before.focus({ preventScroll: true }) : undefined
  }, [])
  // Keep the same spot in the middle of the pane while the page grows or shrinks around it.
  useLayoutEffect(() => {
    const element = viewport.current!
    element.scrollLeft = center.current.x * element.scrollWidth - element.clientWidth / 2
    element.scrollTop = center.current.y * element.scrollHeight - element.clientHeight / 2
  }, [zoom])
  const magnify = (next: number) => {
    const element = viewport.current!
    center.current = {
      x: (element.scrollLeft + element.clientWidth / 2) / element.scrollWidth,
      y: element.scrollTop ? (element.scrollTop + element.clientHeight / 2) / element.scrollHeight : 0,
    }
    setStop(next)
  }
  const turn = (next: number) => {
    setPage(next)
    viewport.current!.scrollTop = 0
  }

  return <section className="loupe" aria-label={open.title} onKeyDown={event => {
    if (event.key === 'Escape') onClose()
    else if ((event.metaKey || event.ctrlKey) && (event.key === '=' || event.key === '+')) magnify(Math.min(stop + 1, STOPS.length - 1))
    else if ((event.metaKey || event.ctrlKey) && event.key === '-') magnify(Math.max(stop - 1, 0))
    else return
    event.preventDefault()
    event.stopPropagation()
  }}>
    <div className="loupe-bar">
      <button ref={back} type="button" className="text-button" onClick={onClose}><ArrowLeft size={14} strokeWidth={1.75} aria-hidden />Back</button>
      <span className="loupe-title" title={open.title}>{open.title}</span>
      {pages.length > 1 && <span className="loupe-pages">
        <IconButton icon={ChevronLeft} label="Previous page" size={14} disabled={page === 1} onClick={() => turn(page - 1)} />
        <span className="tabular">p.{page} / {pages.length}</span>
        <IconButton icon={ChevronRight} label="Next page" size={14} disabled={page === pages.length} onClick={() => turn(page + 1)} />
      </span>}
    </div>
    <div className="loupe-frame">
      <div className="loupe-view" ref={viewport} tabIndex={0} aria-label={`Page ${page}`}
        data-grab={(view === 'scan' && zoom > 1) || undefined} data-grabbing={grabbing || undefined}
        style={{ '--zoom': zoom } as React.CSSProperties}
        onPointerDown={event => {
          if (event.button || event.pointerType === 'touch' || view === 'text' || zoom <= 1) return
          const { scrollLeft: left, scrollTop: top } = event.currentTarget
          event.currentTarget.setPointerCapture(event.pointerId)
          drag.current = { x: event.clientX, y: event.clientY, left, top }
          setGrabbing(true)
        }}
        onPointerMove={event => {
          if (!drag.current) return
          event.currentTarget.scrollLeft = drag.current.left - (event.clientX - drag.current.x)
          event.currentTarget.scrollTop = drag.current.top - (event.clientY - drag.current.y)
        }}
        onLostPointerCapture={() => { drag.current = null; setGrabbing(false) }}>
        {view === 'scan' ? <div className="paper" key={page}>{current.scan}<span className="paper-number">{page}</span></div>
          : <div className="paper-text">{current.text.length
            ? current.text.map((line, index) => <p key={index}>{index === current.cited ? <mark>{line}</mark> : line}</p>)
            : <p>No text was found in this image.</p>}</div>}
      </div>
    </div>
    <div className="loupe-bar loupe-tools">
      <Segmented label="Page view" value={view} onChange={setView} options={[{ value: 'scan', label: 'Scan' }, { value: 'text', label: 'Text' }]} />
      <span className="spacer" />
      <IconButton icon={Minus} label="Zoom out" size={14} disabled={!stop} onClick={() => magnify(stop - 1)} />
      <span className="loupe-zoom tabular">{Math.round(zoom * 100)}%</span>
      <IconButton icon={Plus} label="Zoom in" size={14} disabled={stop === STOPS.length - 1} onClick={() => magnify(stop + 1)} />
    </div>
  </section>
}
