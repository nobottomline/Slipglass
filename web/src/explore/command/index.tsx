import 'katex/dist/katex.min.css'
import './command.css'
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type KeyboardEvent } from 'react'
import type { ConceptMeta, ConceptProps } from '../types'
import { CAPTURED, PASTED } from './content'
import { Dock, Launcher } from './launcher'
import { Loupe } from './loupe'
import { Rail, type Mode, type Telemetry } from './rail'
import { Thread, type OpenDoc } from './readout'
import { Deck, clock, type DeckMode } from './recording'
import { Settings, pressedKeys, sameKeys } from './settings'
import { AppProvider, defaultConfig, useSession, type CommandId, type Config, type Draft, type Pane, type ShortcutId } from './state'

const TABS_BELOW = 660
const MIN_PANE = 280

function CommandApp({ screen, theme, width, height, onScreenChange, onNote }: ConceptProps) {
  const [root, setRoot] = useState<HTMLDivElement | null>(null)
  const [measured, setMeasured] = useState(width)
  const [config, setConfig] = useState(defaultConfig)
  const [draft, setDraftState] = useState<Draft>({ text: '', image: null })
  const [pane, setPane] = useState<Pane>('quick')
  const [solo, setSolo] = useState(false)
  const [ratio, setRatio] = useState(0.47)
  const [docs, setDocs] = useState<Record<Pane, OpenDoc | null>>({ quick: null, research: null })
  const [palette, setPalette] = useState(false)
  const [deckMode, setDeckMode] = useState<DeckMode>('call')
  const [deckStart, setDeckStart] = useState(14)
  const [recorded, setRecorded] = useState(14)
  const [saved, setSaved] = useState(false)
  const [hit, setHit] = useState<ShortcutId | null>(null)
  const launcherField = useRef<HTMLInputElement>(null)
  const dockField = useRef<HTMLTextAreaElement>(null)
  const bench = useRef<HTMLDivElement>(null)
  const returnTo = useRef<'empty' | 'quick' | 'split'>('quick')
  const savedTimer = useRef<ReturnType<typeof setTimeout>>(undefined)
  const hitTimer = useRef<ReturnType<typeof setTimeout>>(undefined)

  // The host passes new callbacks on every render. Keep ours stable.
  const noteRef = useRef(onNote)
  noteRef.current = onNote
  const note = useCallback((text: string) => noteRef.current(text), [])
  const session = useSession(note)

  useLayoutEffect(() => {
    if (!root) return
    const observer = new ResizeObserver(() => { if (root.clientWidth) setMeasured(root.clientWidth) })
    observer.observe(root)
    return () => observer.disconnect()
  }, [root])
  useEffect(() => () => { clearTimeout(savedTimer.current); clearTimeout(hitTimer.current) }, [])

  const mode: Mode = screen !== 'split' ? 'quick' : solo ? 'research' : 'split'
  const workbench = screen === 'quick' || screen === 'split'
  const tabs = mode === 'split' && measured < TABS_BELOW
  const target: Pane = mode === 'split' ? pane : mode === 'research' ? 'research' : 'quick'
  const busy = session.busy(target)
  const recordingNow = screen === 'recording' && deckMode !== 'consent'

  const first = useRef(true)
  useEffect(() => {
    if (screen !== 'split') setSolo(false)
    if (screen === 'empty' || screen === 'quick' || screen === 'split') returnTo.current = screen
    setPalette(false)
    if (first.current) { first.current = false; return }
    const activeHere = !!root && root.contains(document.activeElement)
    const soloMode = document.querySelectorAll('[data-testid^="concept-frame-"]').length <= 1
    if (!activeHere && !soloMode) return
    // Switching screens inside the window keeps the keyboard in the window.
    if (screen === 'quick' || screen === 'split') dockField.current?.focus({ preventScroll: true })
    else if (screen !== 'empty') root?.focus({ preventScroll: true })
  }, [screen])

  const update = useCallback((patch: Partial<Config>) => {
    setConfig(current => ({ ...current, ...patch }))
    setSaved(true)
    clearTimeout(savedTimer.current)
    savedTimer.current = setTimeout(() => setSaved(false), 1400)
  }, [])
  const setDraft = useCallback((patch: Partial<Draft>) => setDraftState(current => ({ ...current, ...patch })), [])
  const open = (where: Pane, doc: OpenDoc | null) => setDocs(current => ({ ...current, [where]: doc }))

  const focusField = () => (screen === 'empty' ? launcherField.current : dockField.current)?.focus({ preventScroll: true })
  const setMode = (next: Mode) => {
    setSolo(next === 'research')
    if (next !== 'split') setPane(next)
    onScreenChange(next === 'quick' ? 'quick' : 'split')
  }
  const ask = () => {
    const text = draft.text.trim()
    if (!text && !draft.image) return
    const fresh = screen === 'empty'
    if (!fresh && busy) return
    setDraft({ text: '', image: null })
    open(target, null)
    session.ask(target, text, { image: draft.image ?? undefined }, fresh)
    if (fresh) onScreenChange('quick')
    else dockField.current?.focus({ preventScroll: true })
  }
  const listen = (next: DeckMode) => {
    setDeckMode(next)
    setDeckStart(0)
    onScreenChange('recording')
  }

  const run = (command: CommandId) => {
    switch (command) {
      case 'capture':
        if (session.busy('quick')) return note('Wait for the current answer, or press Esc to stop it.')
        open('quick', null)
        session.ask('quick', 'Solve this', { image: CAPTURED }, screen === 'empty')
        if (mode === 'split') setPane('quick')
        if (!workbench || mode === 'research') onScreenChange('quick')
        return
      case 'paste':
        setDraft({ image: PASTED })
        focusField()
        return note('Added a sample screenshot. Press ⌘V to paste your own.')
      case 'call': return listen(config.askConsent ? 'consent' : 'call')
      case 'dictate': return listen('dictation')
      case 'folder':
        if (mode === 'split') setPane('research')
        else setMode('research')
        return focusField()
      case 'new':
        session.reset()
        setDocs({ quick: null, research: null })
        setDraft({ text: '', image: null })
        return onScreenChange('empty')
      case 'settings': return onScreenChange('settings')
      case 'recent-roots': session.restore(); return onScreenChange('quick')
      case 'recent-check': session.restore(); setPane('research'); return onScreenChange('split')
    }
  }
  const leaveDeck = () => onScreenChange(returnTo.current)
  const send = () => {
    if (deckMode === 'dictation') {
      setDraft({ text: 'What is the minimum of this function?' })
      note('Transcribed into your draft.')
      return onScreenChange(returnTo.current)
    }
    session.ask('quick', 'How many real roots does 2x² − 5x + 4 have?', { audio: clock(recorded) }, returnTo.current === 'empty')
    setPane('quick')
    onScreenChange(returnTo.current === 'split' && !solo ? 'split' : 'quick')
  }

  const onKeyDown = (event: KeyboardEvent) => {
    if (event.defaultPrevented || event.nativeEvent.isComposing) return
    const command = event.metaKey && !event.altKey && !event.ctrlKey && !event.shiftKey
    const keys = pressedKeys(event)
    const shortcut = (Object.keys(config.shortcuts) as ShortcutId[]).find(id => sameKeys(keys, config.shortcuts[id]))
    if (shortcut) {
      if (screen === 'settings') {
        // In Settings the shortcuts light up instead of firing, so they can be tested.
        setHit(shortcut)
        clearTimeout(hitTimer.current)
        hitTimer.current = setTimeout(() => setHit(null), 700)
      } else if (shortcut === 'toggle') note(`${config.shortcuts.toggle.join('')} hides LumaKey and brings it back.`)
      else if (screen === 'recording') { if (shortcut === 'call' && deckMode === 'call') send() }
      else run(shortcut === 'capture' ? 'capture' : 'call')
    } else if (command && event.code === 'KeyK' && workbench) {
      setPalette(!palette)
      dockField.current?.focus({ preventScroll: true })
    } else if (command && event.code === 'KeyR' && screen !== 'recording' && screen !== 'settings') run('folder')
    else if (command && event.code === 'KeyN' && screen !== 'recording') run('new')
    else if (command && event.code === 'Comma' && !recordingNow) onScreenChange(screen === 'settings' ? returnTo.current : 'settings')
    else if (event.key === 'Escape') {
      if (screen === 'recording') leaveDeck()
      else if (screen === 'settings') onScreenChange(returnTo.current)
      else if (workbench && busy) session.stop(target)
      else return
    } else if (event.key === 'Enter' && screen === 'recording' && !(event.target instanceof HTMLButtonElement)) {
      if (deckMode === 'consent') { setDeckStart(0); setDeckMode('call') } else send()
    } else return
    event.preventDefault()
  }

  const telemetry: Telemetry = screen === 'recording'
    ? deckMode === 'consent' ? { kind: 'ready', text: 'Not recording' } : { kind: 'recording', text: 'Recording' }
    : screen === 'settings' ? saved ? { kind: 'saved', text: 'Saved' } : { kind: 'ready', text: 'Saves automatically' }
      : workbench && busy ? { kind: 'working' }
        : { kind: 'ready', text: workbench && session.elapsed[target] ? `${session.elapsed[target]!.toFixed(1)} s` : 'Ready' }

  // One line under the rail: which pane has the keyboard, and whether it is working.
  const share = tabs ? 0.5 : ratio
  const signal: CSSProperties = mode !== 'split' ? { left: 0, right: 0 }
    : pane === 'quick' ? { left: 0, right: `${(1 - share) * 100}%` } : { left: `${share * 100}%`, right: 0 }

  const limit = (value: number) => {
    const edge = Math.min(0.5, MIN_PANE / measured)
    return Math.min(1 - edge, Math.max(edge, value))
  }
  const context = useMemo(() => ({ config, update, session, draft, setDraft, run, note, root }),
    // `run` closes over everything below.
    [config, update, session, draft, screen, mode, root, solo])

  const renderPane = (where: Pane) => {
    const hidden = mode === 'split' ? tabs && pane !== where : target !== where
    return <section key={where} className="pane" hidden={hidden} aria-label={where === 'quick' ? 'Quick' : 'Research'}
      style={mode === 'split' && !tabs ? { flex: `0 0 ${(where === 'quick' ? ratio : 1 - ratio) * 100}%` } : undefined}
      onPointerDown={() => setPane(where)} onFocus={() => setPane(where)}>
      <Thread pane={where} onOpen={doc => open(where, doc)} />
      {docs[where] && <Loupe open={docs[where]} onClose={() => open(where, null)} />}
    </section>
  }

  return <AppProvider value={context}>
    <div ref={setRoot} className="concept-command" data-theme={theme} tabIndex={-1} style={{ width, height }} onKeyDown={onKeyDown}
      onPaste={event => {
        const file = [...event.clipboardData.files].find(item => item.type.startsWith('image/'))
        if (!file || !(workbench || screen === 'empty')) return
        event.preventDefault()
        const reader = new FileReader()
        reader.onload = () => { setDraft({ image: { label: 'Screenshot', doc: { src: String(reader.result) } } }); focusField() }
        reader.readAsDataURL(file)
      }}>
      <div className="window">
        <Rail mode={mode} settings={screen === 'settings'} locked={recordingNow} telemetry={telemetry} onMode={setMode} onNew={() => run('new')}
          onSettings={() => onScreenChange(screen === 'settings' ? returnTo.current : 'settings')}
          onHide={() => note(`${config.shortcuts.toggle.join('')} hides LumaKey and brings it back.`)} />
        {screen === 'empty' && <Launcher field={launcherField} onAsk={ask} onShield={() => onScreenChange('settings')} />}
        {screen === 'recording' && <Deck key={deckMode} width={measured} mode={deckMode} start={deckMode === 'consent' ? 0 : deckStart}
          onMode={next => { setDeckStart(0); setDeckMode(next) }} onElapsed={setRecorded} onCancel={leaveDeck} onSend={send} />}
        {screen === 'settings' && <Settings hit={hit} />}
        {/* Kept mounted, so scroll, zoom and open pages survive a trip to Settings. */}
        <div className="workbench" hidden={!workbench}>
          <span className="signal" style={signal} data-busy={busy || undefined} data-on={mode === 'split' || undefined} aria-hidden />
          {tabs && <div className="pane-tabs" role="tablist" aria-label="Panes">
            {(['quick', 'research'] as const).map(item => <button key={item} type="button" role="tab" aria-selected={pane === item}
              onClick={() => setPane(item)}>{item === 'quick' ? 'Quick' : 'Research'}</button>)}
          </div>}
          <div className="bench" ref={bench}>
            {renderPane('quick')}
            {mode === 'split' && !tabs && <div className="splitter" role="separator" tabIndex={0} aria-orientation="vertical" aria-label="Resize panes"
              aria-valuenow={Math.round(ratio * 100)} aria-valuemin={Math.round(limit(0) * 100)} aria-valuemax={Math.round(limit(1) * 100)}
              style={{ left: `${ratio * 100}%` }} onDoubleClick={() => setRatio(0.47)}
              onPointerDown={event => { if (!event.button) event.currentTarget.setPointerCapture(event.pointerId) }}
              onPointerMove={event => {
                if (!event.currentTarget.hasPointerCapture(event.pointerId)) return
                const rect = bench.current!.getBoundingClientRect()
                setRatio(limit((event.clientX - rect.left) / rect.width))
              }}
              onKeyDown={event => {
                if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return
                event.preventDefault()
                setRatio(limit(ratio + (event.key === 'ArrowLeft' ? -0.02 : 0.02)))
              }} />}
            {renderPane('research')}
          </div>
          <Dock field={dockField} target={target} split={mode === 'split' && !tabs} busy={busy} palette={palette} onPalette={setPalette}
            onTarget={() => { setPane(pane === 'quick' ? 'research' : 'quick'); dockField.current?.focus({ preventScroll: true }) }}
            onAsk={ask} onStop={() => { session.stop(target); dockField.current?.focus({ preventScroll: true }) }} />
        </div>
      </div>
    </div>
  </AppProvider>
}

export const commandConcept: ConceptMeta = {
  id: 'command',
  name: 'Command',
  tagline: 'A keyboard instrument that answers',
  summary: 'One 36px rail runs the whole window. You start from a command line, read the result before the working, and check it against the source page in the next pane.',
  highlights: [
    'Starts as a launcher: type a question or run a capture without leaving the keyboard',
    'The final answer sits in its own readout, with the derivation set as a ledger below it',
    'One signal line shows which pane has focus, when it is working, and how long you have recorded',
    'One command dock serves both panes, so Split never repeats a header or an input',
    'Citations open the source page beside the answer, with zoom and a text view',
  ],
  Component: CommandApp,
}
