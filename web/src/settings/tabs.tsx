import {
  AppWindow, AudioLines, CircleCheck, Folder, FolderPlus, Info, MonitorUp, PanelTop, PanelsTopLeft, Scan, Sparkles, X,
} from 'lucide-react'
import { useEffect } from 'react'
import type {
  CallSourceId, MenuIconVisibility, ReasoningEffort, SettingsState, SharingMode, ShortcutName, ShortcutSlot,
} from '../bridge/types'
import { Spinner } from '../components/spinner'
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogTrigger,
} from '../components/ui/alert-dialog'
import { Badge } from '../components/ui/badge'
import { Button } from '../components/ui/button'
import { Input, Textarea } from '../components/ui/input'
import { Kbd } from '../components/ui/kbd'
import { Select } from '../components/ui/select'
import { Switch } from '../components/ui/switch'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '../components/ui/tabs'
import { Tooltip } from '../components/ui/tooltip'
import { sendSettings } from '../lib/bridge'
import { cn } from '../lib/cn'
import { useSyncedText } from '../lib/hooks'
import { Field, Group, Note, Row } from './parts'
import { choose, openTab, write } from './store'

const slot = (state: SettingsState, name: ShortcutName) => state.shortcuts.find(item => item.name === name)

export function Overview({ state, onAccess }: { state: SettingsState; onAccess: () => void }) {
  const { draft, screenAllowed, screenRequested, codexInstalled } = state
  const ask = slot(state, 'askScreen')
  const conflict = !ask?.label || ask.unavailable
  return <div className="space-y-3">
    <Group className="flex items-center gap-4 py-4 pr-4 pl-4">
      <div className="min-w-0 flex-1">
        <h2 className="text-xl font-semibold tracking-[-0.015em]">Ask about your screen</h2>
        <p className={cn('mt-0.5 text-pretty', conflict ? 'text-warn' : 'text-soft')}>
          {conflict ? ask?.label ? 'Another app uses this shortcut. Choose a different one.' : 'Choose a shortcut to capture your screen.'
            : 'Press the shortcut to test it. Close Settings to take a screenshot.'}
        </p>
      </div>
      <Tooltip label="Change shortcut">
        <button type="button" data-testid="hero-shortcut" onClick={() => openTab('shortcuts')}
          aria-label={`Change shortcut${ask?.label ? `, now ${ask.label}` : ''}`}
          className="press shrink-0 rounded-[9px] pb-0.5">
          {ask?.label
            ? <Kbd keys={ask.label} size="lg" className={conflict ? 'border-warn/60 text-warn' : undefined} />
            : <span className="keycap h-10 rounded-[8px] px-3 text-warn">Set shortcut</span>}
        </button>
      </Tooltip>
    </Group>
    <Group>
      <Row icon={AppWindow} title="Screen access" detail={screenAllowed ? 'Screenshots and call audio are available'
        : screenRequested ? 'If you already granted access, restart LumaKey.' : 'Screen & System Audio Recording'}>
        {screenAllowed
          ? <Badge tone="accent"><CircleCheck size={12} strokeWidth={2} aria-hidden />Allowed</Badge>
          : <Button onClick={onAccess}>{screenRequested ? 'System Settings' : 'Allow Access'}</Button>}
      </Row>
      <Row icon={Sparkles} title="Model" tone={!draft.api && !codexInstalled ? 'warn' : undefined}
        detail={<span className="block truncate">{draft.api ? `${state.providerDisplay} · ${draft.apiModel || 'No model'}`
          : codexInstalled ? `Codex · ${draft.codexModel}` : 'Codex CLI not found'}</span>}>
        <Button onClick={() => openTab('answers')} aria-label="Edit model">Edit</Button>
      </Row>
      <Row icon={Scan} title="Capture" detail="Sent directly to the model">
        <Select label="Capture" testId="capture" value={draft.display ? 'display' : 'window'}
          onChange={value => choose({ display: value === 'display' })}
          options={[{ value: 'window', label: 'Active window' }, { value: 'display', label: 'Display under pointer' }]} />
      </Row>
    </Group>
  </div>
}

const EFFORTS: Record<ReasoningEffort, string> = {
  minimal: 'Minimal', low: 'Low', medium: 'Medium', high: 'High', xhigh: 'Extra High', max: 'Max',
}

