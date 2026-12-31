import { ArrowLeft, Minus, Plus } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import type { LectureSource, PageContent } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { PaneHeader } from '../components/pane-header'
import { Spinner } from '../components/spinner'
import { Badge } from '../components/ui/badge'
import { Button } from '../components/ui/button'
import { Tooltip } from '../components/ui/tooltip'
import { openResearchPage } from '../lib/bridge'
import { sourceKey } from '../lib/citations'

export interface Selection {
  source: LectureSource
  index: number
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
    className="block w-full rounded-[3px] bg-white shadow-[0_0_0_1px_var(--color-line),0_2px_8px_-2px_#00000026]" />
}

export function PageViewer({ selection: { source, index }, onBack }: { selection: Selection; onBack: () => void }) {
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

  return <div ref={viewer} tabIndex={-1} data-testid="page-viewer" data-slide="" className="viewer absolute inset-0 z-10 flex animate-slide-in flex-col bg-surface outline-none">
    <PaneHeader className="pl-2">
      <IconButton icon={ArrowLeft} label="Back to Research" onClick={onBack} />
      <h2 className="mr-1.5 ml-1 min-w-0 truncate font-medium" >{source.title}</h2>
      <Badge>p. {source.page}</Badge>
      <span className="min-w-1 flex-1" />
      {scan && <div className="flex items-center" role="group" aria-label="Zoom">
        <IconButton icon={Minus} label="Zoom out" disabled={zoom <= MIN} onClick={() => step(-0.5)} />
        <Tooltip label="Reset zoom">
          <Button variant="ghost" size="sm" className="w-12 px-0 tabular-nums" aria-label={`Zoom ${Math.round(zoom * 100)}%. Reset`}
            onClick={() => setZoom(1)}>{Math.round(zoom * 100)}%</Button>
        </Tooltip>
        <IconButton icon={Plus} label="Zoom in" disabled={zoom >= MAX} onClick={() => step(0.5)} />
      </div>}
    </PaneHeader>
    <div ref={paper} data-testid="page" className="paper min-h-0 flex-1 overflow-auto overscroll-contain bg-chrome p-3">
      {content === undefined && <div className="grid h-full place-items-center"><Spinner size={18} className="text-faint" /></div>}
      {content === null && <p className="grid h-full place-items-center text-soft">This page is no longer available.</p>}
      {content && (scan
        ? <div style={{ width: zoom * 100 + '%' }}><Scan content={content} title={source.title} onFail={fail} /></div>
        : <div className={'mx-auto min-h-full max-w-[68ch] rounded-[3px] bg-surface px-5 py-4 text-lg leading-[1.6] whitespace-pre-wrap ' +
            'cursor-auto shadow-[0_0_0_1px_var(--color-line)] select-text'}>
          {content.text || 'This page is no longer available.'}
        </div>)}
    </div>
  </div>
}
