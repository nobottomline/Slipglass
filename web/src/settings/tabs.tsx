import {
  AudioLines, CircleAlert, Crop, Download, Folder, Info, Layers, MonitorUp, PanelTop, PanelsTopLeft, RotateCw, Scan,
  Sparkles, X,
} from 'lucide-react'
import { useEffect, type ReactNode } from 'react'
import type {
  CallSourceId, CourseFolderItem, MenuIconVisibility, ReasoningEffort, SettingsState, SharingMode, ShortcutName, ShortcutSlot,
} from '../bridge/types'
import { IconButton } from '../components/icon-button'
import { Spinner } from '../components/spinner'
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogTrigger,
} from '../components/ui/alert-dialog'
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
import { MicAccess, ScreenAccess } from './access'
import { Field, Group, Note, Row } from './parts'
import { choose, openTab, write } from './store'

const slot = (state: SettingsState, name: ShortcutName) => state.shortcuts.find(item => item.name === name)

const SCREEN = {
  allowed: 'Screenshots and call audio from any app',
  waiting: 'Enable in System Settings and choose Quit & Reopen — Settings will reopen here.',
  ask: 'Capture your screen and record any call or browser audio',
}

export function Overview({ state, unsaved, onAccess }: { state: SettingsState; unsaved: boolean; onAccess: () => void }) {
  const { draft, codexInstalled } = state
  const ask = slot(state, 'askScreen')
  const conflict = !ask?.label || ask.unavailable
  return <div className="space-y-3">
    <Group className="flex items-center gap-4 py-3.5">
      <div className="min-w-0 flex-1">
        <h2 className="text-lg font-[620] tracking-[-0.01em]">Ask about your screen</h2>
        <p className={cn('mt-0.5 text-sm text-pretty', conflict ? 'text-warn' : 'text-soft')}>
          {conflict ? ask?.label ? 'Another app uses this shortcut. Choose a different one.' : 'Choose a shortcut to capture your screen.'
            : 'Press the shortcut to test it. Close Settings to take a screenshot.'}
        </p>
      </div>
      <Tooltip label="Change shortcut">
        <button type="button" data-testid="hero-shortcut" onClick={() => openTab('shortcuts')}
          aria-label={`Change shortcut${ask?.label ? `, now ${ask.label}` : ''}`}
          className="press shrink-0 rounded-[13px] p-1.5 hover:bg-hover active:bg-press">
          {ask?.label
            ? <Kbd keys={ask.label} size="lg" className={conflict ? 'text-warn' : undefined} />
            : <span className="keycap h-9 rounded-[10px] px-3 text-warn">Set shortcut</span>}
        </button>
      </Tooltip>
    </Group>
    <Group>
      <ScreenAccess state={state} copy={SCREEN} unsaved={unsaved} onRequest={onAccess} />
      <MicAccess state={state} unsaved={unsaved} />
      <Row icon={Sparkles} title="Model" tone={!draft.api && !codexInstalled ? 'warn' : undefined}
        detail={<span className="block truncate">{draft.api ? `${state.providerDisplay} · ${draft.apiModel || 'No model'}`
          : codexInstalled ? `Codex · ${draft.codexModel}` : 'Codex CLI not found'}</span>}>
        <Button onClick={() => openTab('answers')} aria-label="Edit model">Edit</Button>
      </Row>
      <Row icon={Scan} title="Capture" detail={draft.display ? 'Everything on the display under the pointer' : 'Only the window in front'}>
        <Select label="Capture" testId="capture" value={draft.display ? 'display' : 'window'}
          onChange={value => choose({ display: value === 'display' })}
          options={[{ value: 'window', label: 'Active window' }, { value: 'display', label: 'Full display' }]} />
      </Row>
      {state.updatesConfigured && (
        <Row testId="updates" icon={Download} title="Updates"
          tone={state.availableUpdateVersion ? 'accent' : undefined}
          detail={state.availableUpdateVersion
            ? `v${state.appVersion} · v${state.availableUpdateVersion} available`
            : state.automaticUpdateChecks ? `v${state.appVersion} · Checks automatically` : `v${state.appVersion} · Manual checks`}>
          <Button variant={state.availableUpdateVersion ? 'tint' : 'soft'}
            disabled={!state.canCheckForUpdates} onClick={() => sendSettings({ type: 'checkForUpdates' })}>
            {state.availableUpdateVersion ? 'Install Update' : 'Check Now'}
          </Button>
        </Row>
      )}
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
    <Field label="Model" htmlFor="codex-model" detail={codexInstalled ? undefined : 'Codex CLI not found'}>
      <Input id="codex-model" value={model} onChange={event => setModel(event.target.value)} />
    </Field>
    <Field label="Reasoning" detail={catalogError ?? undefined}>
      <Select label="Reasoning" testId="effort" className="min-w-[132px]" value={draft.codexEffort}
        disabled={effortsLoading || !availableEfforts.length} onChange={codexEffort => choose({ codexEffort })}
        options={efforts.map(value => ({ value, label: EFFORTS[value], disabled: !availableEfforts.includes(value) }))} />
      {effortsLoading && <Spinner className="text-faint" />}
    </Field>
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
      </Field>
      <Field label="API key" htmlFor="api-key">
        <Input id="api-key" type="password" className="text-ellipsis" value={apiKey} onChange={event => onApiKey(event.target.value)}
          placeholder={hasStoredApiKey ? 'Saved in Keychain' : 'Enter key'} />
        <AlertDialog>
          <AlertDialogTrigger asChild><Button variant="danger" aria-label="Delete key" disabled={!hasStoredApiKey}>Delete</Button></AlertDialogTrigger>
          <AlertDialogContent title="Delete the saved key?" description="Slipglass removes it from Keychain. This endpoint stops working until you enter a new key.">
            <AlertDialogAction variant="dangerSolid" onClick={() => {
              onApiKey('')
              void sendSettings({ type: 'deleteApiKey' })
            }}>Delete Key</AlertDialogAction>
            <AlertDialogCancel>Cancel</AlertDialogCancel>
          </AlertDialogContent>
        </AlertDialog>
      </Field>
      <Field label="Model" htmlFor="api-model">
        <Input id="api-model" value={model} placeholder="Model ID" onChange={event => setModel(event.target.value)} />
      </Field>
    </Group>
    <Note>Quick and Research share this model. Research needs tool calling.</Note>
  </>
}