function CodexFields({ state }: { state: SettingsState }) {
  const { draft, availableEfforts, effortsLoading, catalogError, codexInstalled } = state
  const [model, setModel] = useSyncedText(draft.codexModel, codexModel => write({ codexModel }))
  // A saved level can be missing from the catalog. Show it, but do not offer it.
  const known = availableEfforts.includes(draft.codexEffort)
  const efforts = [...(known ? [] : [draft.codexEffort]), ...availableEfforts]
  return <Group>
    <Row title="Model" htmlFor="codex-model" detail={codexInstalled ? undefined : 'Codex CLI not found'} tone="warn">
      <Input id="codex-model" className="w-[232px]" value={model} onChange={event => setModel(event.target.value)} />
    </Row>
    <Row title="Reasoning" tone={catalogError ? 'warn' : undefined} detail={catalogError ?? undefined}>
      {effortsLoading && <Spinner className="text-faint" />}
      <Select label="Reasoning" testId="effort" className="min-w-[112px]" value={draft.codexEffort}
        disabled={effortsLoading || !availableEfforts.length} onChange={codexEffort => choose({ codexEffort })}
        options={efforts.map(value => ({ value, label: EFFORTS[value], disabled: !availableEfforts.includes(value) }))} />
    </Row>
    <Row title="Web search" htmlFor="web-search" detail={draft.webSearch
      ? 'Quick and Research can search the web, even with a folder open.' : 'Off in Quick and Research'}>
      <Switch id="web-search" checked={draft.webSearch} onCheckedChange={webSearch => choose({ webSearch })} />
    </Row>
  </Group>
}

function ApiFields({ state, apiKey, onApiKey }: { state: SettingsState; apiKey: string; onApiKey: (key: string) => void }) {
  const { draft, hasStoredApiKey } = state
  const [base, setBase] = useSyncedText(draft.base, text => {
    onApiKey('')
    return write({ base: text })
  })
  const [model, setModel] = useSyncedText(draft.apiModel, apiModel => write({ apiModel }))
  return <>
    <Group>
      <Field label="Base URL" htmlFor="api-base">
        <Input id="api-base" value={base} placeholder="https://api.openai.com/v1" onChange={event => setBase(event.target.value)} />
        <Button onClick={() => sendSettings({ type: 'setPresetOpenRouter' })}>OpenRouter</Button>
      </Field>
      <Field label="API key" htmlFor="api-key">
        <div className="relative min-w-0 flex-1">
          <Input id="api-key" type="password" value={apiKey} onChange={event => onApiKey(event.target.value)}
            placeholder={hasStoredApiKey ? 'Enter key or keep saved' : 'Enter key'} className={cn(hasStoredApiKey && !apiKey && 'pr-[108px]')} />
          {hasStoredApiKey && !apiKey && <Badge tone="accent" className="pointer-events-none absolute top-[5px] right-[5px]">
            Saved in Keychain
          </Badge>}
        </div>
        <AlertDialog>
          <AlertDialogTrigger asChild><Button variant="danger" disabled={!hasStoredApiKey}>Delete Key</Button></AlertDialogTrigger>
          <AlertDialogContent title="Delete the saved key?" description="LumaKey removes it from Keychain. This endpoint stops working until you enter a new key.">
            <AlertDialogAction variant="dangerSolid" onClick={() => {
              onApiKey('')
              void sendSettings({ type: 'deleteApiKey' })
            }}>Delete Key</AlertDialogAction>
            <AlertDialogCancel>Cancel</AlertDialogCancel>
          </AlertDialogContent>
        </AlertDialog>
      </Field>
      <Field label="Model" htmlFor="api-model">
        <Input id="api-model" value={model} placeholder="provider/model" onChange={event => setModel(event.target.value)} />
      </Field>
    </Group>
    <Note>{state.providerDisplay.toLowerCase() === 'openrouter.ai'
      ? 'Research needs a model with tool calling. Voice uses Whisper Large v3 on OpenRouter.'
      : 'Quick and Research share this model. Research needs tool calling.'}</Note>
  </>
}

