import type { FolderStatus, SettingsCommand, SettingsState, ShortcutName, ShortcutSlot } from '../bridge/types'
import { LIBRARY, folderItem, settings, totals } from './fixtures'

const host = (base: string) => { try { return new URL(base).host } catch { return 'API' } }

// Plays the Swift side of Settings, including the key monitor that records shortcuts.
export class MockSettings {
  private state: SettingsState = structuredClone(settings)
  private keys = new Set([settings.draft.base])
  private catalog?: ReturnType<typeof setTimeout>
  private indexer?: ReturnType<typeof setTimeout>

  constructor(private step: string, private notify: (event: string) => void) {}

  start() {
    const tabs = { overview: 'overview', answers: 'answers', api: 'answers', research: 'research', shortcuts: 'shortcuts', conflict: 'shortcuts',
      sharing: 'sharing', access: 'overview',
      'folders-empty': 'research', 'folders-indexing': 'research', 'folders-partial': 'research' } as const
    this.state.activeTab = tabs[this.step as keyof typeof tabs] ?? 'overview'
    if (this.step === 'api') Object.assign(this.state.draft, { api: true })
    if (this.step === 'access') Object.assign(this.state, { screenAllowed: false, screenCaptureStatus: 'idle', micStatus: 'notDetermined' })
    if (this.step.startsWith('setup')) this.setup()
    if (this.step === 'conflict') this.slot('askScreen', { unavailable: true })
    if (this.step === 'shortcuts') this.slot('askScreen', { tested: true })
    if (this.step === 'folders-empty') this.state.draft.researchFolders = []
    if (this.step === 'folders-partial') {
      this.state.draft.researchFolders = [folderItem('stats'), folderItem('labs', 'unavailable'), folderItem('notes', 'empty')]
    }
    if (this.step === 'folders-indexing') this.index(['stats', 'algebra', 'labs'], 60_000)
    window.addEventListener('keydown', this.capture, true)
    this.push()
  }

  private setup() {
    Object.assign(this.state, { mode: 'onboarding', screenAllowed: false, screenCaptureStatus: 'idle', micStatus: 'notDetermined' })
    if (this.step === 'setup-waiting') this.state.screenRequested = true
    if (this.step === 'setup-mic') Object.assign(this.state, { screenAllowed: true, screenCaptureStatus: 'verified', micStatus: 'denied' })
    if (this.step === 'setup-provider' || this.step === 'setup-api') {
      Object.assign(this.state, { onboardingStep: 'provider', screenAllowed: true, screenCaptureStatus: 'verified', micStatus: 'allowed' })
    }
    if (this.step === 'setup-api') Object.assign(this.state.draft, { api: true, base: 'https://llm.example.com/v1' })
  }

  // The provider cannot work without a key, whichever window saves it.
  private storeKey(key: string) {
    const { draft, hasStoredApiKey } = this.state
    if (draft.api && !key && !hasStoredApiKey) {
      Object.assign(this.state, { statusMessage: 'Enter the key for this API endpoint.', statusIsError: true })
      return false
    }
    if (key) this.keys.add(draft.base.trim())
    Object.assign(this.state, { hasUnsavedChanges: false, statusMessage: null, statusIsError: false })
    return true
  }

  private slot(name: ShortcutName, patch: Partial<ShortcutSlot>) {
    this.state.shortcuts = this.state.shortcuts.map(item => item.name === name ? { ...item, ...patch } : item)
  }

  private push() {
    const { draft, shortcuts } = this.state
    this.state.version++
    this.state.providerDisplay = draft.api ? host(draft.base) : 'Codex'
    this.state.hasStoredApiKey = this.keys.has(draft.base.trim())
    this.summarize()
    this.state.hasUnavailableShortcuts = shortcuts.some(item => item.unavailable)
    window.slipglassSettings?.setState(structuredClone(this.state))
  }

  private summarize() {
    const folders = this.state.draft.researchFolders
    const has = (...wanted: FolderStatus[]) => folders.filter(item => wanted.includes(item.status)).length
    const missing = has('unavailable', 'empty')
    const [status, summary] = !folders.length ? ['idle', ''] as const
      : has('indexing') ? ['indexing', `Indexing ${folders.length - has('indexing') + 1} of ${folders.length}…`] as const
      : missing === folders.length ? ['error', 'No folder can be read'] as const
      : missing ? ['partial', `${folders.length - missing} of ${folders.length} ready · ${totals(folders)}`] as const
      : ['ready', `Ready · ${totals(folders)}`] as const
    Object.assign(this.state, { researchIndexStatus: status, researchIndexSummary: summary })
  }

  // The listed folders go through the indexer one at a time.
  private index(ids: string[], pace = 900) {
    clearTimeout(this.indexer)
    const set = (id: string, status: FolderStatus) => {
      const { draft } = this.state
      draft.researchFolders = draft.researchFolders.some(item => item.id === id)
        ? draft.researchFolders.map(item => item.id === id ? folderItem(id, status) : item) : [...draft.researchFolders, folderItem(id, status)]
    }
    for (const id of ids) set(id, 'indexing')
    const next = () => {
      const waiting = this.state.draft.researchFolders.find(item => item.status === 'indexing')
      if (!waiting) return
      set(waiting.id, 'ready')
      this.push()
      this.indexer = setTimeout(next, pace)
    }
    this.indexer = setTimeout(next, pace)
  }