interface ProviderProps { state: SettingsState; apiKey: string; onApiKey: (key: string) => void }

// The provider and its fields, with room below for what each window adds.
export function Provider({ state, apiKey, onApiKey, children }: ProviderProps & { children: ReactNode }) {
  const { draft } = state
  return <Tabs value={draft.api ? 'api' : 'codex'} onValueChange={value => choose({ api: value === 'api' })}
    className="flex min-h-full flex-col gap-3">
    <TabsList aria-label="Provider" className="grid h-[30px] w-full shrink-0" count={2} index={draft.api ? 1 : 0}>
      <TabsTrigger value="codex" className="px-1">Codex subscription</TabsTrigger>
      <TabsTrigger value="api" className="px-1">Your own API</TabsTrigger>
    </TabsList>
    <TabsContent value="codex"><CodexFields state={state} /></TabsContent>
    <TabsContent value="api" className="space-y-2"><ApiFields state={state} apiKey={apiKey} onApiKey={onApiKey} /></TabsContent>
    {children}
  </Tabs>
}

export function Answers(props: ProviderProps) {
  const [instructions, setInstructions] = useSyncedText(props.state.draft.instructions, text => write({ instructions: text }))
  return <Provider {...props}>
    <Group className="flex min-h-[132px] flex-1 flex-col py-3">
      <label htmlFor="instructions" className="mb-1.5 font-[540]">Instructions</label>
      <Textarea id="instructions" className="flex-1" value={instructions} onChange={event => setInstructions(event.target.value)} />
    </Group>
  </Provider>
}

const FolderArt = () =>
  <svg viewBox="0 0 64 52" width="52" height="42" className="shrink-0" aria-hidden>
    <rect x="18" y="4" width="28" height="34" rx="3" fill="var(--color-float)" stroke="var(--color-edge)" />
    <path d="M24 12h16M24 18h12" stroke="var(--color-faint)" strokeWidth="2" strokeLinecap="round" opacity="0.6" />
    <path d="M5 17a4 4 0 0 1 4-4h12l5 5h29a4 4 0 0 1 4 4v3H5Z" fill="color-mix(in srgb, var(--color-solid) 62%, var(--color-sheet))" />
    <path d="M5 24h54v20a5 5 0 0 1-5 5H10a5 5 0 0 1-5-5Z" fill="var(--color-solid)" />
  </svg>

const addFolders = () => { void sendSettings({ type: 'addCourseFolders' }) }

