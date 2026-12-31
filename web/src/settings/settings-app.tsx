import { BookOpen, Keyboard, LayoutGrid, MessageSquareText, MonitorUp, TriangleAlert, X } from 'lucide-react'
import { useEffect, useState } from 'react'
import type { SettingsState, SettingsTab } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { LumaAppIcon } from '../components/luma-mark'
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent } from '../components/ui/alert-dialog'
import { Button } from '../components/ui/button'
import { Tabs, TabsContent, TabsPrimitiveList, TabsPrimitiveTrigger } from '../components/ui/tabs'
import { TooltipProvider } from '../components/ui/tooltip'
import { sendSettings, sendSettingsBool } from '../lib/bridge'
import { composing, useWindowDrag } from '../lib/hooks'
import { useStore } from '../lib/store'
import { openTab, settingsStore } from './store'
import { Answers, Overview, ResearchTab, Sharing, Shortcuts } from './tabs'

const TABS = [
  { id: 'overview', label: 'Overview', icon: LayoutGrid },
  { id: 'answers', label: 'Answers', icon: MessageSquareText },
  { id: 'research', label: 'Research', icon: BookOpen },
  { id: 'shortcuts', label: 'Shortcuts', icon: Keyboard },
  { id: 'sharing', label: 'Sharing', icon: MonitorUp },
] as const

export function SettingsApp() {
  const state = useStore(settingsStore)
  return <TooltipProvider>{state && <Preferences state={state} />}</TooltipProvider>
}

function Preferences({ state }: { state: SettingsState }) {
  const drag = useWindowDrag(sendSettings)
  // The key stays in this component. It leaves only inside the save command.
  const [apiKey, setApiKey] = useState('')
  const [asking, setAsking] = useState(false)
  // The key belongs to one endpoint. Never carry it over to another.
  useEffect(() => setApiKey(''), [state.draft.base])
  const recording = state.shortcuts.some(item => item.recording)

  const commit = async (requestAccess: boolean) => {
    if (await sendSettingsBool({ type: 'save', apiKeyInput: apiKey, requestAccess })) setApiKey('')
  }
  const save = () => { if (state.screenAllowed) void commit(false); else setAsking(true) }
  // Leaving for System Settings can restart the app, so unsaved edits go first.
  const access = () => {
    if (state.hasUnsavedChanges || apiKey) setAsking(true)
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

  return <Tabs value={state.activeTab} onValueChange={tab => openTab(tab as SettingsTab)} className="flex h-full flex-col bg-chrome">
    <header data-drag-region onMouseDown={drag} className="shrink-0 border-b border-line select-none">
      <div className="relative flex h-10 items-center justify-center gap-2">
        <LumaAppIcon size={20} />
        <h1 className="font-semibold tracking-[-0.01em]">LumaKey Settings</h1>
        <div className="absolute right-2"><IconButton icon={X} label="Close Settings" keys="⌘W" onClick={() => sendSettings({ type: 'close' })} /></div>
      </div>
      <TabsPrimitiveList aria-label="Settings sections" className="flex justify-center gap-1 px-3 pb-2">
        {TABS.map(({ id, label, icon: Icon }) => <TabsPrimitiveTrigger key={id} value={id} data-testid={`tab-${id}`}
          className={'press flex h-[46px] w-[76px] flex-col items-center justify-center gap-[3px] rounded-[8px] text-xs font-medium text-soft ' +
            'hover:bg-hover hover:text-ink active:bg-press data-[state=active]:bg-press data-[state=active]:text-accent'}>
          <Icon size={19} strokeWidth={1.75} aria-hidden />{label}
        </TabsPrimitiveTrigger>)}
      </TabsPrimitiveList>
    </header>
    <main data-testid="settings-body" className="scroll-lane min-h-0 flex-1 pr-[11px] pl-5">
      {TABS.map(({ id }) => <TabsContent key={id} value={id} tabIndex={-1} className="mx-auto h-full max-w-[560px] outline-none">
        <div className="flex min-h-full flex-col justify-start py-4 [&>*]:shrink-0 [&>[role=none]]:flex-1">
          {id === 'overview' && <Overview state={state} onAccess={access} />}
          {id === 'answers' && <div role="none" className="flex flex-col [&>*]:flex-1">
            <Answers state={state} apiKey={apiKey} onApiKey={setApiKey} />
          </div>}
          {id === 'research' && <ResearchTab state={state} />}
          {id === 'shortcuts' && <Shortcuts state={state} />}
          {id === 'sharing' && <Sharing state={state} />}
        </div>
      </TabsContent>)}
    </main>
    <footer className="flex h-[50px] shrink-0 items-center gap-3 border-t border-line pr-4 pl-5">
      <div className="flex min-w-0 flex-1 items-center gap-1.5 text-sm" role="status" data-testid="settings-status">
        {state.statusMessage ? <span className={state.statusIsError ? 'line-clamp-2 text-live' : 'line-clamp-2 text-soft'}>{state.statusMessage}</span>
          : state.hasUnavailableShortcuts && state.activeTab !== 'shortcuts'
            ? <Button variant="link" size="bare" className="text-sm" onClick={() => openTab('shortcuts')}>Review unavailable shortcuts</Button>
          : !state.screenAllowed ? <>
            <TriangleAlert size={14} strokeWidth={1.75} className="shrink-0 text-warn" aria-hidden />
            <span className="truncate text-soft">Screen access required for screenshots</span>
          </> : null}
      </div>
      <Button variant="primary" size="lg" className="min-w-[72px]" data-testid="save" onClick={save}>Save</Button>
    </footer>
    <AlertDialog open={asking} onOpenChange={setAsking}>
      <AlertDialogContent title="Screen access required"
        description="Until you grant access, the capture shortcut will open LumaKey settings.">
        <AlertDialogAction variant="primary" onClick={() => commit(true)}>
          {state.screenRequested ? 'Save and Open System Settings' : 'Save and Allow'}
        </AlertDialogAction>
        <AlertDialogAction onClick={() => commit(false)}>Save Without Access</AlertDialogAction>
        <AlertDialogCancel>Cancel</AlertDialogCancel>
      </AlertDialogContent>
    </AlertDialog>
  </Tabs>
}
