import { useCallback, useLayoutEffect, useRef, type ReactNode } from 'react'

// Measured with every render, because a hidden window delivers no observations.
// The observer covers what changes on its own: the window width and the easing height.
function useHeight(report: (el: HTMLElement, height: number) => void) {
  const ref = useRef<HTMLDivElement>(null)
  const last = useRef(-1)
  const measure = useCallback(() => {
    const el = ref.current
    if (!el || el.offsetHeight === last.current) return
    last.current = el.offsetHeight
    report(el, last.current)
  }, [report])
  useLayoutEffect(measure)
  useLayoutEffect(() => {
    const observer = new ResizeObserver(measure)
    observer.observe(ref.current!)
    return () => observer.disconnect()
  }, [measure])
  return ref
}

// The thread runs to the window edge and scrolls clear of whatever floats here.
const publishDock = (el: HTMLElement, height: number) =>
  el.closest<HTMLElement>('[data-pane]')!.style.setProperty('--dock', `${height}px`)
const fitCapsule = (el: HTMLElement, height: number) => { el.parentElement!.style.height = `${height}px` }

export function Dock({ children }: { children: ReactNode }) {
  return <div ref={useHeight(publishDock)} className="dock">{children}</div>
}

// One shell for the composer and the recorder. Its height eases when either
// changes, so the composer turns into the recorder in place.
export function Capsule({ children }: { children: ReactNode }) {
  return <div className="capsule" data-testid="capsule"><div ref={useHeight(fitCapsule)}>{children}</div></div>
}