function FolderRow({ folder: { id, name, detail, status } }: { folder: CourseFolderItem }) {
  const warn = status === 'unavailable' || status === 'empty'
  return <li className="flex min-h-[46px] items-center gap-3 border-t border-line py-1.5" data-testid="course-folder-item" data-status={status}>
    <span className="grid size-[17px] shrink-0 place-items-center">
      {status === 'indexing' ? <Spinner size={16} className="text-accent" />
        : warn ? <CircleAlert size={17} strokeWidth={1.75} className="text-warn" aria-hidden />
        : <Folder size={17} strokeWidth={1.75} className="text-accent" aria-hidden />}
    </span>
    <div className="min-w-0 flex-1">
      <div className="truncate font-[540]">{name}</div>
      <div className={cn('truncate text-sm tabular-nums', warn ? 'text-warn' : 'text-soft')}>{detail}</div>
    </div>
    <IconButton dense icon={X} label="Remove" aria-label={`Remove folder ${name}`} className="-mr-1.5"
      onClick={() => sendSettings({ type: 'removeCourseFolder', id })} />
  </li>
}

const SUMMARY = { idle: 'text-soft', indexing: 'text-soft', ready: 'text-accent-ink', partial: 'text-warn', error: 'text-warn' }

export function ResearchTab({ state }: { state: SettingsState }) {
  const { draft: { researchFolders: folders }, researchIndexStatus: status, researchIndexSummary: summary } = state
  const indexing = status === 'indexing'
  return <div className="space-y-3">
    {!folders.length ? <Group testId="course-folder" className="flex flex-col items-center px-6 pt-6 pb-5 text-center">
      <FolderArt />
      <h2 className="mt-2.5 text-lg font-[620] tracking-[-0.01em]">Research folders</h2>
      <p className="mt-0.5 max-w-[300px] text-pretty text-soft">Add folders of PDFs, Markdown or text files, and Research can look things up in them.</p>
      <Button variant="primary" size="lg" className="mt-4" onClick={addFolders}>Add Folder…</Button>
    </Group> : <Group testId="course-folder">
      <div className="flex min-h-[56px] items-center gap-3 py-2">
        <div className="min-w-0 flex-1">
          <h2 className="truncate font-[620]">Research folders</h2>
          <div role="status" data-testid="index-summary" className={cn('flex min-h-4 items-center gap-1.5 text-sm tabular-nums', SUMMARY[status])}>
            {indexing && <Spinner size={12} className="text-accent" />}
            <span className="min-w-0 text-pretty">{summary}</span>
          </div>
        </div>
        <div className="flex shrink-0 items-center gap-1">
          <IconButton icon={RotateCw} iconClass="size-[15px]" label="Index again" disabled={indexing}
            onClick={() => sendSettings({ type: 'reindexCourseFolders' })} />
          <Button onClick={addFolders}>Add Folder…</Button>
        </div>
      </div>
      <ul aria-label="Research folders">{folders.map(folder => <FolderRow key={folder.id} folder={folder} />)}</ul>
    </Group>}
    <Note>Slipglass indexes these folders in the background on this Mac, so Research opens ready to use. It can search and run scripts
      across all of them together. Quick doesn’t use these folders.</Note>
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
  const compact = (item.label.match(/[⌃⌥⇧⌘]/g)?.length ?? 0) >= 3
  return <div data-recorder={item.name} className={cn('press relative flex h-[38px] min-w-[122px] shrink-0 items-center rounded-[11px]',
    item.recording ? 'bg-accent-fill shadow-[inset_0_0_0_1.5px_var(--color-accent)]'
      : item.unavailable ? 'bg-well shadow-[inset_0_0_0_1px_var(--color-warn)]' : 'bg-well shadow-rim')}>
    <button type="button" aria-label={item.recording ? `Recording a shortcut for ${name}. Press Escape to cancel`
        : `${name}: ${item.label || 'no shortcut'}. Change`} aria-pressed={item.recording}
      className="press flex h-full flex-1 items-center justify-center rounded-[11px] px-1 hover:bg-hover active:bg-press"
      onClick={() => sendSettings(item.recording ? { type: 'cancelShortcutRecord' } : { type: 'beginShortcutRecord', name: item.name })}>
      {item.recording ? <span className="whitespace-nowrap text-accent-ink">Press keys</span>
        : item.label ? <Kbd keys={item.label} size={compact ? 'sm' : 'md'} className={cn(!compact && 'h-6 min-w-6 rounded-[7px] text-[13px]',
          item.unavailable ? 'text-warn' : item.tested && 'bg-solid text-on-solid')} />
        : <span className="text-soft">Record</span>}
    </button>
    {(item.recording || item.label) && <button type="button"
      aria-label={item.recording ? 'Cancel recording' : `Clear shortcut for ${name}`}
      className="press mr-1.5 grid size-6 shrink-0 place-items-center rounded-[8px] text-faint hover:bg-hover hover:text-ink active:bg-press"
      onClick={() => sendSettings(item.recording ? { type: 'cancelShortcutRecord' } : { type: 'clearShortcut', name: item.name })}>
      <X size={13} strokeWidth={1.75} aria-hidden />
    </button>}
  </div>
}

