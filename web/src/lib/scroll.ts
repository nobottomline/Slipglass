import { useLayoutEffect, useRef, type RefObject } from 'react'
import type { PaneId } from '../bridge/types'

interface Snapshot {
  offset: number
  follow: boolean
  anchorTop: number | undefined
}

// Reading position is measured before new content lands and put back afterwards,
// in the same task, so no frame ever shows the thread in between.
class ThreadScroll {
  pinned = true
  constructor(readonly el: HTMLElement) {}

  private atBottom() {
    // A small upward scroll is intentional. Only allow for fractional WebKit pixels.
    return this.el.scrollHeight - this.el.clientHeight - this.el.scrollTop <= 1
  }

  // An empty state reads from the top.
  toEnd() { this.el.scrollTop = this.el.querySelector('[data-turn]') ? this.el.scrollHeight : 0 }

  private anchorTop(index: number) {
    if (index < 0) return undefined
    return this.el.querySelector(`[data-turn="${index}"]`)?.getBoundingClientRect().top
  }

  capture(anchor = -1): Snapshot {
    return { offset: this.el.scrollTop, follow: this.atBottom(), anchorTop: this.anchorTop(anchor) }
  }

  restore(before: Snapshot, fresh: boolean, anchor = -1) {
    const top = this.anchorTop(anchor)
    if (before.anchorTop !== undefined && top !== undefined) this.el.scrollTop += top - before.anchorTop
    else if (fresh || before.follow) this.toEnd()
    else if (this.el.scrollTop !== before.offset) this.el.scrollTop = before.offset
    this.pinned = this.atBottom()
  }

  onScroll = () => { this.pinned = this.atBottom() }

  // A growing composer or a resized window shortens the viewport, not the text.
  onResize = () => { if (this.pinned) this.toEnd() }
}

const threads = new Map<PaneId, ThreadScroll>()

export function useThreadScroll(pane: PaneId): RefObject<HTMLDivElement | null> {
  const ref = useRef<HTMLDivElement>(null)
  useLayoutEffect(() => {
    const el = ref.current!
    const thread = new ThreadScroll(el)
    threads.set(pane, thread)
    thread.toEnd()
    el.addEventListener('scroll', thread.onScroll, { passive: true })
    const observer = new ResizeObserver(thread.onResize)
    observer.observe(el)
    return () => {
      observer.disconnect()
      el.removeEventListener('scroll', thread.onScroll)
      if (threads.get(pane) === thread) threads.delete(pane)
    }
  }, [pane])
  return ref
}

interface Change {
  fresh: boolean
  anchor?: number
}

export function keepingScroll(
  update: () => void,
  panes: Partial<Record<PaneId, Change>>,
) {
  const saved = (Object.entries(panes) as [PaneId, Change | undefined][]).flatMap(([pane, options]) => {
    const thread = threads.get(pane)
    return thread && options ? [{ options, thread, before: thread.capture(options.anchor) }] : []
  })
  update()
  for (const { options, thread, before } of saved) thread.restore(before, options.fresh, options.anchor)
}
