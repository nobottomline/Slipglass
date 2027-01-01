import { ArrowLeft, Minus, Plus } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties } from 'react'
import type { LectureSource, PageContent } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { Spinner } from '../components/spinner'
import { Button } from '../components/ui/button'
import { Tabs, TabsList, TabsTrigger } from '../components/ui/tabs'
import { Tooltip } from '../components/ui/tooltip'
import { openResearchPage, sendPanel } from '../lib/bridge'
import { sourceKey } from '../lib/citations'
import { cn } from '../lib/cn'
import { useWindowDrag } from '../lib/hooks'

export interface Selection {
  source: LectureSource
  index: number
  // Where the page opens from, as distances to the edges of the pane.
  origin: string
  from: HTMLElement
}

export function selectPage(source: LectureSource, index: number, from: HTMLElement): Selection {
  const pane = from.closest('[data-pane]')!.getBoundingClientRect()
  const mark = from.getBoundingClientRect()
  const origin = [mark.top - pane.top, pane.right - mark.right, pane.bottom - mark.bottom, mark.left - pane.left]
    .map(distance => `${Math.max(0, distance)}px`).join(' ')
  return { source, index, origin, from }
}

const MIN = 1
const MAX = 4
const clamp = (zoom: number) => Math.min(MAX, Math.max(MIN, zoom))

function Scan({ content, title, onFail }: { content: PageContent; title: string; onFail: () => void }) {
  const canvas = useRef<HTMLCanvasElement>(null)
  useEffect(() => {
    let active = true
    const image = new Image()
    image.src = `data:image/${content.image.startsWith('iVBOR') ? 'png' : 'jpeg'};base64,` + content.image
    image.decode().then(() => {
      const el = canvas.current
      if (!active || !el) return
      el.width = image.naturalWidth
      el.height = image.naturalHeight
      el.getContext('2d', { willReadFrequently: true })!.drawImage(image, 0, 0)
    }).catch(() => { if (active) onFail() })
    return () => { active = false }
  }, [content, onFail])
  return <canvas ref={canvas} role="img" aria-label={content.text || title}
    className="block w-full rounded-[4px] bg-white shadow-[0_1px_6px_#28241838]" />
}

const CLOSE = 200

