import { Minus, Plus } from 'lucide-react'
import { useEffect, useId, useLayoutEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react'
import { IconButton } from './parts'

interface View { x: number; y: number; zoom: number }
interface Mark { x: number; name: string }

const HOME: View = { x: 1.25, y: 1.5, zoom: 1 }
const SPAN = { x: 7.5, y: 19 }
const PAD = { left: 34, right: 10, top: 10, bottom: 22 }
const MARKS: Mark[] = [{ x: -0.5, name: 'root' }, { x: 3, name: 'root' }, { x: 1.25, name: 'minimum' }]
const f = (x: number) => 2 * x * x - 5 * x - 3

const clamp = (value: number, low: number, high: number) => Math.min(high, Math.max(low, value))
const text = (value: number, digits: number) => (Math.abs(value) < 0.5 * 10 ** -digits ? 0 : value).toFixed(digits).replace('-', '−')

function ticks(low: number, high: number, count: number) {
  const raw = (high - low) / count
  const unit = 10 ** Math.floor(Math.log10(raw))
  const step = unit * [1, 2, 5, 10].find(factor => factor * unit >= raw)!
  const digits = Math.max(0, -Math.floor(Math.log10(step) + 1e-9))
  const values: number[] = []
  for (let i = Math.ceil(low / step - 1e-9); i * step <= high + 1e-9; i++) values.push(i * step)
  return { values, step, digits }
}

export function Scope() {
  const box = useRef<HTMLDivElement>(null)
  const surface = useRef<SVGSVGElement>(null)
  const clip = 'scope' + useId().replace(/\W/g, '')
  const [width, setWidth] = useState(380)
  const [view, setView] = useState(HOME)
  const [probe, setProbe] = useState<number | null>(null)
  const drag = useRef<{ px: number; py: number; view: View; moved: boolean } | null>(null)

  useLayoutEffect(() => {
    const measure = () => { if (box.current?.clientWidth) setWidth(box.current.clientWidth) }
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(box.current!)
    return () => observer.disconnect()
  }, [])

  const height = Math.round(clamp(width * 0.54, 190, 280))
  const plotWidth = width - PAD.left - PAD.right
  const plotHeight = height - PAD.top - PAD.bottom
  const spanX = SPAN.x / view.zoom
  const spanY = SPAN.y / view.zoom
  const x0 = view.x - spanX / 2
  const y0 = view.y - spanY / 2
  const X = (x: number) => PAD.left + (x - x0) / spanX * plotWidth
  const Y = (y: number) => PAD.top + plotHeight - (y - y0) / spanY * plotHeight
  const inside = (x: number, y: number) => x >= x0 && x <= x0 + spanX && y >= y0 && y <= y0 + spanY

  const zoom = (factor: number) => setView(current => ({ ...current, zoom: clamp(current.zoom * factor, 0.25, 16) }))
  const reset = () => { setView(HOME); setProbe(null) }

  // Pinch and ⌘-scroll zoom. A plain scroll still belongs to the thread.
  useEffect(() => {
    const element = surface.current!
    const onWheel = (event: WheelEvent) => {
      if (!event.ctrlKey && !event.metaKey) return
      event.preventDefault()
      zoom(Math.exp(-event.deltaY / 160))
    }
    element.addEventListener('wheel', onWheel, { passive: false })
    return () => element.removeEventListener('wheel', onWheel)
  }, [])

  // The window may be scaled to fit the page, so convert to SVG units.
  const position = (event: PointerEvent) => {
    const rect = surface.current!.getBoundingClientRect()
    return { px: (event.clientX - rect.left) * width / rect.width, py: (event.clientY - rect.top) * height / rect.height }
  }
  const snap = (x: number) => MARKS.find(mark => Math.abs(X(mark.x) - X(x)) < 6)?.x ?? x
  const move = (event: PointerEvent) => {
    const at = position(event)
    const from = drag.current
    if (from) {
      if (!from.moved && Math.hypot(at.px - from.px, at.py - from.py) < 3) return
      from.moved = true
      setProbe(null)
      setView({
        ...from.view,
        x: from.view.x - (at.px - from.px) / plotWidth * spanX,
        y: from.view.y + (at.py - from.py) / plotHeight * spanY,
      })
      return
    }
    const x = x0 + (at.px - PAD.left) / plotWidth * spanX
    setProbe(x >= x0 && x <= x0 + spanX ? snap(x) : null)
  }
  const onKey = (event: KeyboardEvent) => {
    if (event.metaKey || event.ctrlKey || event.altKey) return
    if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
      const step = spanX / (event.shiftKey ? 15 : 75) * (event.key === 'ArrowLeft' ? -1 : 1)
      setProbe(clamp((probe ?? view.x) + step, x0, x0 + spanX))
    } else if (event.key === '+' || event.key === '=') zoom(1.5)
    else if (event.key === '-') zoom(1 / 1.5)
    else if (event.key === '0') reset()
    else return
    event.preventDefault()
  }

  const gridX = ticks(x0, x0 + spanX, clamp(Math.floor(plotWidth / 48), 4, 10))
  const gridY = ticks(y0, y0 + spanY, 5)
  let curve = ''
  for (let px = 0; px <= plotWidth; px += 2) curve += `${px ? 'L' : 'M'}${(PAD.left + px).toFixed(1)} ${Y(f(x0 + px / plotWidth * spanX)).toFixed(1)}`

  // Axes stay on screen, pinned to the edge when zero is out of view.
  const axisX = clamp(X(0), PAD.left, width - PAD.right)
  const axisY = clamp(Y(0), PAD.top, height - PAD.bottom)
  let minor = ''
  for (let x = Math.ceil(x0 / (gridX.step / 5)) * (gridX.step / 5); x <= x0 + spanX; x += gridX.step / 5) minor += `M${X(x).toFixed(1)} ${axisY - 2}v4`
  for (let y = Math.ceil(y0 / (gridY.step / 5)) * (gridY.step / 5); y <= y0 + spanY; y += gridY.step / 5) minor += `M${axisX - 2} ${Y(y).toFixed(1)}h4`

  const value = probe === null ? null : f(probe)
  const digits = view.zoom > 4 ? 3 : 2
  const mark = MARKS.find(item => item.x === probe)
  const visible = probe !== null && value !== null && inside(probe, value)
  const home = view.x === HOME.x && view.y === HOME.y && view.zoom === HOME.zoom

  return <figure className="scope" ref={box}>
    <svg ref={surface} width={width} height={height} viewBox={`0 0 ${width} ${height}`} role="application" tabIndex={0}
      aria-label="Graph of K(x) = 2x² − 5x − 3. Roots at −0.5 and 3, minimum at 1.25. Arrow keys move the probe, plus and minus zoom."
      onKeyDown={onKey} onPointerMove={move}
      onPointerLeave={() => { if (!drag.current) setProbe(null) }}
      onPointerDown={event => {
        if (event.button) return
        event.currentTarget.setPointerCapture(event.pointerId)
        drag.current = { ...position(event), view, moved: false }
      }}
      onPointerUp={() => { drag.current = null }} onPointerCancel={() => { drag.current = null }}>
      <clipPath id={clip}><rect x={PAD.left} y={PAD.top} width={plotWidth} height={plotHeight} /></clipPath>
      <path className="scope-grid" d={gridX.values.map(x => `M${X(x).toFixed(1)} ${PAD.top}v${plotHeight}`).join('')
        + gridY.values.map(y => `M${PAD.left} ${Y(y).toFixed(1)}h${plotWidth}`).join('')} />
      <path className="scope-axis" d={`M${PAD.left} ${axisY}h${plotWidth}M${axisX} ${PAD.top}v${plotHeight}`} />
      <g clipPath={`url(#${clip})`}>
        <path className="scope-minor" d={minor} />
        <path className="scope-curve" d={curve} />
        {MARKS.map(item => <circle key={item.x} className="scope-mark" cx={X(item.x)} cy={Y(f(item.x))} r="3.5" />)}
      </g>
      {gridX.values.map(x => <text key={x} x={X(x)} y={height - 7} textAnchor="middle">{text(x, gridX.digits)}</text>)}
      {gridY.values.map(y => <text key={y} x={PAD.left - 7} y={Y(y) + 3.5} textAnchor="end">{text(y, gridY.digits)}</text>)}
      {visible && <g className="scope-probe">
        <path d={`M${X(probe)} ${PAD.top}V${height - PAD.bottom}M${PAD.left} ${Y(value)}H${width - PAD.right}`} />
        <circle cx={X(probe)} cy={Y(value)} r="4" />
        <rect x={clamp(X(probe) - 21, 0, width - 42)} y={height - 19} width="42" height="16" rx="2" />
        <text x={clamp(X(probe), 21, width - 21)} y={height - 7} textAnchor="middle">{text(probe, digits)}</text>
        <rect x="0" y={Y(value) - 8} width={PAD.left} height="16" rx="2" />
        <text x={PAD.left / 2} y={Y(value) + 4} textAnchor="middle">{text(value, Math.abs(value) >= 10 ? 1 : 2)}</text>
      </g>}
    </svg>
    <figcaption>
      <span className="scope-readout">{visible
        ? <><span>x {text(probe, 3)}</span><span>K {text(value, 3)}</span>{mark && <b>{mark.name}</b>}</>
        : <span className="scope-key">K(x) = 2x² − 5x − 3</span>}</span>
      <IconButton icon={Minus} label="Zoom out" size={14} disabled={view.zoom <= 0.25} onClick={() => zoom(1 / 1.5)} />
      <IconButton icon={Plus} label="Zoom in" size={14} disabled={view.zoom >= 16} onClick={() => zoom(1.5)} />
      <button type="button" className="text-button" disabled={home} onClick={reset}>Reset</button>
    </figcaption>
  </figure>
}