  private capture = (event: KeyboardEvent) => {
    const recording = this.state.shortcuts.find(item => item.recording)
    const flags = (event.ctrlKey ? '⌃' : '') + (event.altKey ? '⌥' : '') + (event.shiftKey ? '⇧' : '') + (event.metaKey ? '⌘' : '')
    const key = event.code.replace(/^(Key|Digit)/, '').toUpperCase()
    const label = flags + key
    if (!recording) {
      const pressed = this.state.shortcuts.find(item => item.label === label && !item.unavailable)
      if (!pressed || !flags) return
      event.preventDefault()
      event.stopImmediatePropagation()
      this.state.shortcuts = this.state.shortcuts.map(item => ({ ...item, tested: item === pressed }))
      this.state.activeTab = 'shortcuts'
      return this.push()
    }
    if (event.key === 'Escape' || ['Shift', 'Control', 'Alt', 'Meta'].includes(event.key)) return
    event.preventDefault()
    event.stopImmediatePropagation()
    const taken = this.state.shortcuts.some(item => item !== recording && item.label === label)
    const problem = !/[⌃⌥⌘]/.test(flags) ? 'Include Command, Option, or Control.' : taken ? 'Slipglass already uses this shortcut.' : null
    this.slot(recording.name, problem ? { validationError: problem }
      : { label, recording: false, unavailable: false, tested: false, validationError: null, alternateLabel: null })
    this.push()
  }

  private stopRecording() {
    this.state.shortcuts = this.state.shortcuts.map(item => ({ ...item, recording: false, validationError: null }))
  }

  handle = async (command: SettingsCommand): Promise<unknown> => {
    await new Promise(resolve => setTimeout(resolve, 12))
    const { state } = this
    if ('seq' in command && command.seq !== undefined) state.appliedSeq = command.seq
    switch (command.type) {
      case 'windowDrag':
      case 'setDragRegions': return true
      case 'close': this.notify('Settings closed.'); return true
      case 'setTab':
        this.stopRecording()
        state.activeTab = command.tab
        break
      case 'updateDraft': {
        const modelChanged = command.patch.codexModel !== undefined && command.patch.codexModel !== state.draft.codexModel
        Object.assign(state.draft, command.patch)
        state.hasUnsavedChanges = true
        Object.assign(state, { statusMessage: null, statusIsError: false })
        if (modelChanged) this.loadCatalog()
        break
      }
      case 'deleteApiKey':
        this.keys.delete(state.draft.base.trim())
        Object.assign(state, { statusMessage: 'Key deleted.', statusIsError: false })
        break
      case 'addCourseFolders': {
        const next = LIBRARY.find(({ id }) => !state.draft.researchFolders.some(item => item.id === id))
        if (!next) this.notify('The demo has no more folders to add.')
        else {
          this.index([next.id])
          state.hasUnsavedChanges = true
        }
        break
      }
      case 'removeCourseFolder':
        state.draft.researchFolders = state.draft.researchFolders.filter(item => item.id !== command.id)
        state.hasUnsavedChanges = true
        break
      case 'reindexCourseFolders': this.index(state.draft.researchFolders.map(item => item.id)); break
      case 'beginShortcutRecord': this.stopRecording(); this.slot(command.name, { recording: true, tested: false }); break
      case 'cancelShortcutRecord': this.stopRecording(); break
      case 'clearShortcut': this.slot(command.name, { label: '', unavailable: false, tested: false, recording: false }); break
      case 'replaceShortcut': {
        const item = state.shortcuts.find(entry => entry.name === command.name)!
        this.slot(command.name, { label: item.alternateLabel ?? item.label, unavailable: false, alternateLabel: null, tested: false })
        break
      }
      case 'retryShortcuts': state.shortcuts = state.shortcuts.map(item => ({ ...item, unavailable: false })); break
      case 'requestScreenAccess':
        Object.assign(
          state,
          state.screenAllowed
            ? { screenCaptureStatus: 'verified' }
            : state.screenRequested
              ? { screenAllowed: true, screenCaptureStatus: 'verified' }
              : { screenRequested: true },
        )
        break
      case 'requestMicAccess': state.micStatus = 'allowed'; break
      case 'relaunchApp':
        Object.assign(state, { screenAllowed: true, screenCaptureStatus: 'verified' })
        this.notify('Slipglass restarted and opened here again.')
        break
      case 'checkForUpdates':
        this.notify('Slipglass is up to date.')
        return true
      case 'setOnboardingStep': Object.assign(state, { onboardingStep: command.step, statusMessage: null, statusIsError: false }); break
      case 'openFullSettings':
        Object.assign(state, { mode: 'settings', activeTab: command.tab ?? 'overview', statusMessage: null, statusIsError: false })
        break
      case 'completeOnboarding': {
        const done = this.storeKey(command.apiKeyInput)
        if (!done) state.onboardingStep = 'provider'
        this.push()
        if (done) this.notify('Setup finished. The Quick panel would open here.')
        return done
      }
      case 'save': {
        const done = this.storeKey(command.apiKeyInput)
        if (!done) state.activeTab = 'answers'
        else if (command.requestAccess) state.screenRequested = true
        this.push()
        if (done) this.notify('Saved. The Settings window would close here.')
        return done
      }
      case 'quitApp': this.notify('Slipglass would quit here.'); return true
    }
    this.push()
    return true
  }

  private loadCatalog() {
    clearTimeout(this.catalog)
    Object.assign(this.state, { effortsLoading: true, availableEfforts: [], catalogError: null })
    this.catalog = setTimeout(() => {
      const known = /^gpt-/.test(this.state.draft.codexModel)
      Object.assign(this.state, {
        effortsLoading: false, availableEfforts: known ? settings.availableEfforts : [],
        catalogError: known ? null : 'Check the model name and Codex CLI sign-in.',
      })
      this.push()
    }, 900)
  }
}
