import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react'
import { quickReply, quickThread, researchReply, researchThread, type Attachment, type Turn } from './content'

export type Pane = 'quick' | 'research'
export type Effort = 'low' | 'medium' | 'high' | 'xhigh' | 'max'
export type Shield = 'always' | 'zoom' | 'off'
export type ShortcutId = 'capture' | 'call' | 'toggle'

export const EFFORTS: { value: Effort; label: string }[] = [
  { value: 'low', label: 'Low' }, { value: 'medium', label: 'Medium' }, { value: 'high', label: 'High' },
  { value: 'xhigh', label: 'Extra high' }, { value: 'max', label: 'Max' },
]
export const MODELS = ['gpt-6.3-astra', 'gpt-6.3-mini']

export interface Config {
  provider: 'codex' | 'api'
  model: string
  effort: Effort
  webSearch: boolean
  apiBase: string
  apiModel: string
  shield: Shield
  callApp: 'Discord' | 'Zoom'
  askConsent: boolean
  folder: string | null
  instructions: string
  shortcuts: Record<ShortcutId, string[]>
}

export const DEFAULT_SHORTCUTS: Record<ShortcutId, string[]> = { capture: ['⌥', 'A'], call: ['⌥', 'S'], toggle: ['⌥', 'Z'] }

export const defaultConfig = (): Config => ({
  provider: 'codex', model: MODELS[0], effort: 'high', webSearch: true,
  apiBase: 'https://api.openai.com/v1', apiModel: 'gpt-6.3-astra',
  shield: 'always', callApp: 'Discord', askConsent: true, folder: 'Statistics',
  instructions: 'Reply in the language of the question. Give a short answer first, then the necessary steps.',
  shortcuts: DEFAULT_SHORTCUTS,
})

export const activeModel = (config: Config) => (config.provider === 'api' ? config.apiModel : config.model) || 'No model'
export const shortModel = (config: Config) => activeModel(config).split(/[-/]/).pop()!
export const shieldLabel = (shield: Shield) =>
  ({ always: 'Shield active', zoom: 'Shield on with Zoom', off: 'Shield off' })[shield]

// Two independent threads. Each answers one question at a time.
export function useSession(onNote: (text: string) => void) {
  const [threads, setThreads] = useState<Record<Pane, Turn[]>>(() => ({ quick: quickThread(), research: researchThread() }))
  const [elapsed, setElapsed] = useState<Record<Pane, number | null>>({ quick: null, research: 0.8 })
  const timers = useRef(new Map<Pane, ReturnType<typeof setTimeout>>())
  const nextId = useRef(10)
  const threadsRef = useRef(threads)
  threadsRef.current = threads

  useEffect(() => {
    const pending = timers.current
    return () => pending.forEach(clearTimeout)
  }, [])

  const patch = useCallback((pane: Pane, id: number, change: (turn: Turn) => Turn) =>
    setThreads(all => ({ ...all, [pane]: all[pane].map(turn => turn.id === id ? change(turn) : turn) })), [])

  const answer = useCallback((pane: Pane, turn: Turn) => {
    clearTimeout(timers.current.get(pane))
    const started = performance.now()
    timers.current.set(pane, setTimeout(() => {
      timers.current.delete(pane)
      const reply = pane === 'quick' ? quickReply(turn) : researchReply(turn)
      patch(pane, turn.id, current => ({
        ...current, state: 'done', versions: [...current.versions, reply], selected: current.versions.length,
      }))
      setElapsed(all => ({ ...all, [pane]: (performance.now() - started) / 1000 }))
      onNote('Sample answer. The prototype has no model connected.')
    }, pane === 'quick' ? 1100 : 1500))
  }, [onNote, patch])

  const busy = (pane: Pane) => threads[pane].some(turn => turn.state === 'working')

  const ask = useCallback((pane: Pane, text: string, extra: { image?: Attachment; audio?: string } = {}, fresh = false) => {
    if (!fresh && threadsRef.current[pane].some(turn => turn.state === 'working')) return
    const turn: Turn = { id: nextId.current++, text, ...extra, versions: [], selected: 0, state: 'working' }
    setThreads(all => ({ ...all, [pane]: fresh ? [turn] : [...all[pane], turn] }))
    answer(pane, turn)
  }, [answer])

  const revise = useCallback((pane: Pane, turn: Turn, text: string) => {
    const next: Turn = { ...turn, text, state: 'working' }
    patch(pane, turn.id, () => next)
    answer(pane, next)
  }, [answer, patch])

  const stop = useCallback((pane: Pane) => {
    clearTimeout(timers.current.get(pane))
    timers.current.delete(pane)
    setThreads(all => ({
      ...all,
      [pane]: all[pane].map(turn => turn.state !== 'working' ? turn
        : { ...turn, state: turn.versions.length ? 'done' : 'stopped' }),
    }))
  }, [])

  const select = useCallback((pane: Pane, id: number, selected: number) =>
    patch(pane, id, turn => ({ ...turn, selected })), [patch])

  const reset = useCallback(() => {
    timers.current.forEach(clearTimeout)
    timers.current.clear()
    setThreads({ quick: [], research: [] })
    setElapsed({ quick: null, research: null })
  }, [])

  const restore = useCallback(() => {
    timers.current.forEach(clearTimeout)
    timers.current.clear()
    setThreads({ quick: quickThread(), research: researchThread() })
  }, [])

  return useMemo(() => ({ threads, elapsed, busy, ask, revise, stop, select, reset, restore }),
    // `busy` reads `threads`, which is already listed.
    [threads, elapsed, ask, revise, stop, select, reset, restore])
}

export type Session = ReturnType<typeof useSession>

export type CommandId = 'capture' | 'paste' | 'call' | 'folder' | 'dictate' | 'new' | 'settings' | 'recent-roots' | 'recent-check'

export interface Draft { text: string; image: Attachment | null }

export interface AppContext {
  config: Config
  update: (patch: Partial<Config>) => void
  session: Session
  draft: Draft
  setDraft: (patch: Partial<Draft>) => void
  run: (command: CommandId) => void
  note: (text: string) => void
  // Menus render inside the window, the way they do in the real overlay.
  root: HTMLElement | null
}

const Context = createContext<AppContext | null>(null)
export const AppProvider = Context.Provider
export const useApp = () => useContext(Context)!

export function useCopied(note: (text: string) => void) {
  const [copied, setCopied] = useState(false)
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined)
  useEffect(() => () => clearTimeout(timer.current), [])
  const copy = async (text: string) => {
    try {
      await navigator.clipboard.writeText(text)
      setCopied(true)
      clearTimeout(timer.current)
      timer.current = setTimeout(() => setCopied(false), 1200)
    } catch {
      note('The browser blocked copying. Open the page over HTTPS or localhost.')
    }
  }
  return [copied, copy] as const
}
