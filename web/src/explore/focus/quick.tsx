import { AudioLines, BookOpenCheck, Check, ChevronLeft, ChevronRight, Copy, RotateCcw } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react'
import { plain, type Card } from './content'
import { Blocks, Inline } from './math'
import { Fold, IconButton, Keys, ShotView, TileArt, Viewfinder, type Aim } from './parts'

export function useCopy(): [boolean, (text: string) => void] {
  const [count, setCount] = useState(0)
  useEffect(() => {
    if (!count) return
    const timer = setTimeout(() => setCount(0), 1400)
    return () => clearTimeout(timer)
  }, [count])
  return [count > 0, text => {
    const done = () => setCount(value => value + 1)
    if (navigator.clipboard?.writeText) {
      void navigator.clipboard.writeText(text).then(done, () => {})
      return
    }
    // Fallback for plain HTTP over the local network where navigator.clipboard is unavailable.
    const area = document.createElement('textarea')
    area.value = text
    area.style.cssText = 'position:fixed;opacity:0;pointer-events:none'
    document.body.append(area)
    area.select()
    try { if (document.execCommand('copy')) done() } finally { area.remove() }
  }]
}

// Follows an arriving answer until its question reaches the top bar or the reader scrolls.
export function useFollow(scroller: RefObject<HTMLElement | null>, target: string | null) {
  useLayoutEffect(() => {
    const el = scroller.current
    if (!el || !target) return
    let on = true
    const place = () => {
      const item = on && el.querySelector<HTMLElement>(`[data-item="${target}"]`)
      if (item) el.scrollTop = Math.min(item.offsetTop - 52, el.scrollHeight - el.clientHeight)
    }
    const stop = () => { on = false }
    const observer = new ResizeObserver(place)
    observer.observe(el.firstElementChild!)
    place()
    for (const type of ['wheel', 'pointerdown', 'keydown']) el.addEventListener(type, stop, { passive: true })
    return () => {
      observer.disconnect()
      for (const type of ['wheel', 'pointerdown', 'keydown']) el.removeEventListener(type, stop)
    }
  }, [scroller, target])
}

interface CardActions {
  onFocus: (id: string) => void
  onRetry: (id: string) => void
  onVersion: (id: string, index: number) => void
  onVerify: (id: string) => void
}

function AnswerCard({ card, open, live, verified, actions }: {
  card: Card
  open: boolean
  live: boolean
  verified: boolean
  actions: CardActions
}) {
  const [zoomed, setZoomed] = useState(false)
  const [copied, copy] = useCopy()
  const answer = card.answers[card.selected]
  const waiting = live && answer.shown === 0
  const stopped = !live && answer.shown < answer.blocks.length
  const shot = card.shots[0]
  const title = <>
    <span className="fx-question">{card.question}</span>
    {card.heard && <span className="fx-heard"><AudioLines size={13} strokeWidth={1.75} aria-hidden />Call audio, {card.heard}</span>}
  </>

  return <article className="fx-card" data-open={open || undefined} data-item={card.id} data-testid="card" aria-busy={live}>
    <header>
      {shot && <button type="button" className="fx-thumbnail" aria-expanded={open && zoomed}
        aria-label={zoomed && open ? 'Shrink screenshot' : 'Enlarge screenshot'}
        onClick={() => { if (!open) actions.onFocus(card.id); setZoomed(open ? !zoomed : true) }}>
        <ShotView shot={shot} />{card.shots.length > 1 && <span>{card.shots.length}</span>}
      </button>}
      {open ? <h2>{title}</h2> : <button type="button" className="fx-rest" onClick={() => actions.onFocus(card.id)}>
        <span className="fx-question">{card.question}</span>
        <span className="fx-result">{stopped ? 'Stopped' : <Inline text={card.topic.result} />}</span>
      </button>}
    </header>
    <Fold open={open}>
      <Fold open={zoomed}>
        <div className="fx-shots">{card.shots.map(item => <ShotView key={item.id} shot={item} />)}</div>
      </Fold>
      <div className="fx-answer">
        {waiting && <p className="fx-waiting">Reading the question</p>}
        <Blocks key={card.selected} blocks={answer.blocks.slice(0, answer.shown)} />
        {stopped && <p className="fx-stopped">Stopped. Retry to get the full answer.</p>}
      </div>
      <footer>
        <IconButton icon={copied ? Check : Copy} label={copied ? 'Copied' : 'Copy answer'} disabled={waiting}
          onClick={() => copy(plain(answer.blocks.slice(0, answer.shown)))} />
        <IconButton icon={RotateCcw} label="Retry" disabled={live} onClick={() => actions.onRetry(card.id)} />
        {card.answers.length > 1 && <div className="fx-versions" role="group" aria-label="Answer version">
          <button type="button" aria-label="Previous version" disabled={live || card.selected === 0}
            onClick={() => actions.onVersion(card.id, card.selected - 1)}><ChevronLeft size={14} strokeWidth={2} aria-hidden /></button>
          <span data-testid="version">{card.selected + 1} / {card.answers.length}</span>
          <button type="button" aria-label="Next version" disabled={live || card.selected === card.answers.length - 1}
            onClick={() => actions.onVersion(card.id, card.selected + 1)}><ChevronRight size={14} strokeWidth={2} aria-hidden /></button>
        </div>}
        <button type="button" className="fx-verify" data-testid="verify" disabled={live} onClick={() => actions.onVerify(card.id)}>
          <BookOpenCheck size={15} strokeWidth={1.75} aria-hidden /><em>{verified ? 'In Research' : <>Verify<span> in Research</span></>}</em>
        </button>
      </footer>
    </Fold>
  </article>
}