const SHORTCUTS = [
  { name: 'askScreen', title: 'Capture or send pages', icon: Scan },
  { name: 'collectPage', title: 'Add a page', icon: Layers },
  { name: 'askRegion', title: 'Select an area', icon: Crop },
  { name: 'askCall', title: 'Record call or system audio', icon: AudioLines },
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
  return <div className="space-y-3">
    <Group>
      {SHORTCUTS.map(({ name, title, icon }) => {
        const item = slot(state, name)
        if (!item) return null
        const { detail, tone } = shortcutStatus(item)
        return <Row key={name} icon={icon} title={title} tone={tone} detail={<>
          <span role="status">{detail}</span>
          {item.unavailable && item.alternateLabel && !item.recording && <Button size="sm" className="mt-1.5 flex"
            aria-label={`Use ${item.alternateLabel} for ${title}`} onClick={() => sendSettings({ type: 'replaceShortcut', name })}>
            Use {item.alternateLabel}
          </Button>}
        </>}>
          <Recorder item={item} name={title} />
        </Row>
      })}
    </Group>
    {state.hasUnavailableShortcuts && <div className="flex items-center gap-2 px-3.5 text-sm text-warn">
      <span className="min-w-0 flex-1">Another app may be holding a shortcut. Quit it and try again.</span>
      <Button size="sm" onClick={() => sendSettings({ type: 'retryShortcuts' })}>Retry</Button>
    </div>}
    <Note>For call or system audio, tap to start and stop, or hold to record. {state.providerDisplay} transcribes it.</Note>
  </div>
}

// What each mode does to the extra window mask, in the words the app's own prompt uses.
const MODES: Record<SharingMode, string> = {
  manual: 'The extra window mask stays on. Turn on Zoom Mode from the menu bar icon when you need it.',
  zoom: 'The extra mask is off while Zoom is open. Other apps may then capture Slipglass.',
  always: 'The extra mask stays off, also for sharing from a browser. Other apps may capture Slipglass.',
}

export function Sharing({ state }: { state: SettingsState }) {
  const { draft } = state
  return <div className="space-y-3">
    <Group>
      <Row icon={MonitorUp} title="Screen sharing">
        <Select<SharingMode> label="Screen sharing" testId="sharing" value={draft.sharingMode}
          onChange={sharingMode => choose({ sharingMode })} options={[
            { value: 'manual', label: 'Manual' }, { value: 'zoom', label: 'While Zoom is open' }, { value: 'always', label: 'Always' },
          ]} />
      </Row>
      <p className="-mt-1 pb-2.5 pl-[29px] text-sm text-pretty text-soft">{MODES[draft.sharingMode]}</p>
    </Group>
    <Note>In Zoom, turn on “Use Mac System Picker for screen sharing”. Some screen recorders can still capture the panel.</Note>
    <Group>
      <Row icon={PanelTop} title="Menu bar icon" detail={draft.menuIcon === 'always' ? undefined : 'Open Settings from the panel or Applications'}>
        <Select<MenuIconVisibility> label="Menu bar icon" testId="menu-icon" value={draft.menuIcon}
          onChange={menuIcon => choose({ menuIcon })} options={[
            { value: 'always', label: 'Always' }, { value: 'outsideZoom', label: 'Hide during Zoom' }, { value: 'never', label: 'Never' },
          ]} />
      </Row>
      <Row icon={AudioLines} title="Call audio from">
        <Select<CallSourceId> label="Call audio" testId="call-source" className="max-w-[190px]" value={draft.source}
          onChange={source => choose({ source })} options={state.audioSources.map(({ id, label }) => ({ value: id, label }))} />
      </Row>
      {/* Room for both lines in either case, so a new source does not move what follows. */}
      <p className="-mt-1 min-h-[42px] pb-2.5 pl-[29px] text-sm text-pretty text-soft">{draft.source === 'system'
        ? 'Captures audio from any app or browser — Zoom, Discord, Telegram, Teams, Safari, Chrome, and more.'
        : 'Captures audio only from this app while it is open.'}</p>
    </Group>
    <Button variant="danger" onClick={() => sendSettings({ type: 'quitApp' })}>Quit Slipglass</Button>
  </div>
}
