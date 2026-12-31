import { Ellipsis, Minus, SlidersHorizontal, SquarePen, X } from 'lucide-react'
import { useCallback, useEffect, useState, type CSSProperties, type KeyboardEvent as KeyPress, type PointerEvent, type RefObject } from 'react'
import type { PaneId, PanelState } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { LumaMark } from '../components/luma-mark'
import { PaneBar } from '../components/pane-bar'
import { Spinner } from '../components/spinner'
import { Button } from '../components/ui/button'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger,
} from '../components/ui/dropdown-menu'
import { Tabs, TabsList, TabsTrigger } from '../components/ui/tabs'
import { Tooltip, TooltipProvider } from '../components/ui/tooltip'
import { sendPanel } from '../lib/bridge'
import { composing, useWidth } from '../lib/hooks'
import { useStore } from '../lib/store'
import { ModelFacts } from './model-menu'
import type { Selection } from './page-viewer'
import { QuickPane } from './quick-pane'
import { ResearchPane, researchBusy } from './research-pane'
import { panelStore } from './store'

const SPLIT = 674
const MIN_PANE = 310

// Below the split width both panes share the window behind one switcher.
function SwitcherHeader({ state, front, recordingPane, onSwitch }: {
  state: PanelState
  front: PaneId
  recordingPane: PaneId | null
  onSwitch: (pane: PaneId) => void
}) {
  const { quick, research } = state
  // Off while the recorder connects or transcribes: the microphone is not live then.
  const capturing = recordingPane === 'quick' ? !!quick.audio?.recording : !!research?.mic?.ready
  const working = { quick: quick.busy, research: !!research && researchBusy(research) }
  return <PaneBar>
    <LumaMark className="mr-2 shrink-0 text-accent" />
    <Tabs value={front} onValueChange={value => { if (!recordingPane) onSwitch(value as PaneId) }} activationMode="manual">
      <TabsList aria-label="Pane" className="w-[184px]" count={2} index={front === 'quick' ? 0 : 1}>
        {(['quick', 'research'] as const).map(pane => {
          const blocked = !!recordingPane && pane !== recordingPane
          // aria-disabled rather than disabled, which would also silence the tooltip.
          return <Tooltip key={pane} label={blocked ? 'Finish or cancel recording first' : ''}>
            <span className="grid min-w-0">
              <TabsTrigger value={pane} data-testid={`tab-${pane}`} aria-disabled={blocked || undefined} className="px-1">
                {pane === 'quick' ? 'Quick' : 'Research'}
                {pane === recordingPane
                  ? capturing && <span role="img" aria-label="Recording" data-testid="live-dot"
                    className="size-[7px] animate-live rounded-full bg-live" />
                  : working[pane] && pane !== front && <Spinner size={12} className="text-accent" />}
              </TabsTrigger>
            </span>
          </Tooltip>
        })}
      </TabsList>
    </Tabs>
    <span className="min-w-1 flex-1" />
    <DropdownMenu>
      <Tooltip label="More">
        <DropdownMenuTrigger asChild>
          <Button variant="ghost" size="icon" aria-label="More"><Ellipsis size={16} strokeWidth={1.75} aria-hidden /></Button>
        </DropdownMenuTrigger>
      </Tooltip>
      <DropdownMenuContent align="end">
        <ModelFacts quick={quick} />
        <DropdownMenuSeparator />
        <DropdownMenuItem disabled={quick.busy} onSelect={() => sendPanel({ type: 'newChat' })}>
          <SquarePen size={15} strokeWidth={1.75} aria-hidden />New Chat
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={() => sendPanel({ type: 'openSettings' })}>
          <SlidersHorizontal size={15} strokeWidth={1.75} aria-hidden />Settings…
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={() => sendPanel({ type: 'closeResearch' })}>
          <X size={15} strokeWidth={1.75} aria-hidden />Close Research
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
    <IconButton icon={Minus} label="Hide LumaKey" onClick={() => sendPanel({ type: 'hidePanel' })} />
  </PaneBar>
}

export function PanelApp() {
  const view = useStore(panelStore)
  return <TooltipProvider>{view && <Panel key="panel" state={view.state} researchKey={view.researchKey} />}</TooltipProvider>
}

// Follow the click at once. Swift confirms with the next state or overrides it.
function useEcho<T>(wanted: T): [T, (next: T) => void] {
  const [value, setValue] = useState(wanted)
  const [confirmed, setConfirmed] = useState(wanted)
  if (confirmed !== wanted) {
    setConfirmed(wanted)
    setValue(wanted)
  }
  return [value, setValue]
}

