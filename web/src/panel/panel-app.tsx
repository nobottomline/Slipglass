import { Ellipsis, Minus, SlidersHorizontal, SquarePen, X } from 'lucide-react'
import { useCallback, useEffect, useState, type CSSProperties, type KeyboardEvent as KeyPress, type PointerEvent, type RefObject, type SyntheticEvent } from 'react'
import type { PaneId, PanelState } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { SlipglassMark } from '../components/slipglass-mark'
import { PaneBar } from '../components/pane-bar'
import { Spinner } from '../components/spinner'
import { Button } from '../components/ui/button'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger,
} from '../components/ui/dropdown-menu'
import { Tabs, TabsList, TabsTrigger } from '../components/ui/tabs'
import { Tooltip, TooltipProvider } from '../components/ui/tooltip'
import { sendPanel } from '../lib/bridge'
import { composing, isDragPress, useDragRegions, useWidth } from '../lib/hooks'
import { useStore } from '../lib/store'
import { ModelFacts } from './model-menu'
import type { Selection } from './page-viewer'
import { QuickPane } from './quick-pane'
import { ResearchPane, researchBusy } from './research-pane'
import { panelStore } from './store'

const SPLIT = 674
const MIN_PANE = 310
// Each pane stops this far from the line between them.
const HALF_GAP = 4

