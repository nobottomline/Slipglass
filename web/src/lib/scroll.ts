import { useLayoutEffect, useRef, type RefObject } from 'react'
import type { PaneId } from '../bridge/types'

interface Snapshot {
  offset: number
  follow: boolean
  anchorTop: number | undefined
}

const FOLD = 300

// Reading position is measured before new content lands and put back afterwards,
// in the same task, so no frame ever shows the thread in between.
class ThreadScroll {
  pinned = true
  private held: { turn: HTMLElement; top: number; since: number } | null = null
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

  // Runs when the window, the composer's room or the text changes size. It is called
  // between layout and paint, so a correction here is never seen as a jump.
  onResize = () => {
    if (this.held) this.settle()
    else if (this.pinned) this.toEnd()
  }

  // Cards above fold while the picked one opens. Keep it under the pointer, and
  // move it up only as far as it takes to show all of it.
  hold(index: number, update: () => void) {
    const turn = this.el.querySelector<HTMLElement>(`[data-turn="${index}"]`)
    if (!turn) return update()
    const top = turn.getBoundingClientRect().top - this.el.getBoundingClientRect().top
    const held = this.held = { turn, top, since: performance.now() }
    update()
    this.settle()
    // One card can open by exactly what another gives up. The thread keeps its size
    // then and the observer stays silent, so this follows the frames instead.
    const follow = () => {
      if (this.held !== held) return
      this.settle()
      if (performance.now() - held.since > FOLD + 60) this.release()
      else requestAnimationFrame(follow)
    }
    requestAnimationFrame(follow)
  }

  private settle() {
    const { turn, top, since } = this.held!
    const still = document.hidden || matchMedia('(prefers-reduced-motion: reduce)').matches
    const progress = still ? 1 : Math.min(1, (performance.now() - since) / (FOLD - 30))
    const eased = 1 - (1 - progress) ** 3
    // The room kept clear of the floating bar and the dock.
    const room = getComputedStyle(this.el.firstElementChild!)
    const dock = parseFloat(room.paddingBottom)
    const target = Math.max(parseFloat(room.paddingTop), Math.min(top, this.el.clientHeight - dock - turn.offsetHeight))
    const wanted = top + (target - top) * eased
    this.el.scrollTop += turn.getBoundingClientRect().top - this.el.getBoundingClientRect().top - wanted
    this.pinned = this.atBottom()
  }

  release = () => {
    this.held = null
    this.pinned = this.atBottom()
  }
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
    observer.observe(el.firstElementChild!)
    for (const type of ['wheel', 'pointerdown', 'keydown']) el.addEventListener(type, thread.release, { passive: true })
    return () => {
      observer.disconnect()
      el.removeEventListener('scroll', thread.onScroll)
      for (const type of ['wheel', 'pointerdown', 'keydown']) el.removeEventListener(type, thread.release)
      if (threads.get(pane) === thread) threads.delete(pane)
    }
  }, [pane])
  return ref
}

export function holdingTurn(pane: PaneId, index: number, update: () => void) {
  const thread = threads.get(pane)
  if (thread) thread.hold(index, update)
  else update()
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
