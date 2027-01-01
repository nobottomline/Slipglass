import { useCallback, useEffect, useLayoutEffect, useRef, useState, type MouseEvent, type RefObject } from 'react'
import { flushSync } from 'react-dom'
import type { DragRect } from '../bridge/types'

const INTERACTIVE = 'button, input, textarea, a, select, [role="button"], [role="combobox"], [role="tab"], ' +
  '[role="menuitem"], [role="separator"], [data-no-drag]'
const DRAG = '[data-drag-region]'

// A press that moves the window rather than using what is in it.
export const isDragPress = (target: EventTarget) =>
  !!(target as Element).closest(DRAG) && !(target as Element).closest(INTERACTIVE)

// One on its way out no longer counts.
const overlayOpen = () =>
  !!document.querySelector(':is([role="menu"], [role="listbox"], [role="alertdialog"]):not([data-state="closed"])')
// Radix closes a menu on pointerdown, before mousedown asks about it.
let dismissing = false

// The windows are borderless, so headers stand in for a title bar. Swift drags by
// the regions below. This covers presses made before it knows them, and the preview.
export function useWindowDrag(send: (command: { type: 'windowDrag' }) => unknown) {
  return useCallback((event: MouseEvent<HTMLElement>) => {
    if (event.button !== 0 || event.ctrlKey) return
    if (dismissing || !isDragPress(event.target)) return
    // Keeps focus in the field that had it and prevents a text selection.
    event.preventDefault()
    send({ type: 'windowDrag' })
  }, [send])
}

const overlaps = (a: DOMRect, b: DOMRect) => a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom

// An answer scrolls under the floating bar. Its links and buttons must not punch
// holes in the region, so outside the bar only what lies on top counts.
function onTop(el: Element, box: DOMRect, region: DOMRect) {
  const x = (Math.max(box.left, region.left) + Math.min(box.right, region.right)) / 2
  const y = (Math.max(box.top, region.top) + Math.min(box.bottom, region.bottom)) / 2
  const hit = document.elementFromPoint(x, y)
  return !!hit && el.contains(hit)
}

function measureDrag(root: HTMLElement) {
  const bars = [...root.querySelectorAll(DRAG)].filter(el => !el.closest('[inert]'))
    .map(el => ({ el: el as Element | null, box: el.getBoundingClientRect() }))
  // The tray above two sheets belongs to neither bar.
  if (root.dataset.split === 'side') bars.push({ el: null, box: new DOMRect(0, 0, window.innerWidth, 10) })
  const shown = bars.filter(({ box }) => box.width > 0 && box.height > 0)
  const regions = shown.map(({ box }): DragRect => {
    const x = Math.round(box.left)
    const y = Math.round(box.top)
    return { x, y, width: Math.round(box.right) - x, height: Math.round(box.bottom) - y }
  })
  const excluded = [...root.querySelectorAll(INTERACTIVE)].flatMap((el): DragRect[] => {
    const box = el.getBoundingClientRect()
    if (!box.width || !box.height) return []
    if (!shown.some(bar => overlaps(box, bar.box) && (bar.el?.contains(el) || onTop(el, box, bar.box)))) return []
    const x = Math.floor(box.left) - 1
    const y = Math.floor(box.top) - 1
    return [{ x, y, width: Math.ceil(box.right) + 1 - x, height: Math.ceil(box.bottom) + 1 - y }]
  })
  return { regions, excluded, overlayOpen: overlayOpen() }
}

type DragRegions = { type: 'setDragRegions' } & ReturnType<typeof measureDrag>

// While a splitter or the window edge moves, the regions follow at this pace.
const PACE = 80

// Tells Swift where a press moves the window, so the drag starts with the press
// itself instead of waiting for a busy page to answer.
export function useDragRegions(send: (command: DragRegions) => unknown, root: RefObject<HTMLElement | null>) {
  useEffect(() => {
    let frame = 0
    let timer = 0
    let sentAt = -PACE
    let sent = ''
    const schedule = () => { frame ||= requestAnimationFrame(update) }
    const sizes = new ResizeObserver(schedule)
    const observed = new Set<Element>()
    const observe = () => {
      for (const el of observed) if (!el.isConnected) {
        sizes.unobserve(el)
        observed.delete(el)
      }
      for (const el of [root.current!, ...root.current!.querySelectorAll(DRAG)]) if (!observed.has(el)) {
        observed.add(el)
        sizes.observe(el)
      }
    }
    function update() {
      frame = 0
      if (!root.current) return
      clearTimeout(timer)
      const wait = sentAt + PACE - performance.now()
      if (wait > 0) {
        timer = window.setTimeout(schedule, wait)
        return
      }
      observe()
      const next = measureDrag(root.current)
      const key = JSON.stringify(next)
      if (key === sent) return
      sent = key
      sentAt = performance.now()
      send({ type: 'setDragRegions', ...next })
    }
    // Streamed text never moves a bar.
    const changes = new MutationObserver(records => {
      if (records.some(({ target }) => !(target instanceof Element ? target : target.parentElement)?.closest('.answer'))) schedule()
    })
    changes.observe(document.body, {
      subtree: true, childList: true, characterData: true, attributes: true,
      attributeFilter: ['class', 'style', 'hidden', 'inert', 'role', 'data-state', 'data-split', 'data-transition', 'data-flip'],
    })
    // A pane that glides in is measured again once it rests.
    window.addEventListener('transitionend', schedule)
    window.addEventListener('resize', schedule)
    document.addEventListener('visibilitychange', schedule)
    schedule()
    return () => {
      cancelAnimationFrame(frame)
      clearTimeout(timer)
      sizes.disconnect()
      changes.disconnect()
      window.removeEventListener('transitionend', schedule)
      window.removeEventListener('resize', schedule)
      document.removeEventListener('visibilitychange', schedule)
    }
  }, [send, root])
}

