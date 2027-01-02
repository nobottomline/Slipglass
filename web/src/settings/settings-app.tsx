import { BookOpen, Keyboard, LayoutGrid, MessageSquareText, MonitorUp, TriangleAlert, X } from 'lucide-react'
import { useEffect, useState } from 'react'
import type { SettingsState, SettingsTab } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { SlipglassMark } from '../components/slipglass-mark'
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent } from '../components/ui/alert-dialog'
import { Button } from '../components/ui/button'
import { Tabs, TabsContent, TabsPrimitiveList, TabsPrimitiveTrigger } from '../components/ui/tabs'
import { TooltipProvider } from '../components/ui/tooltip'
import { sendSettings, sendSettingsBool } from '../lib/bridge'
import { cn } from '../lib/cn'
import { composing, useDragRegions, useWidth, useWindowDrag } from '../lib/hooks'
import { useStore } from '../lib/store'
import { Onboarding } from './onboarding'
import { Version } from './parts'
import { openTab, settingsStore } from './store'
import { Answers, Overview, ResearchTab, Sharing, Shortcuts } from './tabs'

const TABS = [
  { id: 'overview', label: 'Overview', icon: LayoutGrid },
  { id: 'answers', label: 'Answers', icon: MessageSquareText },
  { id: 'research', label: 'Research', icon: BookOpen },
  { id: 'shortcuts', label: 'Shortcuts', icon: Keyboard },
  { id: 'sharing', label: 'Sharing', icon: MonitorUp },
] as const

// Below this the sections move from the side to the top.
const COMPACT = 520

export function SettingsApp() {
  const state = useStore(settingsStore)
  // The key stays in this component, also between setup and the full settings. It leaves
  // only inside the command that saves it.
  const [apiKey, setApiKey] = useState('')
  // The key belongs to one endpoint. Never carry it over to another.
  useEffect(() => setApiKey(''), [state?.draft.base])
  const View = state?.mode === 'onboarding' ? Onboarding : Preferences
  return <TooltipProvider>{state && <View state={state} apiKey={apiKey} onApiKey={setApiKey} />}</TooltipProvider>
}