export function PageViewer({ selection: { source, index, origin, from }, closing, under, folder, onBack, onClosed }: {
  selection: Selection
  // Named when documents from several folders can share a title.
  folder?: string | null
  closing: boolean
  // The narrow window keeps its pane switcher above the page.
  under: boolean
  onBack: () => void
  onClosed: () => void
}) {
  const drag = useWindowDrag(sendPanel)
  const [view, setView] = useState<'scan' | 'text'>('scan')
  const [content, setContent] = useState<PageContent | null | undefined>()
  const [failed, setFailed] = useState(false)
  const [zoom, setZoom] = useState(1)
  const paper = useRef<HTMLDivElement>(null)
  const viewer = useRef<HTMLDivElement>(null)
  const applied = useRef(1)
  const key = sourceKey(source)

  useEffect(() => {
    let current = true
    void openResearchPage(index, key).then(page => { if (current) setContent(page) })
    return () => { current = false }
  }, [index, key])
  useEffect(() => { viewer.current?.focus({ preventScroll: true }) }, [])
  useEffect(() => {
    if (!closing) return
    const done = () => {
      if (viewer.current?.contains(document.activeElement)) from.focus({ preventScroll: true })
      onClosed()
    }
    // A hidden window runs no animation to wait for.
    if (document.hidden || matchMedia('(prefers-reduced-motion: reduce)').matches) return done()
    const timer = setTimeout(done, CLOSE)
    return () => clearTimeout(timer)
  }, [closing, from, onClosed])

  // Zoom around the middle of what is on screen, not the page corner.
  useLayoutEffect(() => {
    const el = paper.current!
    const factor = zoom / applied.current
    applied.current = zoom
    if (factor === 1) return
    el.scrollLeft = (el.scrollLeft + el.clientWidth / 2) * factor - el.clientWidth / 2
    el.scrollTop = (el.scrollTop + el.clientHeight / 2) * factor - el.clientHeight / 2
  }, [zoom])
  const scan = !!content?.image && !failed
  useEffect(() => {
    const el = paper.current!
    if (!scan) return
    // Chrome reports a trackpad pinch as a wheel event, WebKit as a gesture.
    let start = 1
    const wheel = (event: WheelEvent) => {
      if (!event.ctrlKey) return
      event.preventDefault()
      setZoom(value => clamp(value * Math.exp(-event.deltaY / 120)))
    }
    const begin = (event: Event) => {
      event.preventDefault()
      start = applied.current
    }
    const change = (event: Event) => {
      event.preventDefault()
      setZoom(clamp(start * (event as Event & { scale: number }).scale))
    }
    el.addEventListener('wheel', wheel, { passive: false })
    el.addEventListener('gesturestart', begin)
    el.addEventListener('gesturechange', change)
    return () => {
      el.removeEventListener('wheel', wheel)
      el.removeEventListener('gesturestart', begin)
      el.removeEventListener('gesturechange', change)
    }
  }, [scan])
  const step = (by: number) => setZoom(value => clamp(Math.round((value + by) * 2) / 2))
  const fail = useRef(() => setFailed(true)).current

  const shown = scan && view === 'scan' ? 'scan' : 'text'
  const layer = 'absolute inset-0 overflow-auto overscroll-contain transition-opacity duration-180 ease-out'

  return <div className="page-layer absolute inset-0 z-10" data-closing={closing || undefined} inert={closing}>
    <div className="page-veil absolute inset-0 rounded-[12px] bg-tray/75" onClick={onBack} />
    <div ref={viewer} tabIndex={-1} role="dialog" aria-label={`${source.title}${folder ? `, ${folder}` : ''}, page ${source.page}`} data-testid="page-viewer"
      style={{ '--from': origin } as CSSProperties}
      className={cn('viewer page-sheet absolute inset-2 flex flex-col rounded-[12px] bg-float shadow-lift-high outline-none', under && 'top-[58px]')}>
      <header data-drag-region onMouseDown={drag} className="shrink-0 px-2 pt-2 pb-2.5 select-none">
        <div className="flex h-7 items-center justify-between gap-2">
          <Button variant="ghost" className="gap-1 pr-3 pl-2 text-ink" aria-label="Back to Research" onClick={onBack}>
            <ArrowLeft size={15} strokeWidth={2} aria-hidden />Back
          </Button>
          {scan && !!content.text && <Tabs value={view} onValueChange={next => setView(next as typeof view)}>
            <TabsList aria-label="Page view" data-testid="page-view" className="w-32" count={2} index={view === 'scan' ? 0 : 1}>
              <TabsTrigger value="scan">Scan</TabsTrigger>
              <TabsTrigger value="text">Text</TabsTrigger>
            </TabsList>
          </Tabs>}
        </div>
        <div className="mt-2 flex items-baseline gap-1.5 px-2">
          <h2 className="min-w-0 truncate font-[620]">{source.title}</h2>
          {folder && <span className="max-w-[40%] min-w-0 shrink-0 truncate text-sm text-faint" data-testid="source-folder">{folder}</span>}
          <span className="shrink-0 text-soft tabular-nums">p. {source.page}</span>
        </div>
      </header>
      <div data-testid="page" className="relative mx-2 mb-2 min-h-0 flex-1 overflow-hidden rounded-[8px] bg-well">
        <div ref={paper} className={cn('paper p-2.5', layer, shown !== 'scan' && 'pointer-events-none opacity-0')} inert={shown !== 'scan'}>
          {scan && <div style={{ width: zoom * 100 + '%' }}><Scan content={content} title={source.title} onFail={fail} /></div>}
        </div>
        <div className={cn(layer, shown !== 'text' && 'pointer-events-none opacity-0')} inert={shown !== 'text'}>
          {content === undefined ? <div className="grid h-full place-items-center"><Spinner size={18} className="text-faint" /></div>
            : content?.text ? <div className="mx-auto max-w-[68ch] cursor-auto px-4 py-3.5 text-lg leading-[1.6] whitespace-pre-wrap select-text">{content.text}</div>
            : <p className="grid h-full place-items-center text-soft">This page is no longer available.</p>}
        </div>
        {shown === 'scan' && <div className="absolute right-2.5 bottom-2.5 flex items-center rounded-full bg-float p-0.5 shadow-lift-high"
          role="group" aria-label="Zoom">
          <IconButton icon={Minus} label="Zoom out" tip="top" className="rounded-full" disabled={zoom <= MIN} onClick={() => step(-0.5)} />
          <Tooltip label="Reset zoom" side="top">
            <Button variant="ghost" size="sm" className="w-12 px-0 tabular-nums" aria-label={`Zoom ${Math.round(zoom * 100)}%. Reset`}
              onClick={() => setZoom(1)}>{Math.round(zoom * 100)}%</Button>
          </Tooltip>
          <IconButton icon={Plus} label="Zoom in" tip="top" className="rounded-full" disabled={zoom >= MAX} onClick={() => step(0.5)} />
        </div>}
      </div>
    </div>
  </div>
}