// Below the split width both panes share the window behind one switcher.
function SwitcherHeader({ state, front, pinnedPane, onSwitch }: {
  state: PanelState
  front: PaneId
  pinnedPane: PaneId | null
  onSwitch: (pane: PaneId) => void
}) {
  const { quick, research } = state
  // Off while the recorder connects or transcribes: the microphone is not live then.
  const capturing = pinnedPane === 'quick' ? !!quick.audio?.recording : !!research?.mic?.ready
  const working = { quick: quick.busy, research: !!research && researchBusy(research) }
  return <PaneBar className="swap">
    <SlipglassMark className="mr-2 shrink-0 text-accent" />
    <Tabs value={front} onValueChange={value => { if (!pinnedPane) onSwitch(value as PaneId) }} activationMode="manual">
      <TabsList aria-label="Pane" className="w-[184px]" count={2} index={front === 'quick' ? 0 : 1}>
        {(['quick', 'research'] as const).map(pane => {
          const blocked = !!pinnedPane && pane !== pinnedPane
          // aria-disabled rather than disabled, which would also silence the tooltip.
          return <Tooltip key={pane} label={!blocked ? '' : quick.collecting ? 'Send or cancel the pages first' : 'Finish or cancel recording first'}>
            <span className="grid min-w-0">
              <TabsTrigger value={pane} data-testid={`tab-${pane}`} aria-disabled={blocked || undefined} className="px-1">
                {pane === 'quick' ? 'Quick' : 'Research'}
                {pane === pinnedPane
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
      <Tooltip label={quick.availableUpdateVersion ? `More · Update v${quick.availableUpdateVersion} available` : 'More'}>
        <DropdownMenuTrigger asChild>
          <Button variant="ghost" size="icon"
            aria-label={quick.availableUpdateVersion ? `More · Update v${quick.availableUpdateVersion} available` : 'More'}
            className={quick.availableUpdateVersion ? 'relative' : undefined}>
            <Ellipsis size={16} strokeWidth={1.75} aria-hidden />
            {quick.availableUpdateVersion && <span aria-hidden data-testid="update-dot"
              className="pointer-events-none absolute top-[5px] right-[5px] size-[6px] rounded-full bg-accent ring-[1.5px] ring-[var(--surface)]" />}
          </Button>
        </DropdownMenuTrigger>
      </Tooltip>
      <DropdownMenuContent align="end">
        <ModelFacts quick={quick} />
        <DropdownMenuSeparator />
        <DropdownMenuItem disabled={quick.busy || quick.collecting} onSelect={() => sendPanel({ type: 'newChat' })}>
          <SquarePen size={15} strokeWidth={1.75} aria-hidden />New Chat
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={() => sendPanel({ type: 'openSettings' })}>
          <SlidersHorizontal size={15} strokeWidth={1.75} aria-hidden />Settings…
          {quick.availableUpdateVersion && <span className="ml-auto pl-3 text-xs font-[540] text-accent-ink tabular-nums">
            v{quick.availableUpdateVersion}
          </span>}
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={() => sendPanel({ type: 'closeResearch' })}>
          <X size={15} strokeWidth={1.75} aria-hidden />Close Research
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
    <IconButton icon={Minus} label="Hide Slipglass" onClick={() => sendPanel({ type: 'hidePanel' })} />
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

type Mode = 'solo' | 'side' | 'stack'

function Panel({ state, researchKey }: { state: PanelState; researchKey: number }) {
  const { layout, quick } = state
  const closing = layout.researchTransition === 'closing'
  // Swift may drop the conversation as soon as it closes. The pane still has to leave.
  const [kept, setKept] = useState(state.research)
  if (state.research && state.research !== kept) setKept(state.research)
  const research = closing ? state.research ?? kept : layout.researchOpen ? state.research : null

  const [root, width] = useWidth<HTMLDivElement>()
  useDragRegions(sendPanel, root)
  // State and a viewport resize arrive independently. While the page is compact,
  // Quick owns it, even when it is wide enough to fit two panes or Research is leaving.
  const compact = layout.compactWidth
  const pending = !!research && compact != null && width <= compact
  const split = !!research && !pending && width >= SPLIT
  const mode: Mode = !research || pending ? 'solo' : split ? 'side' : 'stack'
  const [share, setShare] = useState(0.5)
  // In split mode the gap replaces half the solo padding on Quick's inner edge.
  // A closing transition preserves any splitter adjustment made by the reader.
  const anchored = split && !closing && compact != null ? clampShare((compact - HALF_GAP) / width, width) : null
  if (anchored !== null && anchored !== share) setShare(anchored)
  const held = anchored ?? clampShare(share, width)

  const [front, setFront] = useEcho<PaneId>(research && !layout.quickInFront ? 'research' : 'quick')
  // The pane the user last touched. Swift routes a pasted image there, and side by side it is the raised one.
  const [active, setActive] = useEcho<PaneId>(layout.activePane)
  // Keep the active recording or collection controls reachable in compact windows.
  const pinnedPane: PaneId | null = quick.collecting || quick.audio?.active ? 'quick' : !closing && research?.mic?.active ? 'research' : null
  if (pinnedPane && front !== pinnedPane) setFront(pinnedPane)
  const shown: PaneId = closing || mode === 'solo' ? 'quick' : front
  const away = (pane: PaneId) => shown !== pane && (mode !== 'side' || closing)

  // While Research leaves it keeps its looks, and Quick already has those it will have alone.
  const lead = split ? pinnedPane ?? active : undefined
  const [raised, setRaised] = useState(lead)
  if (!closing && raised !== lead) setRaised(lead)
  const sheet = !closing ? lead : split && raised === 'research' ? 'research' : undefined

  const [view, setView] = useState<Page | null>(null)
  const page = research && view?.key === researchKey ? view : null
  const closePage = useCallback(() => setView(now => now && { ...now, closing: true }), [])
  const dropPage = useCallback(() => setView(null), [])

  const touch = (pane: PaneId) => (event: SyntheticEvent) => {
    // Focusing Quick on pointer-down would raise its sheet and recolor the
    // tiles until the click closes Research. The toggle owns that change.
    if ((event.target as Element).closest('[data-research-toggle]')) return
    // Grabbing a header moves the window. It does not pick a pane.
    if (active === pane || isDragPress(event.target)) return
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
        if (pinnedPane) {
          return void sendPanel({ type: pinnedPane === 'quick' ? 'quick.cancel' : 'research.micCancel' })
        }
        if (page && !page.closing) return closePage()
        const inResearch = research && !closing && (split ? active === 'research' : shown === 'research')
        if (!inResearch) return void sendPanel({ type: 'quick.cancel' })
        void sendPanel({
          type: researchBusy(research) ? 'research.stop' : 'closeResearch',
        })
        return
      }
      // Typing anywhere in the panel lands in the composer.
      if (event.key.length !== 1 || event.key === ' ' || event.metaKey || event.ctrlKey || document.activeElement !== document.body) return
      const pane = split && !closing ? active : shown
      document.querySelector<HTMLTextAreaElement>(`[data-pane="${pane}"] textarea`)?.focus()
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  })

  const transition = layout.researchTransition
  return <div ref={root} className="panes relative h-full overflow-hidden" data-split={mode === 'solo' ? undefined : mode}
    data-front={sheet} data-flip={layout.researchOnLeft || undefined}
    data-transition={transition === 'idle' ? undefined : transition}
    // Whole pixels, so text lands exactly where it was. A percentage follows a live resize
    // by itself. A fixed length holds Quick while the page takes its wide or compact size.
    style={{ '--share': anchored !== null ? `${Math.round(held * width)}px` : `round(${held * 100}%, 1px)` } as CSSProperties}>
    <section data-pane="quick" aria-label="Quick" inert={away('quick')} className="pane"
      // Without this the page would lay Quick out at its new width first, and a shorter
      // text loses its reading position.
      style={pending ? { width, [layout.researchOnLeft ? 'left' : 'right']: 'auto' } : undefined}
      onPointerDownCapture={touch('quick')} onFocusCapture={touch('quick')}>
      <div className="plane" />
      <QuickPane quick={quick} researchOpen={!!research} header={mode !== 'stack'} />
    </section>
    {split && <Splitter root={root} width={width} share={held} flip={layout.researchOnLeft} onShare={setShare} />}
    {research && <section key={researchKey} data-pane="research" aria-label="Research" inert={away('research')}
      data-pending={pending || undefined} className="pane" onPointerDownCapture={touch('research')} onFocusCapture={touch('research')}>
      <div className="plane" />
      <ResearchPane research={research} split={mode !== 'stack'} viewer={page?.selection ?? null} closing={!!page?.closing}
        onBack={closePage} onClosed={dropPage}
        onView={selection => { if (!research.mic?.active) setView({ key: researchKey, selection, closing: false }) }} />
    </section>}
    {mode === 'stack' && <SwitcherHeader state={state} front={shown} pinnedPane={pinnedPane} onSwitch={next => {
      setFront(next)
      setActive(next)
      void sendPanel({ type: 'setActivePane', pane: next })
    }} />}
  </div>
}
