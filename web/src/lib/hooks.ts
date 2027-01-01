import { useCallback, useEffect, useLayoutEffect, useRef, useState, type MouseEvent, type RefObject } from 'react'

const INTERACTIVE = 'button, input, textarea, a, select, [role="button"], [role="combobox"], [role="tab"], ' +
  '[role="menuitem"], [data-no-drag]'

// The windows are borderless, so headers stand in for a title bar.
export function useWindowDrag(send: (command: { type: 'windowDrag' }) => unknown) {
  return useCallback((event: MouseEvent<HTMLElement>) => {
    if (event.button !== 0 || event.ctrlKey) return
    if ((event.target as Element).closest(INTERACTIVE)) return
    // Keeps focus in the field that had it and prevents a text selection.
    event.preventDefault()
    send({ type: 'windowDrag' })
  }, [send])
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
  useLayoutEffect(() => {
    const el = ref.current!
    const measure = () => setWidth(el.clientWidth)
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(el)
    return () => observer.disconnect()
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
