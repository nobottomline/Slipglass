import { Ellipsis, Minus, SlidersHorizontal, SquarePen, X } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import type { PaneId, PanelState } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { LumaMark } from '../components/luma-mark'
import { PaneHeader } from '../components/pane-header'
import { Spinner } from '../components/spinner'
import { Button } from '../components/ui/button'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger,
} from '../components/ui/dropdown-menu'
import { Tabs, TabsList, TabsTrigger } from '../components/ui/tabs'
import { Tooltip, TooltipProvider } from '../components/ui/tooltip'
import { sendPanel } from '../lib/bridge'
import { cn } from '../lib/cn'
import { composing, useWidth } from '../lib/hooks'
import { useStore } from '../lib/store'
import { ModelFacts } from './model-menu'
import type { Selection } from './page-viewer'
import { QuickPane } from './quick-pane'
import { ResearchPane, researchBusy } from './research-pane'
import { panelStore } from './store'

const SPLIT = 674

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
  return <PaneHeader>
    <LumaMark className="mr-2 shrink-0 text-accent" />
    <Tabs value={front} onValueChange={value => { if (!recordingPane) onSwitch(value as PaneId) }} activationMode="manual">
      <TabsList aria-label="Pane">
        {(['quick', 'research'] as const).map(pane => {
          const blocked = !!recordingPane && pane !== recordingPane
          // aria-disabled rather than disabled, which would also silence the tooltip.
          return <Tooltip key={pane} label={blocked ? 'Finish or cancel recording first' : ''}>
            <span className="inline-flex">
              <TabsTrigger value={pane} data-testid={`tab-${pane}`} aria-disabled={blocked || undefined} className="relative">
                {pane === 'quick' ? 'Quick' : 'Research'}
                {pane === recordingPane
                  ? capturing && <span role="img" aria-label="Recording" data-testid="live-dot"
                    className="absolute top-[3px] right-[3px] size-1.5 animate-live rounded-full bg-live" />
                  : working[pane] && pane !== front && <Spinner size={12} className="-mr-1 text-accent" />}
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
  </PaneHeader>
}

export function PanelApp() {
  const view = useStore(panelStore)
  return <TooltipProvider>{view && <Panel key="panel" state={view.state} researchKey={view.researchKey} />}</TooltipProvider>
}

function Panel({ state, researchKey }: { state: PanelState; researchKey: number }) {
  const { layout, quick } = state
  const research = layout.researchOpen ? state.research : null
  const [root, width] = useWidth<HTMLDivElement>()
  const split = !!research && width >= SPLIT

  // Follow the click at once. Swift confirms with the next state or overrides it.
  const wanted: PaneId = research && !layout.quickInFront ? 'research' : 'quick'
  const [front, setFront] = useState(wanted)
  const [confirmed, setConfirmed] = useState(wanted)
  if (confirmed !== wanted) {
    setConfirmed(wanted)
    setFront(wanted)
  }
  // The pane that records holds the only Cancel button, so nothing may cover it.
  // It also stays in front afterwards, where the transcript lands.
  const recordingPane: PaneId | null = quick.audio?.active ? 'quick' : research?.mic?.active ? 'research' : null
  if (recordingPane && front !== recordingPane) setFront(recordingPane)
  const visible = (pane: PaneId) => split || (research ? front : 'quick') === pane

  const [view, setView] = useState<{ key: number; selection: Selection } | null>(null)
  const viewer = research && view?.key === researchKey ? view.selection : null

  // Swift routes a pasted image to the pane the user last touched.
  const focused = useRef<PaneId>(layout.activePane)
  useEffect(() => { focused.current = layout.activePane }, [layout.activePane])
  const touch = (pane: PaneId) => () => {
    if (focused.current === pane) return
    focused.current = pane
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
        if (viewer) return setView(null)
        const inResearch = research && (split ? focused.current === 'research' : front === 'research')
        if (!inResearch) return void sendPanel({ type: 'quick.cancel' })
        void sendPanel({
          type: researchBusy(research) ? 'research.stop' : 'closeResearch',
        })
        return
      }
      // Typing anywhere in the panel lands in the composer.
      if (event.key.length !== 1 || event.key === ' ' || event.metaKey || event.ctrlKey || document.activeElement !== document.body) return
      const pane = split ? focused.current : research ? front : 'quick'
      document.querySelector<HTMLTextAreaElement>(`[data-pane="${pane}"] textarea`)?.focus()
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  })

  const pane = (id: PaneId) => cn('relative flex min-w-0 flex-col', split ? 'h-full flex-1 basis-0' : 'col-start-1 row-start-1 min-h-0',
    !visible(id) && 'invisible')
  return <div ref={root} className="flex h-full flex-col bg-surface">
    {research && !split && <SwitcherHeader state={state} front={front} recordingPane={recordingPane} onSwitch={next => {
      setFront(next)
      focused.current = next
      void sendPanel({ type: 'setActivePane', pane: next })
    }} />}
    {/* The hidden pane keeps its layout, so its reading position survives a switch. */}
    <div className={cn('min-h-0 flex-1', split ? cn('flex', layout.researchOnLeft && 'flex-row-reverse')
      : 'grid grid-cols-[minmax(0,1fr)] grid-rows-[minmax(0,1fr)]')}>
      <section data-pane="quick" aria-label="Quick" inert={!visible('quick')} className={pane('quick')}
        onPointerDownCapture={touch('quick')} onFocusCapture={touch('quick')}>
        <QuickPane quick={quick} researchOpen={!!research} split={split} />
      </section>
      {split && <div aria-hidden className="w-px shrink-0 bg-line" />}
      {research && <section key={researchKey} data-pane="research" aria-label="Research" inert={!visible('research')}
        className={pane('research')} onPointerDownCapture={touch('research')} onFocusCapture={touch('research')}>
        <ResearchPane research={research} split={split} viewer={viewer}
          onView={selection => {
            if (!research.mic?.active) setView(selection && { key: researchKey, selection })
          }} />
      </section>}
    </div>
  </div>
}