function Preferences({ state, apiKey, onApiKey: setApiKey }: { state: SettingsState; apiKey: string; onApiKey: (key: string) => void }) {
  const drag = useWindowDrag(sendSettings)
  const [root, width] = useWidth<HTMLDivElement>()
  useDragRegions(sendSettings, root)
  const compact = width < COMPACT
  const [asking, setAsking] = useState(false)
  const recording = state.shortcuts.some(item => item.recording)

  const commit = async (requestAccess: boolean) => {
    if (await sendSettingsBool({ type: 'save', apiKeyInput: apiKey, requestAccess })) setApiKey('')
  }
  const save = () => { if (state.screenAllowed) void commit(false); else setAsking(true) }
  // Leaving for System Settings can restart the app, so unsaved edits go first.
  const access = () => {
    if (!state.screenAllowed && (state.hasUnsavedChanges || apiKey)) setAsking(true)
    else void sendSettings({ type: 'requestScreenAccess' })
  }

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.defaultPrevented || recording || asking || composing(event)) return
      const command = event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey
      // Physical positions keep these working on non-Latin layouts.
      if (command && event.code === 'KeyW') void sendSettings({ type: 'close' })
      else if ((command && event.code === 'KeyS') ||
        (event.key === 'Enter' && !event.shiftKey && event.target instanceof HTMLInputElement)) save()
      else return
      event.preventDefault()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  return <Tabs ref={root} value={state.activeTab} onValueChange={tab => openTab(tab as SettingsTab)}
    orientation={compact ? 'horizontal' : 'vertical'} className={cn('flex h-full', compact && 'flex-col')}>
    <aside data-drag-region onMouseDown={drag} className={cn('shrink-0 select-none', compact ? 'px-2 pt-2.5' : 'flex w-[158px] flex-col pt-3.5 pl-2.5')}>
      {!compact && <div className="flex h-[30px] items-center gap-2 px-2 pb-2.5 font-[620] tracking-[-0.006em]">
        <SlipglassMark className="text-accent" />Slipglass
      </div>}
      <TabsPrimitiveList aria-label="Settings sections" className={compact ? 'flex rounded-full bg-hover p-0.5' : 'grid gap-0.5'}>
        {TABS.map(({ id, label, icon: Icon }) => <TabsPrimitiveTrigger key={id} value={id} data-testid={`tab-${id}`}
          className={cn('press flex items-center whitespace-nowrap text-soft hover:text-ink active:bg-press data-[state=active]:text-ink',
            compact ? 'h-7 min-w-0 flex-auto justify-center rounded-full px-1.5 text-sm font-[540] data-[state=active]:bg-thumb data-[state=active]:shadow-thumb'
              : 'group h-8 gap-2.5 rounded-[9px] px-2.5 font-[500] hover:bg-hover data-[state=active]:bg-float data-[state=active]:shadow-lift')}>
          {!compact && <Icon size={16} strokeWidth={1.75} className="shrink-0 group-data-[state=active]:text-accent" aria-hidden />}{label}
        </TabsPrimitiveTrigger>)}
      </TabsPrimitiveList>
      {!compact && <div className="mt-auto flex h-14 items-center px-2.5"><Version state={state} build /></div>}
    </aside>
    <div className="flex min-h-0 min-w-0 flex-1 flex-col">
      <header data-drag-region onMouseDown={drag} className={cn('flex h-[46px] shrink-0 items-center justify-between pt-1.5 pr-2 select-none', compact ? 'pl-4' : 'pl-[18px]')}>
        <h1 className="text-[17px] leading-[22px] font-[640] tracking-[-0.014em]">{TABS.find(({ id }) => id === state.activeTab)!.label}</h1>
        <div className="flex items-center gap-1.5">
          {compact && <Version state={state} />}
          <IconButton icon={X} label="Close Settings" keys="⌘W" onClick={() => sendSettings({ type: 'close' })} />
        </div>
      </header>
      <main data-testid="settings-body" className={cn('scroll-lane min-h-0 flex-1 pr-[3px]', compact ? 'pl-3' : 'pl-4')}>
        {TABS.map(({ id }) => <TabsContent key={id} value={id} tabIndex={-1} className="mx-auto h-full max-w-[560px] outline-none">
          <div className="flex min-h-full flex-col justify-start pt-1 pb-4 [&>*]:shrink-0 [&>[role=none]]:flex-1">
            {id === 'overview' && <Overview state={state} unsaved={state.hasUnsavedChanges || !!apiKey} onAccess={access} />}
            {id === 'answers' && <div role="none" className="flex flex-col [&>*]:flex-1">
              <Answers state={state} apiKey={apiKey} onApiKey={setApiKey} />
            </div>}
            {id === 'research' && <ResearchTab state={state} />}
            {id === 'shortcuts' && <Shortcuts state={state} />}
            {id === 'sharing' && <Sharing state={state} />}
          </div>
        </TabsContent>)}
      </main>
      <footer data-drag-region onMouseDown={drag} className={cn('flex h-14 shrink-0 items-center gap-3 border-t border-line pr-3', compact ? 'pl-4' : 'pl-[18px]')}>
        <div className="flex min-w-0 flex-1 items-center gap-1.5 text-sm" role="status" data-testid="settings-status">
          {state.statusMessage ? <span className={state.statusIsError ? 'line-clamp-2 text-live' : 'line-clamp-2 text-soft'}>{state.statusMessage}</span>
            : state.hasUnavailableShortcuts && state.activeTab !== 'shortcuts'
              ? <Button variant="link" size="bare" className="max-w-full min-w-0 shrink text-sm" onClick={() => openTab('shortcuts')}>
                <span className="truncate">Review unavailable shortcuts</span>
              </Button>
            : !state.screenAllowed ? <>
              <TriangleAlert size={14} strokeWidth={1.75} className="shrink-0 text-warn" aria-hidden />
              <span className="truncate text-soft">Screen access required for screenshots</span>
            </> : null}
        </div>
        {state.availableUpdateVersion && state.activeTab !== 'overview' && (
          <Button variant="link" size="bare" className="shrink-0 text-sm whitespace-nowrap" data-testid="footer-update"
            onClick={() => openTab('overview')}>
            Update v{state.availableUpdateVersion}
          </Button>
        )}
        <Button variant="primary" size="lg" className="min-w-[84px]" data-testid="save" onClick={save}>Save</Button>
      </footer>
    </div>
    <AlertDialog open={asking} onOpenChange={setAsking}>
      <AlertDialogContent title="Screen access required"
        description="Until you grant access, the capture shortcut will open Slipglass settings.">
        <AlertDialogAction variant="primary" onClick={() => commit(true)}>
          {state.screenRequested ? 'Save and Open System Settings' : 'Save and Allow'}
        </AlertDialogAction>
        <AlertDialogAction onClick={() => commit(false)}>Save Without Access</AlertDialogAction>
        <AlertDialogCancel>Cancel</AlertDialogCancel>
      </AlertDialogContent>
    </AlertDialog>
  </Tabs>
}
