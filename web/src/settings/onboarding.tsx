import { X } from 'lucide-react'
import { useEffect, useState } from 'react'
import type { SettingsState, ShortcutName } from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { SlipglassMark } from '../components/slipglass-mark'
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent } from '../components/ui/alert-dialog'
import { Button } from '../components/ui/button'
import { Kbd } from '../components/ui/kbd'
import { sendSettings, sendSettingsBool } from '../lib/bridge'
import { cn } from '../lib/cn'
import { composing, useDragRegions, useWidth, useWindowDrag } from '../lib/hooks'
import { MicAccess, ScreenAccess } from './access'
import { Group, Note, Version } from './parts'
import { choose, openStep } from './store'
import { Provider } from './tabs'

const SCREEN = {
  allowed: 'Screenshots and call audio from any app are ready',
  waiting: 'Enable Slipglass in System Settings and choose Quit & Reopen — setup continues here.',
  ask: 'Capture your screen and record calls from any app or browser',
}

const KEYS: { name: ShortcutName; label: string }[] = [
  { name: 'askScreen', label: 'Screen' }, { name: 'askCall', label: 'Audio' }, { name: 'toggleAnswer', label: 'Panel' },
]

// The body of both steps starts with one line in the same place, so a step change moves nothing above it.
const Lead = ({ children }: { children: string }) => <p className="px-3.5 text-soft">{children}</p>

function Permissions({ state, unsaved }: { state: SettingsState; unsaved: boolean }) {
  const [confirmScreen, setConfirmScreen] = useState(false)
  const requestScreen = () => { void sendSettings({ type: 'requestScreenAccess' }) }
  const screenReady = state.screenAllowed && state.screenCaptureStatus === 'verified'
  return <>
    <Lead>Grant access once so shortcuts work right away.</Lead>
    {/* Tall enough for the longest text, so a granted permission does not move the next row. */}
    <Group className="[&>*]:min-h-[68px]">
      <ScreenAccess state={state} copy={SCREEN} primary unsaved={unsaved}
        onRequest={() => { if (!state.screenAllowed && unsaved) setConfirmScreen(true); else requestScreen() }} />
      <MicAccess state={state} unsaved={unsaved} primary={screenReady} />
    </Group>
    <Note>Nothing is captured in the background. Screenshots and audio are only sent when you capture, send, or transcribe.</Note>
    <AlertDialog open={confirmScreen} onOpenChange={setConfirmScreen}>
      <AlertDialogContent title="Continue without saving?"
        description="Enabling Screen & System Audio Recording can restart Slipglass and discard the changes you made in setup.">
        <AlertDialogAction variant="primary" onClick={requestScreen}>
          {state.screenRequested ? 'Open System Settings' : 'Allow Access'}
        </AlertDialogAction>
        <AlertDialogCancel>Cancel</AlertDialogCancel>
      </AlertDialogContent>
    </AlertDialog>
  </>
}

function Shortcuts({ state }: { state: SettingsState }) {
  const isSystem = state.draft.source === 'system'
  const sourceLabel = state.audioSources.find(option => option.id === state.draft.source)?.label ?? state.draft.source
  return <div className="space-y-2">
    <Group>
      <ul aria-label="Shortcuts" className="grid grid-cols-3">
        {KEYS.map(({ name, label }) => {
          const item = state.shortcuts.find(shortcut => shortcut.name === name)
          return <li key={name} className="flex min-w-0 flex-col items-center gap-1.5 py-2.5">
            {item?.label ? <Kbd keys={item.label} className={item.unavailable ? 'text-warn' : undefined} />
              : <span className="h-5 text-faint">Not set</span>}
            <span className="text-sm text-soft">{label}</span>
          </li>
        })}
      </ul>
    </Group>
    {isSystem
      ? <Note>All system audio works with Zoom, Discord, Telegram, Teams, and browsers.</Note>
      : <div className="flex flex-wrap items-center gap-x-2 gap-y-1 px-3.5 text-sm text-soft">
        <span>Call audio is currently limited to {sourceLabel}.</span>
        <Button variant="link" size="bare" className="text-sm" onClick={() => choose({ source: 'system' })}>
          Switch to all system audio
        </Button>
      </div>}
  </div>
}

export function Onboarding({ state, apiKey, onApiKey }: { state: SettingsState; apiKey: string; onApiKey: (key: string) => void }) {
  const drag = useWindowDrag(sendSettings)
  const [root, width] = useWidth<HTMLDivElement>()
  useDragRegions(sendSettings, root)
  const permissions = state.onboardingStep === 'permissions'
  const error = state.statusIsError ? state.statusMessage : null

  const finish = async () => {
    if (await sendSettingsBool({ type: 'completeOnboarding', apiKeyInput: apiKey })) onApiKey('')
  }

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.defaultPrevented || composing(event)) return
      // Physical positions keep this working on non-Latin layouts.
      if (event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey && event.code === 'KeyW') void sendSettings({ type: 'close' })
      else if (event.key === 'Enter' && !event.shiftKey && event.target instanceof HTMLInputElement) void finish()
      else return
      event.preventDefault()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  return <div ref={root} data-testid="onboarding" className="flex h-full flex-col">
    <header data-drag-region onMouseDown={drag} className="flex h-[46px] shrink-0 items-center gap-2 pt-1.5 pr-2 pl-4 select-none">
      <SlipglassMark className="shrink-0 text-accent" />
      <h1 className="text-[17px] leading-[22px] font-[640] tracking-[-0.014em] whitespace-nowrap">Set up Slipglass</h1>
      <Version state={state} className="pt-[3px]" />
      <span className="flex-1" />
      <span data-testid="onboarding-step" className="mr-1 text-sm text-soft tabular-nums">{permissions ? '1 of 2' : '2 of 2'}</span>
      <IconButton icon={X} label="Close" keys="⌘W" onClick={() => sendSettings({ type: 'close' })} />
    </header>
    <main key={state.onboardingStep} className="scroll-lane min-h-0 flex-1 pr-[3px] pl-3">
      <div className="mx-auto flex max-w-[560px] flex-col gap-3 pt-3 pb-4">
        {permissions ? <Permissions state={state} unsaved={state.hasUnsavedChanges || !!apiKey} /> : <>
          <Lead>Choose what answers your questions.</Lead>
          <Provider state={state} apiKey={apiKey} onApiKey={onApiKey}><Shortcuts state={state} /></Provider>
        </>}
      </div>
    </main>
    <footer data-drag-region onMouseDown={drag} className="flex h-14 shrink-0 items-center gap-2 border-t border-line px-3">
      {permissions ? <>
        <Button variant="ghost" onClick={() => sendSettings({ type: 'openFullSettings' })}>Open Settings</Button>
        <span className="flex-1" />
        <Button variant="primary" size="lg" className="min-w-[84px]" onClick={() => openStep('provider')}>Continue</Button>
      </> : <>
        <Button onClick={() => openStep('permissions')}>Back</Button>
        {/* A narrow footer has room for the error or the link, not both. */}
        {!(error && width < 520) && <Button variant="ghost"
          onClick={() => sendSettings({ type: 'openFullSettings', tab: 'answers' })}>More settings</Button>}
        <div role="status" data-testid="settings-status" className="min-w-0 flex-1 text-sm text-live">
          {error && <span className={cn('line-clamp-3', width >= 520 && 'line-clamp-2')}>{error}</span>}
        </div>
        {/* Continue sits in this spot, so the second half of a double click must not finish the setup. */}
        <Button variant="primary" size="lg" onClick={event => { if (event.detail < 2) void finish() }}>Start using Slipglass</Button>
      </>}
    </footer>
  </div>
}