export function useCopied(): [boolean, () => void] {
  const [copied, setCopied] = useState(0)
  useEffect(() => {
    if (!copied) return
    const timer = setTimeout(() => setCopied(0), 1400)
    return () => clearTimeout(timer)
  }, [copied])
  return [copied > 0, useCallback(() => setCopied(n => n + 1), [])]
}

interface Draft {
  value: string
  change: (text: string) => void
  submit: (send: (text: string) => Promise<boolean>) => Promise<void>
}

// Swift owns the draft. Typing goes out as it happens and comes back only when
// `revision` moves, so an echo can never overwrite newer keystrokes.
export function useDraft(
  draft: string, revision: number, push: (text: string) => void, field: RefObject<HTMLTextAreaElement | null>,
): Draft {
  const [value, setValue] = useState(draft)
  const current = useRef(draft)
  const seen = useRef(revision)
  const sent = useRef<string | null>(null)
  const submitting = useRef(false)
  const place = useRef(false)

  const apply = (text: string) => {
    current.current = text
    setValue(text)
  }
  useLayoutEffect(() => {
    if (seen.current === revision) return
    seen.current = revision
    const typed = current.current
    const handed = sent.current
    sent.current = null
    if (!draft && handed !== null && typed !== handed && typed.startsWith(handed)) {
      const rest = typed.slice(handed.length)
      apply(rest)
      push(rest)
      return
    }
    if (typed === draft) return
    place.current = !!draft
    apply(draft)
  }, [revision, draft, push])
  useLayoutEffect(() => {
    const el = field.current
    if (!place.current || !el) return
    place.current = false
    el.focus({ preventScroll: true })
    el.setSelectionRange(el.value.length, el.value.length)
    el.scrollTop = el.scrollHeight
  }, [value, field])

  return {
    value,
    change(text) {
      apply(text)
      push(text)
    },
    async submit(send) {
      if (submitting.current) return
      submitting.current = true
      const text = current.current
      sent.current = text
      try {
        const accepted = await send(text)
        if (!accepted) sent.current = null
        else if (current.current === text) apply('')
      } finally { submitting.current = false }
    },
  }
}

// A text field over state that comes back late. Swift publishes the new state before
// it answers a command, so while an answer is due the state may be an older keystroke.
export function useSyncedText(value: string, commit: (text: string) => Promise<unknown>): [string, (text: string) => void] {
  const [text, setText] = useState(value)
  const inFlight = useRef(0)
  const latest = useRef(value)
  const held = useRef(false)
  useLayoutEffect(() => {
    if (latest.current === value) return
    latest.current = value
    if (inFlight.current) held.current = true
    else setText(value)
  }, [value])
  return [text, next => {
    setText(next)
    inFlight.current++
    void commit(next).finally(() => {
      inFlight.current--
      if (inFlight.current || !held.current) return
      // Normally this is the text on screen. It differs when Swift changed the field meanwhile.
      held.current = false
      setText(latest.current)
    })
  }]
}

export function useWidth<T extends HTMLElement>(): [RefObject<T | null>, number] {
  const ref = useRef<T>(null)
  const [width, setWidth] = useState(() => window.innerWidth)
  // Swift may resize the window and push a state in one go. Reading the width with
  // each render keeps the two in the same frame.
  useLayoutEffect(() => setWidth(ref.current!.clientWidth))
  useLayoutEffect(() => {
    const el = ref.current!
    const measure = () => setWidth(el.clientWidth)
    // A resize event comes ahead of the observers in its frame, so the layout for the
    // new width is in place before anything inside is measured or painted.
    let pending = 0
    const resized = () => {
      try { flushSync(measure) } catch { measure() }
      clearTimeout(pending)
      pending = window.setTimeout(measure, 0)
    }
    const observer = new ResizeObserver(measure)
    observer.observe(el)
    window.addEventListener('resize', resized)
    document.addEventListener('visibilitychange', measure)
    return () => {
      clearTimeout(pending)
      observer.disconnect()
      window.removeEventListener('resize', resized)
      document.removeEventListener('visibilitychange', measure)
    }
  }, [])
  return [ref, width]
}

// WebKit ends a composition before the Return that confirmed it, which leaves
// isComposing false on that key. The legacy key code still tells them apart.
export const composing = (event: KeyboardEvent) => event.isComposing || event.keyCode === 229

export function prepareWindow() {
  // Popovers opened from the keyboard appear without motion.
  const root = document.documentElement
  const mark = (input: string) => () => { root.dataset.input = input }
  window.addEventListener('keydown', mark('keyboard'), true)
  window.addEventListener('pointerdown', mark('pointer'), true)
  window.addEventListener('pointerdown', () => { dismissing = overlayOpen() }, true)
  // WebKit pauses CSS transitions while a window is hidden or occluded, leaving
  // controls stuck on stale colors until a display frame ticks.
  const syncVisibility = () => {
    if (document.hidden) root.dataset.hidden = ''
    else delete root.dataset.hidden
  }
  syncVisibility()
  document.addEventListener('visibilitychange', syncVisibility)
  // Appearance changes snap so buttons do not lag 150ms behind the window surface.
  let snapTimer = 0
  const snapTheme = () => {
    root.dataset.snap = ''
    void root.offsetWidth
    clearTimeout(snapTimer)
    snapTimer = window.setTimeout(() => { delete root.dataset.snap }, 60)
  }
  window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', snapTheme)
  // The WebKit menu offers Reload. Keep it for text only.
  window.addEventListener('contextmenu', event => {
    const target = event.target as Element
    if (target.closest('input, textarea, a') || window.getSelection()?.toString()) return
    event.preventDefault()
  })
}