function Splitter({ root, width, share, flip, onShare }: {
  root: RefObject<HTMLElement | null>
  width: number
  // Quick's part of the window, whichever side it is on.
  share: number
  flip: boolean
  onShare: (share: number) => void
}) {
  const set = (next: number) => onShare(clampShare(next, width))
  const drag = (event: PointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return
    const handle = event.currentTarget
    const box = handle.getBoundingClientRect()
    const grab = event.clientX - (box.left + box.width / 2)
    handle.setPointerCapture(event.pointerId)
    const move = (next: globalThis.PointerEvent) => {
      const at = (next.clientX - grab - root.current!.getBoundingClientRect().left) / width
      set(flip ? 1 - at : at)
    }
    const stop = () => {
      handle.removeEventListener('pointermove', move)
      handle.removeEventListener('lostpointercapture', stop)
    }
    handle.addEventListener('pointermove', move)
    handle.addEventListener('lostpointercapture', stop)
  }
  const keys = (event: KeyPress) => {
    const step = { ArrowLeft: -0.02, ArrowRight: 0.02 }[event.key]
    if (!step) return
    event.preventDefault()
    set(share + (flip ? -step : step))
  }
  return <div className="splitter" role="separator" aria-orientation="vertical" aria-label="Resize panes" tabIndex={0} data-testid="splitter"
    aria-valuenow={Math.round(share * 100)} aria-valuemin={Math.ceil(MIN_PANE / width * 100)} aria-valuemax={Math.floor(100 - MIN_PANE / width * 100)}
    onPointerDown={drag} onDoubleClick={() => onShare(0.5)} onKeyDown={keys} />
}

const clampShare = (share: number, width: number) => Math.min(1 - MIN_PANE / width, Math.max(MIN_PANE / width, share))

interface Page {
  key: number
  selection: Selection
  closing: boolean
}

function Panel({ state, researchKey }: { state: PanelState; researchKey: number }) {
  const { layout, quick } = state
  const research = layout.researchOpen ? state.research : null
  const [root, width] = useWidth<HTMLDivElement>()
  const split = !!research && width >= SPLIT
  const [share, setShare] = useState(0.5)

  const [front, setFront] = useEcho<PaneId>(research && !layout.quickInFront ? 'research' : 'quick')
  // The pane the user last touched. Swift routes a pasted image there, and side by side it is the raised one.
  const [active, setActive] = useEcho<PaneId>(layout.activePane)
  // The pane that records holds the only Cancel button, so nothing may cover it.
  // It also stays in front afterwards, where the transcript lands.
  const recordingPane: PaneId | null = quick.audio?.active ? 'quick' : research?.mic?.active ? 'research' : null
  if (recordingPane && front !== recordingPane) setFront(recordingPane)
  const visible = (pane: PaneId) => split || (research ? front : 'quick') === pane

  const [view, setView] = useState<Page | null>(null)
  const page = research && view?.key === researchKey ? view : null
  const closePage = useCallback(() => setView(now => now && { ...now, closing: true }), [])
  const dropPage = useCallback(() => setView(null), [])

  const touch = (pane: PaneId) => () => {
    if (active === pane) return
    setActive(pane)
    void sendPanel({ type: 'focusPane', pane })
  }

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (composing(event)) return
      if (event.key === 'Escape') {
        // An open menu closes first. A tooltip must not swallow the key, so this
        // runs before Radix sees it.
        if (document.querySelector('[role="menu"]')) return
        event.preventDefault()
        if (recordingPane) {
          return void sendPanel({ type: recordingPane === 'quick' ? 'quick.cancel' : 'research.micCancel' })
        }
        if (page && !page.closing) return closePage()
        const inResearch = research && (split ? active === 'research' : front === 'research')
        if (!inResearch) return void sendPanel({ type: 'quick.cancel' })
        void sendPanel({
          type: researchBusy(research) ? 'research.stop' : 'closeResearch',
        })
        return
      }
      // Typing anywhere in the panel lands in the composer.
      if (event.key.length !== 1 || event.key === ' ' || event.metaKey || event.ctrlKey || document.activeElement !== document.body) return
      const pane = split ? active : research ? front : 'quick'
      document.querySelector<HTMLTextAreaElement>(`[data-pane="${pane}"] textarea`)?.focus()
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  })

  const held = clampShare(share, width)
  return <div ref={root} className="relative h-full overflow-hidden" data-split={research ? split ? 'side' : 'stack' : undefined}
    data-front={split ? recordingPane ?? active : undefined} data-flip={split && layout.researchOnLeft || undefined}
    style={{ '--share': `${held * 100}%` } as CSSProperties}>
    <section data-pane="quick" aria-label="Quick" inert={!visible('quick')} className="pane"
      onPointerDownCapture={touch('quick')} onFocusCapture={touch('quick')}>
      <div className="plane" />
      <QuickPane quick={quick} researchOpen={!!research} split={split} />
    </section>
    {split && <Splitter root={root} width={width} share={held} flip={layout.researchOnLeft} onShare={setShare} />}
    {research && <section key={researchKey} data-pane="research" aria-label="Research" inert={!visible('research')}
      className="pane" onPointerDownCapture={touch('research')} onFocusCapture={touch('research')}>
      <div className="plane" />
      <ResearchPane research={research} split={split} viewer={page?.selection ?? null} closing={!!page?.closing}
        onBack={closePage} onClosed={dropPage}
        onView={selection => { if (!research.mic?.active) setView({ key: researchKey, selection, closing: false }) }} />
    </section>}
    {research && !split && <SwitcherHeader state={state} front={front} recordingPane={recordingPane} onSwitch={next => {
      setFront(next)
      setActive(next)
      void sendPanel({ type: 'setActivePane', pane: next })
    }} />}
  </div>
}
