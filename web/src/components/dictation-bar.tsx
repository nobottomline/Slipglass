import { ArrowUp, Square, X } from 'lucide-react'
import { useEffect, useRef, type KeyboardEvent as ReactKeyboardEvent, type MouseEvent, type ReactNode } from 'react'
import type { PaneId } from '../bridge/types'
import { composing } from '../lib/hooks'
import { subscribeAudioLevel } from '../panel/store'
import { Spinner } from './spinner'
import { Button } from './ui/button'
import { Tooltip } from './ui/tooltip'

const BAR_WIDTH = 2
const BAR_GAP = 3
const PITCH = BAR_WIDTH + BAR_GAP
const STEP_MS = 55

function DictationWave({ pane }: { pane: PaneId }) {
  const wrapRef = useRef<HTMLDivElement>(null)
  const canvasRef = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const wrap = wrapRef.current
    const canvas = canvasRef.current
    if (!wrap || !canvas) return
    const ctx = canvas.getContext('2d')
    if (!ctx) return

    let width = 0
    let height = 0
    let dpr = 1
    let bars: number[] = []
    let pendingPeak = 0
    let current = 0
    let lastShift = 0
    let frame = 0
    let idleColor = 'rgba(98, 108, 122, 0.38)'
    let activeColor = 'rgb(20, 24, 31)'

    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)')
    const colorScheme = window.matchMedia('(prefers-color-scheme: dark)')

    const readColors = () => {
      activeColor = getComputedStyle(wrap).color
      idleColor = getComputedStyle(canvas).color
    }

    const syncSize = () => {
      const box = wrap.getBoundingClientRect()
      width = Math.max(0, box.width)
      height = Math.max(0, box.height)
      dpr = Math.max(1, Math.min(3, window.devicePixelRatio || 1))
      canvas.width = Math.round(width * dpr)
      canvas.height = Math.round(height * dpr)
      const count = Math.max(1, Math.floor((width + BAR_GAP) / PITCH))
      if (bars.length !== count) {
        const next = new Array<number>(count).fill(0)
        const copy = Math.min(bars.length, count)
        for (let i = 0; i < copy; i++) next[count - copy + i] = bars[bars.length - copy + i]
        bars = next
      }
    }

    const draw = () => {
      if (!width || !height) return
      ctx.save()
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
      ctx.clearRect(0, 0, width, height)

      const count = bars.length
      const totalWidth = count * BAR_WIDTH + Math.max(0, count - 1) * BAR_GAP
      const startX = Math.max(0, (width - totalWidth) / 2)
      const midY = height / 2
      const maxBar = Math.max(4, height - 10)

      for (let i = 0; i < count; i++) {
        const level = bars[i]
        const x = startX + i * PITCH
        if (level < 0.025) {
          ctx.globalAlpha = 0.42
          ctx.fillStyle = idleColor
          ctx.beginPath()
          ctx.roundRect(x, midY - 1, BAR_WIDTH, 2, 1)
          ctx.fill()
        } else {
          const barHeight = 2 + Math.pow(level, 0.8) * maxBar
          ctx.globalAlpha = 0.48 + 0.44 * level
          ctx.fillStyle = activeColor
          ctx.beginPath()
          ctx.roundRect(x, midY - barHeight / 2, BAR_WIDTH, barHeight, 1)
          ctx.fill()
        }
      }
      ctx.restore()
    }

    const hidden = () => document.documentElement.hasAttribute('data-hidden')

    const stopLoop = () => {
      if (!frame) return
      cancelAnimationFrame(frame)
      frame = 0
    }

    const tick = (now: number) => {
      frame = 0
      if (hidden() || reducedMotion.matches) return
      if (!lastShift) lastShift = now
      if (now - lastShift > STEP_MS * Math.max(1, bars.length)) {
        lastShift = now - STEP_MS
        bars.fill(0)
        current = 0
      }
      let dirty = false
      while (now - lastShift >= STEP_MS) {
        lastShift += STEP_MS
        const next = Math.max(pendingPeak, current * 0.42)
        pendingPeak = 0
        current = next < 0.015 ? 0 : next
        if (bars.length > 0) {
          bars.copyWithin(0, 1)
          bars[bars.length - 1] = current
        }
        dirty = true
      }
      if (dirty) draw()
      frame = requestAnimationFrame(tick)
    }

    const startLoop = () => {
      if (frame || hidden() || reducedMotion.matches) return
      lastShift = 0
      frame = requestAnimationFrame(tick)
    }

    const unsubLevel = subscribeAudioLevel(pane, level => {
      if (level > pendingPeak) pendingPeak = level
      if (reducedMotion.matches && bars.length > 0) {
        const mid = Math.floor(bars.length / 2)
        const spread = Math.min(4, mid, bars.length - 1 - mid)
        bars.fill(0)
        for (let offset = -spread; offset <= spread; offset++) {
          const falloff = 1 - Math.abs(offset) / (spread + 1)
          bars[mid + offset] = level * falloff
        }
        draw()
      }
    })

    const resize = new ResizeObserver(() => {
      syncSize()
      draw()
    })
    resize.observe(wrap)

    const onTheme = () => { readColors(); draw() }
    const onMotion = () => {
      if (reducedMotion.matches) {
        stopLoop()
        bars.fill(0)
        draw()
      } else {
        startLoop()
      }
    }
    const rootObserver = new MutationObserver(() => {
      readColors()
      if (hidden()) stopLoop()
      else { draw(); startLoop() }
    })
    rootObserver.observe(document.documentElement, { attributes: true, attributeFilter: ['class', 'data-hidden'] })
    colorScheme.addEventListener('change', onTheme)
    reducedMotion.addEventListener('change', onMotion)

    readColors()
    syncSize()
    draw()
    startLoop()

    return () => {
      stopLoop()
      unsubLevel()
      resize.disconnect()
      rootObserver.disconnect()
      colorScheme.removeEventListener('change', onTheme)
      reducedMotion.removeEventListener('change', onMotion)
    }
  }, [pane])

  return <div ref={wrapRef} data-testid="dictation-wave" aria-hidden
    className="relative h-8 min-w-0 flex-1 overflow-hidden text-ink [mask-image:linear-gradient(90deg,transparent,black_10px,black_calc(100%-10px),transparent)]">
    <canvas ref={canvasRef} className="block size-full text-faint" />
  </div>
}