export function Answers({ state, apiKey, onApiKey }: { state: SettingsState; apiKey: string; onApiKey: (key: string) => void }) {
  const { draft } = state
  const [instructions, setInstructions] = useSyncedText(draft.instructions, text => write({ instructions: text }))
  return <Tabs value={draft.api ? 'api' : 'codex'} onValueChange={value => choose({ api: value === 'api' })}
    className="flex min-h-full flex-col gap-3">
    <TabsList aria-label="Provider" className="w-full shrink-0">
      <TabsTrigger value="codex" className="basis-0">Codex subscription</TabsTrigger>
      <TabsTrigger value="api" className="basis-0">OpenAI-compatible API</TabsTrigger>
    </TabsList>
    <TabsContent value="codex"><CodexFields state={state} /></TabsContent>
    <TabsContent value="api" className="space-y-2"><ApiFields state={state} apiKey={apiKey} onApiKey={onApiKey} /></TabsContent>
    <div className="flex min-h-[104px] flex-1 flex-col">
      <label htmlFor="instructions" className="mb-1.5 px-1 font-medium">Instructions</label>
      <Textarea id="instructions" className="flex-1" value={instructions} onChange={event => setInstructions(event.target.value)} />
    </div>
  </Tabs>
}

export function ResearchTab({ state }: { state: SettingsState }) {
  const name = state.draft.researchFolderName
  return <div className="space-y-3">
    <h2 className="px-1 font-medium">Default course folder</h2>
    <Group className="flex min-h-[60px] items-center gap-3 px-3">
      {name ? <Folder size={20} strokeWidth={1.75} className="shrink-0 text-accent" aria-hidden />
        : <FolderPlus size={20} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />}
      <span className={cn('min-w-0 flex-1 truncate', name ? 'font-medium' : 'text-soft')} data-testid="course-folder">
        {name ?? 'No folder selected'}</span>
      {name && <Button onClick={() => sendSettings({ type: 'removeCourseFolder' })}>Remove</Button>}
      <Button onClick={() => sendSettings({ type: 'chooseCourseFolder' })}>{name ? 'Change…' : 'Choose Folder…'}</Button>
    </Group>
    <Note>Research indexes PDFs, Markdown and text files on this Mac for each new chat. Quick doesn’t use this folder.</Note>
    <Note className="flex gap-2">
      <Info size={14} strokeWidth={1.75} className="mt-px shrink-0 text-faint" aria-hidden />
      <span>Your provider can request file names, excerpts and full pages. Web searches can include details from these files.</span>
    </Note>
  </div>
}

function Recorder({ item, name }: { item: ShortcutSlot; name: string }) {
  // WebKit does not focus a clicked button, so blur cannot end the recording.
  useEffect(() => {
    if (!item.recording) return
    const cancel = (event: Event) => {
      if (event instanceof KeyboardEvent ? event.key !== 'Escape' : (event.target as Element).closest(`[data-recorder="${item.name}"]`)) return
      event.preventDefault()
      void sendSettings({ type: 'cancelShortcutRecord' })
    }
    window.addEventListener('keydown', cancel)
    window.addEventListener('pointerdown', cancel)
    return () => {
      window.removeEventListener('keydown', cancel)
      window.removeEventListener('pointerdown', cancel)
    }
  }, [item.recording, item.name])
  return <div data-recorder={item.name} className={cn('relative flex h-8 w-[126px] items-center rounded-[8px] border bg-raised shadow-control ' +
    'transition-[border-color,box-shadow] duration-150',
    item.recording ? 'border-accent shadow-[0_0_0_3px_var(--color-accent-fill)]' : item.unavailable ? 'border-warn/60' : 'border-edge')}>
    <button type="button" aria-label={item.recording ? `Recording a shortcut for ${name}. Press Escape to cancel`
        : `${name}: ${item.label || 'no shortcut'}. Change`} aria-pressed={item.recording}
      className="flex h-full min-w-0 flex-1 items-center justify-center rounded-[7px] px-1 hover:bg-hover"
      onClick={() => sendSettings(item.recording ? { type: 'cancelShortcutRecord' } : { type: 'beginShortcutRecord', name: item.name })}>
      {item.recording ? <span className="whitespace-nowrap text-accent">Type shortcut</span>
        : item.label ? <Kbd keys={item.label} className={item.unavailable ? 'text-warn' : undefined} />
        : <span className="text-soft">Record</span>}
    </button>
    {(item.recording || item.label) && <button type="button"
      aria-label={item.recording ? 'Cancel recording' : `Clear shortcut for ${name}`}
      className="press mr-1 grid size-6 shrink-0 place-items-center rounded-[6px] text-faint hover:bg-hover hover:text-ink"
      onClick={() => sendSettings(item.recording ? { type: 'cancelShortcutRecord' } : { type: 'clearShortcut', name: item.name })}>
      <X size={13} strokeWidth={1.75} aria-hidden />
    </button>}
  </div>
}