export function Stream({ cards, focused, live, subject, follow, ...actions }: CardActions & {
  cards: Card[]
  focused: string
  live: string | null
  // The card Research is checking, while it is open.
  subject: string | null
  follow: string | null
}) {
  const scroller = useRef<HTMLDivElement>(null)
  useFollow(scroller, follow)

  // Cards above fold at the same moment. Hold the picked one where the pointer is.
  const pick = (id: string) => {
    const el = scroller.current!
    const item = el.querySelector<HTMLElement>(`[data-item="${id}"]`)!
    const from = item.offsetTop - el.scrollTop
    const until = performance.now() + 340
    const hold = () => {
      el.scrollTop = item.offsetTop - Math.max(from, 52)
      if (performance.now() < until) requestAnimationFrame(hold)
    }
    actions.onFocus(id)
    requestAnimationFrame(hold)
  }
  return <div ref={scroller} className="fx-scroll" data-testid="quick-scroll">
    <div className="fx-stream">
      {cards.map(card => <AnswerCard key={card.id} card={card} open={card.id === focused} live={card.id === live}
        verified={card.id === subject} actions={{ ...actions, onFocus: pick }} />)}
    </div>
  </div>
}

const TILES = [
  { id: 'window', title: 'Capture window', slot: 'ask' },
  { id: 'image', title: 'Paste image', slot: null },
  { id: 'audio', title: 'Call audio', slot: 'call' },
] as const

export function Empty({ keys, listening, onAction }: {
  keys: { ask: string; call: string }
  // Replaces the headline and the tiles while the capsule records.
  listening: string | null
  onAction: (action: 'window' | 'image' | 'audio') => void
}) {
  const [aim, setAim] = useState<Aim>('rest')
  return <div className="fx-scroll fx-empty">
    <div>
      <Viewfinder aim={listening ? 'audio' : aim} />
      <h1>{listening ?? 'Ask about what’s on screen'}</h1>
      {!listening && <div className="fx-tiles" onPointerLeave={() => setAim('rest')}>
        {TILES.map(tile => <button key={tile.id} type="button" className="fx-tile" data-testid={`tile-${tile.id}`}
          onPointerEnter={() => setAim(tile.id)} onFocus={() => setAim(tile.id)} onBlur={() => setAim('rest')}
          onClick={() => { setAim('rest'); onAction(tile.id) }}>
          <TileArt kind={tile.id} />
          <span>{tile.title}</span>
          <Keys value={tile.slot ? keys[tile.slot] : '⌘V'} />
        </button>)}
      </div>}
    </div>
  </div>
}