export function DictationBar({ pane, phase, provider, canSend, onCancel, onStop, onSend, attachments }: {
  pane: PaneId
  phase: 'recording' | 'transcribing'
  provider: string
  canSend: boolean
  onCancel: () => void
  onStop: () => void
  onSend: () => void
  attachments?: ReactNode
}) {
  const rootRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (phase !== 'recording') return
    const root = rootRef.current
    if (!root || root.closest('[inert]')) return
    const active = document.activeElement
    const paneEl = root.closest('[data-pane]')
    if (!active || active === document.body || (paneEl && paneEl.contains(active))) {
      root.focus({ preventScroll: true })
    }
  }, [phase])

  const onKeyDown = (event: ReactKeyboardEvent<HTMLDivElement>) => {
    if (phase !== 'recording' || !canSend) return
    if (event.defaultPrevented || event.repeat || event.key !== 'Enter' || event.shiftKey ||
      event.metaKey || event.ctrlKey || event.altKey || composing(event.nativeEvent)) return
    if (document.querySelector('[role="menu"]')) return
    if (event.target instanceof Element && event.target.closest('button, a, input, textarea, select, [role="menuitem"], [role="option"]')) return
    event.preventDefault()
    onSend()
  }

  const onMouseDown = (event: MouseEvent<HTMLDivElement>) => {
    if (phase !== 'recording') return
    if (event.target instanceof Element && event.target.closest('button')) return
    rootRef.current?.focus({ preventScroll: true })
  }

  return <div ref={rootRef} tabIndex={phase === 'recording' ? -1 : undefined}
    onKeyDown={onKeyDown} onMouseDown={onMouseDown}
    data-testid="dictation" data-phase={phase} role="group" aria-label="Dictation" className="p-1.5 outline-none">
    {attachments}
    <div className="flex h-8 items-center gap-1.5">
      <Tooltip label="Cancel dictation" keys="Esc" side="top">
        <Button variant="ghost" size="bare" aria-label="Cancel dictation" data-testid="dictation-cancel" onClick={onCancel}
          className="size-8 rounded-full bg-float text-ink shadow-rim hover:bg-hover active:bg-press">
          <X size={15} strokeWidth={2} aria-hidden />
        </Button>
      </Tooltip>
      {phase === 'recording'
        ? <>
            <DictationWave pane={pane} />
            <div className="flex shrink-0 items-center">
              <Tooltip label={`Transcribe to draft · sends audio to ${provider}`} side="top">
                <Button variant="ghost" size="bare" aria-label={`Transcribe to draft · sends audio to ${provider}`} data-testid="dictation-stop" onClick={onStop}
                  className="size-8 rounded-full bg-float text-ink shadow-rim hover:bg-hover active:bg-press">
                  <Square size={10} strokeWidth={0} className="rounded-[1.5px] fill-current" aria-hidden />
                </Button>
              </Tooltip>
              <Tooltip label={`Transcribe and send · sends audio to ${provider}`} keys="↩" side="top">
                <Button variant="primary" size="bare" aria-label={`Transcribe and send · sends audio to ${provider}`} data-testid="dictation-send"
                  disabled={!canSend} onClick={onSend} className="ml-1.5 h-8 min-w-8 rounded-full">
                  <ArrowUp size={17} strokeWidth={2.25} aria-hidden />
                </Button>
              </Tooltip>
            </div>
          </>
        : <>
            <span role="status" className="min-w-0 flex-1 truncate px-1.5 text-sm text-soft">Transcribing…</span>
            <span className="grid size-8 shrink-0 place-items-center rounded-full bg-hover text-accent" aria-hidden>
              <Spinner />
            </span>
          </>}
    </div>
  </div>
}