const SHORTCUTS = [
  { name: 'askScreen', title: 'Ask about your screen', icon: Scan },
  { name: 'askCall', title: 'Record call audio', icon: AudioLines },
  { name: 'toggleAnswer', title: 'Show or hide panel', icon: PanelsTopLeft },
] as const

function shortcutStatus(item: ShortcutSlot): { detail: string; tone?: 'warn' | 'accent' } {
  if (item.recording) return item.validationError
    ? { detail: item.validationError, tone: 'warn' } : { detail: 'Press new shortcut…', tone: 'accent' }
  if (item.validationError) return { detail: item.validationError, tone: 'warn' }
  if (item.unavailable) return { detail: 'Unavailable. Choose another.', tone: 'warn' }
  if (item.tested) return { detail: '✓ Shortcut received', tone: 'accent' }
  return { detail: item.label ? 'Registered' : 'Unassigned' }
}

export function Shortcuts({ state }: { state: SettingsState }) {
  const { draft } = state
  return <div className="space-y-3">
    <Group>
      {SHORTCUTS.map(({ name, title, icon }) => {
        const item = slot(state, name)
        if (!item) return null
        return <Row key={name} icon={icon} title={title} {...shortcutStatus(item)}>
          {item.unavailable && item.alternateLabel && !item.recording && <Button className="h-8"
            aria-label={`Use ${item.alternateLabel} for ${title}`} onClick={() => sendSettings({ type: 'replaceShortcut', name })}>
            Use {item.alternateLabel}
          </Button>}
          <Recorder item={item} name={title} />
        </Row>
      })}
    </Group>
    {state.hasUnavailableShortcuts && <div className="flex items-center gap-2 px-1 text-sm text-warn">
      <span className="min-w-0 flex-1">Another app may be holding a shortcut. Quit it and try again.</span>
      <Button size="sm" onClick={() => sendSettings({ type: 'retryShortcuts' })}>Retry</Button>
    </div>}
    <Group>
      <Row title="Call audio">
        <Select<CallSourceId> label="Call audio" testId="call-source" value={draft.source} onChange={source => choose({ source })}
          options={[{ value: 'com.hnc.Discord', label: 'Discord' }, { value: 'us.zoom.xos', label: 'Zoom' }]} />
      </Row>
      <Row title="Start recording immediately" htmlFor="instant-voice" detail="Skips the confirmation. Get consent first.">
        <Switch id="instant-voice" checked={draft.instantVoice} onCheckedChange={instantVoice => choose({ instantVoice })} />
      </Row>
    </Group>
    <Note>Tap to start and stop, or hold to record. {state.providerDisplay} transcribes the audio.</Note>
  </div>
}

export function Sharing({ state }: { state: SettingsState }) {
  const { draft } = state
  return <div className="space-y-3">
    <Group>
      <Row icon={MonitorUp} title="Sharing compatibility">
        <Select<SharingMode> label="Sharing compatibility" testId="sharing" value={draft.sharingMode}
          onChange={sharingMode => choose({ sharingMode })} options={[
            { value: 'manual', label: 'Manual' }, { value: 'zoom', label: 'While Zoom is open' }, { value: 'always', label: 'Always' },
          ]} />
      </Row>
    </Group>
    <Note>In Zoom, turn on “Use Mac System Picker for screen sharing”. For Discord in a browser, choose Always.
      Some screen recorders can still capture the panel.</Note>
    <Group className="!mt-4">
      <Row icon={PanelTop} title="Menu bar icon">
        <Select<MenuIconVisibility> label="Menu bar icon" testId="menu-icon" value={draft.menuIcon}
          onChange={menuIcon => choose({ menuIcon })} options={[
            { value: 'always', label: 'Always' }, { value: 'outsideZoom', label: 'When Zoom is closed' }, { value: 'never', label: 'Never' },
          ]} />
      </Row>
    </Group>
    <Note>With the icon hidden, open Settings from the panel or reopen LumaKey from Applications.</Note>
    <Button variant="danger" className="!mt-4" onClick={() => sendSettings({ type: 'quitApp' })}>Quit LumaKey</Button>
  </div>
}
