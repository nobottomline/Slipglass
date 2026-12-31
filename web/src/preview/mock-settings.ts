import type { SettingsCommand, SettingsState, ShortcutName, ShortcutSlot } from '../bridge/types'
import { settings } from './fixtures'

const host = (base: string) => { try { return new URL(base).host } catch { return 'API' } }

// Plays the Swift side of Settings, including the key monitor that records shortcuts.
export class MockSettings {
  private state: SettingsState = structuredClone(settings)
  private keys = new Set(['openrouter.ai'])
  private catalog?: ReturnType<typeof setTimeout>

  constructor(private step: string, private notify: (event: string) => void) {}

  start() {
    const tabs = { overview: 'overview', answers: 'answers', api: 'answers', research: 'research', shortcuts: 'shortcuts', conflict: 'shortcuts',
      sharing: 'sharing', access: 'overview' } as const
    this.state.activeTab = tabs[this.step as keyof typeof tabs] ?? 'overview'
    if (this.step === 'api') Object.assign(this.state.draft, { api: true, base: 'https://openrouter.ai/api/v1', apiModel: 'provider/model' })
    if (this.step === 'access') this.state.screenAllowed = false
    if (this.step === 'conflict') this.slot('askScreen', { unavailable: true })
    if (this.step === 'shortcuts') this.slot('askScreen', { tested: true })
    window.addEventListener('keydown', this.capture, true)
    this.push()
  }

  private slot(name: ShortcutName, patch: Partial<ShortcutSlot>) {
    this.state.shortcuts = this.state.shortcuts.map(item => item.name === name ? { ...item, ...patch } : item)
  }

  private push() {
    const { draft, shortcuts } = this.state
    this.state.version++
    this.state.providerDisplay = draft.api ? host(draft.base) : 'Codex'
    this.state.hasStoredApiKey = draft.api && this.keys.has(host(draft.base))
    this.state.hasUnavailableShortcuts = shortcuts.some(item => item.unavailable)
    window.lumaSettings?.setState(structuredClone(this.state))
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
    const problem = !/[⌃⌥⌘]/.test(flags) ? 'Include Command, Option, or Control.' : taken ? 'LumaKey already uses this shortcut.' : null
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
    switch (command.type) {
      case 'windowDrag': return true
      case 'close': this.notify('Settings closed.'); return true
      case 'setTab':
        this.stopRecording()
        state.activeTab = command.tab
        break
      case 'updateDraft': {
        const modelChanged = command.patch.codexModel !== undefined && command.patch.codexModel !== state.draft.codexModel
        Object.assign(state.draft, command.patch)
        state.hasUnsavedChanges = true
        state.statusMessage = null
        if (modelChanged) this.loadCatalog()
        break
      }
      case 'setPresetOpenRouter': Object.assign(state.draft, { base: 'https://openrouter.ai/api/v1', apiModel: '' }); break
      case 'deleteApiKey':
        this.keys.delete(host(state.draft.base))
        Object.assign(state, { statusMessage: 'Key deleted.', statusIsError: false })
        break
      case 'chooseCourseFolder': state.draft.researchFolderName = state.draft.researchFolderName ? 'Linear Algebra' : 'Statistics'; break
      case 'removeCourseFolder': state.draft.researchFolderName = null; break
      case 'beginShortcutRecord': this.stopRecording(); this.slot(command.name, { recording: true, tested: false }); break
      case 'cancelShortcutRecord': this.stopRecording(); break
      case 'clearShortcut': this.slot(command.name, { label: '', unavailable: false, tested: false, recording: false }); break
      case 'replaceShortcut': {
        const item = state.shortcuts.find(entry => entry.name === command.name)!
        this.slot(command.name, { label: item.alternateLabel ?? item.label, unavailable: false, alternateLabel: null, tested: false })
        break
      }
      case 'retryShortcuts': state.shortcuts = state.shortcuts.map(item => ({ ...item, unavailable: false })); break
      case 'requestScreenAccess': Object.assign(state, state.screenRequested ? { screenAllowed: true } : { screenRequested: true }); break
      case 'save': {
        const { draft } = state
        if (draft.api && !command.apiKeyInput && !state.hasStoredApiKey) {
          Object.assign(state, { activeTab: 'answers', statusMessage: 'Enter the key for this API endpoint.', statusIsError: true })
          this.push()
          return false
        }
        if (command.apiKeyInput) this.keys.add(host(draft.base))
        if (command.requestAccess) state.screenRequested = true
        Object.assign(state, { hasUnsavedChanges: false, statusMessage: null, statusIsError: false })
        this.push()
        this.notify('Saved. The Settings window would close here.')
        return true
      }
      case 'quitApp': this.notify('LumaKey would quit here.'); return true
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
