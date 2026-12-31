import './canvas.css'
import * as Menu from '@radix-ui/react-dropdown-menu'
import { ChevronDown, PanelRight, Settings2, ShieldCheck, SquarePen, X } from 'lucide-react'
import { useCallback, useEffect, useRef, useState } from 'react'
import type { ConceptMeta, ConceptProps } from '../types'
import { Composer, type Target } from './composer'
import {
  CALL_QUESTION, CAPTURES, DICTATED, METHODS, ledgerReply, reply, startEntries, startNotes,
  type Answer, type Entry, type Note, type Shot,
} from './content'
import { Choices, IconAction, MenuPanel, Segments, Surface } from './controls'
import { Ledger } from './ledger'
import { Ribbon, type Audio } from './ribbon'
import { Settings } from './settings'
import { Sheet, type MarkLink } from './sheet'
import { Viewfinder } from './viewfinder'

const NARROW = 660
const MODELS = ['gpt-6.3-astra', 'Custom API'].map(value => ({ value, label: value }))
const EFFORTS = ['Low', 'Medium', 'High', 'Extra high', 'Max'].map(value => ({ value, label: value }))

function CanvasConcept({ screen, theme, width, height, onScreenChange, onNote }: ConceptProps) {
  const [surface, setSurface] = useState<HTMLElement | null>(null)
  const [entries, setEntries] = useState<Entry[]>(startEntries)
  const [notes, setNotes] = useState<Note[]>(startNotes)
  const [draft, setDraft] = useState('')
  const [shots, setShots] = useState<Shot[]>([])
  const [audio, setAudio] = useState<Audio | null>(screen === 'recording' ? 'call' : null)
  const [take, setTake] = useState(0)
  const [sample, setSample] = useState(true)
  const [pane, setPane] = useState<Target>('sheet')
  const [target, setTarget] = useState<Target>('sheet')
  const [active, setActive] = useState<string | null>(null)
  const [focus, setFocus] = useState<{ mark: string; turn: number } | null>(null)
  const [model, setModel] = useState(MODELS[0].value)
  const [effort, setEffort] = useState('High')
  const [allowed, setAllowed] = useState(false)
  const [taken, setTaken] = useState<Shot | null>(null)
  const nextId = useRef(10)

  const split = screen === 'split'
  const empty = screen === 'empty'
  const narrow = width < NARROW
  // A narrow split shows one page at a time, so the line always writes on the page in view.
  const writing: Target = !split ? 'sheet' : narrow ? pane : target

  useEffect(() => {
    setAudio(screen === 'recording' ? 'call' : null)
    setSample(true)
    setTake(value => value + 1)
    setTaken(null)
    setActive(null)
  }, [screen])

  // One timer writes the answer, a block at a time.
  const working = entries.find(entry => entry.state === 'working')
  useEffect(() => {
    if (!working) return
    const total = working.versions[working.selected].blocks.length + 1
    const timer = setTimeout(() => setEntries(list => list.map(entry => entry.id !== working.id ? entry
      : entry.shown + 1 >= total ? { ...entry, shown: total, state: 'done' } : { ...entry, shown: entry.shown + 1 })),
    working.shown === 0 ? 1000 : 280)
    return () => clearTimeout(timer)
  }, [working])

  const checking = notes.find(note => note.working)
  useEffect(() => {
    if (!checking) return
    const timer = setTimeout(() => setNotes(list => list.map(note => note.id === checking.id ? { ...note, working: false } : note)), 1300)
    return () => clearTimeout(timer)
  }, [checking])

  const write = useCallback((question: string, answer: Answer, more: Partial<Entry> = {}, fresh = false) => {
    const entry: Entry = { id: nextId.current++, question, shots: [], versions: [answer], selected: 0, state: 'working', shown: 0, ...more }
    // A new question redirects the answer in progress, so the unfinished one stops where it is.
    setEntries(list => fresh ? [entry] : [...list.map(item => item.state === 'working' ? { ...item, state: 'stopped' as const } : item), entry])
    setPane('sheet')
  }, [])

  const send = () => {
    const question = draft.trim()
    if (!question && !shots.length) return
    setDraft('')
    setShots([])
    if (writing === 'ledger') {
      setNotes(list => [...list.map(note => ({ ...note, working: false })), ledgerReply(list.length + 1, question)])
      return
    }
    const { answer, matched } = question ? reply(question, empty) : { answer: METHODS[0], matched: true }
    if (!matched) onNote('Answers here are scripted. Try “Why is the second root negative?”')
    write(question || CAPTURES[0].question, answer, { shots }, empty)
    if (empty) onScreenChange('quick')
  }

  const capture = useCallback(() => {
    if (taken) return
    setAudio(null)
    if (empty) { setAllowed(true); setTaken({ kind: 'worksheet' }); return }
    const next = CAPTURES[entries.some(entry => entry.shots.length) ? 1 : 0]
    write(next.question, next.answer, { shots: [{ kind: 'worksheet' }], origin: 'Homework 4.pdf' })
  }, [empty, entries, taken, write])

  // The marks close on the problem, then the sheet opens with it.
  useEffect(() => {
    if (!taken) return
    const timer = setTimeout(() => {
      write(CAPTURES[0].question, CAPTURES[0].answer, { shots: [taken], origin: 'Homework 4.pdf' }, true)
      onScreenChange('quick')
    }, 620)
    return () => clearTimeout(timer)
  }, [taken, write, onScreenChange])

  const record = useCallback((next: Audio, partway = false) => {
    setAudio(next)
    setSample(partway)
    setTake(value => value + 1)
  }, [])

  useEffect(() => {
    if (screen === 'settings') return
    const owns = (target: EventTarget | null) =>
      (target instanceof Node && !!surface?.contains(target)) ||
      (document.activeElement instanceof Node && !!surface?.contains(document.activeElement)) ||
      document.querySelectorAll('[data-testid^="concept-frame-"]').length <= 1
    const onKey = (event: KeyboardEvent) => {
      if (!owns(event.target)) return
      if (!event.altKey || event.metaKey || event.ctrlKey || event.repeat) return
      if (event.code === 'KeyA') capture()
      else if (event.code === 'KeyS' && !audio) record('consent')
      else return
      event.preventDefault()
    }
    const onPaste = (event: ClipboardEvent) => {
      if (!owns(event.target)) return
      const file = [...event.clipboardData?.files ?? []].find(item => item.type.startsWith('image/'))
      if (!file) return
      event.preventDefault()
      const reader = new FileReader()
      reader.onload = () => setShots(list => [...list, { kind: 'image' as const, url: String(reader.result) }].slice(-4))
      reader.readAsDataURL(file)
    }
    window.addEventListener('keydown', onKey)
    window.addEventListener('paste', onPaste)
    return () => { window.removeEventListener('keydown', onKey); window.removeEventListener('paste', onPaste) }
  }, [screen, audio, capture, record, surface])

  const finish = (kind: Audio, length: string) => {
    setAudio(null)
    if (kind === 'mic') return setDraft(text => (text ? `${text} ` : '') + DICTATED)
    // A call question starts a new sheet, as it does in the app.
    write(CALL_QUESTION, reply(CALL_QUESTION, true).answer, { origin: `Discord call, ${length}` }, true)
    if (empty) onScreenChange('quick')
  }
  const expire = useCallback(() => {
    setAudio(null)
    onNote('Clips stop at one minute. This one was discarded, not sent.')
  }, [onNote])

  const patch = (id: number, change: (entry: Entry) => Partial<Entry>) =>
    setEntries(list => list.map(entry => entry.id === id ? { ...entry, ...change(entry) } : entry))
  const retry = (id: number) => patch(id, entry => {
    const pool = METHODS.includes(entry.versions[0]) ? METHODS : [entry.versions[0]]
    const versions = [...entry.versions, pool[entry.versions.length % pool.length]]
    return { versions, selected: versions.length - 1, state: 'working', shown: 0 }
  })

  const marks: MarkLink = {
    active, onHover: setActive,
    onOpen: mark => { setPane('ledger'); setFocus(last => ({ mark, turn: (last?.turn ?? 0) + 1 })) },
  }

  const root = {
    ref: setSurface, className: 'concept-canvas', 'data-theme': theme, 'data-screen': screen,
    'data-size': width < 380 ? 'compact' : width < 520 ? 'narrow' : width < NARROW ? 'medium' : 'wide', style: { width, height },
  }
  if (screen === 'settings') return <Surface value={surface}><div {...root}><Settings onClose={() => onScreenChange('quick')} onNote={onNote} /></div></Surface>

  const context = empty ? 'New sheet' : entries.find(entry => entry.origin)?.origin ?? 'Untitled sheet'
  const actions = <div className="cv-rail-actions">
    {!empty && <IconAction icon={SquarePen} label="New sheet" onClick={() => onScreenChange('empty')} />}
    {!empty && <IconAction icon={PanelRight} label={split ? 'Close the ledger' : 'Open the ledger'} pressed={split}
      onClick={() => onScreenChange(split ? 'quick' : 'split')} />}
    <IconAction icon={Settings2} label="Settings" onClick={() => onScreenChange('settings')} />
    <IconAction icon={X} label="Hide" keys="⌥Z" onClick={() => onNote('The panel would hide here. ⌥Z brings it back mid-answer.')} />
  </div>

  return <Surface value={surface}><div {...root} data-split={split || undefined} data-pane={pane}>
    <header className="cv-rail">
      <div className="cv-rail-sheet">
        <span className="cv-guard" role="img" aria-label="Hidden from screen capture" data-tip="Hidden from capture" data-tip-side="start">
          <ShieldCheck size={15} strokeWidth={1.6} aria-hidden />
        </span>
        {split && narrow
          ? <Segments label="Page" value={pane} onChange={setPane} options={[{ value: 'sheet', label: 'Sheet' }, { value: 'ledger', label: 'Ledger' }]} />
          : <span className="cv-context">{context}</span>}
        <Menu.Root modal={false}>
          <Menu.Trigger className="cv-model" aria-label={`Model ${model}, reasoning ${effort}`}>
            <span>{model}</span><span>{effort}</span><ChevronDown size={12} strokeWidth={1.75} aria-hidden />
          </Menu.Trigger>
          <MenuPanel>
            <Menu.Label className="cv-menu-label">Model</Menu.Label>
            <Choices value={model} options={MODELS} onChange={setModel} />
            <Menu.Separator className="cv-menu-line" />
            <Menu.Label className="cv-menu-label">Reasoning</Menu.Label>
            <Choices value={effort} options={EFFORTS} onChange={setEffort} />
          </MenuPanel>
        </Menu.Root>
      </div>
      {split && !narrow
        ? <div className="cv-rail-ledger"><p><span>Algebra</span><span>12 files</span></p>{actions}</div>
        : actions}
    </header>

    <main className="cv-stage">
      {empty
        ? <Viewfinder taken={taken} allowed={allowed} onScreen={capture} onCall={() => record('consent')}
          onAllow={() => { setAllowed(true); onNote('macOS would ask for Screen & System Audio Recording here.') }}
          onPaste={() => setShots(list => [...list, { kind: 'worksheet' as const }].slice(-4))} />
        : <>
          {(!split || !narrow || pane === 'sheet') && <Sheet entries={entries} marks={split ? marks : null} onNote={onNote} onRetry={retry}
            onStop={id => patch(id, () => ({ state: 'stopped' }))} onSelect={(id, selected) => patch(id, () => ({ selected, shown: 99, state: 'done' }))}
            onVerify={split ? null : () => onScreenChange('split')} />}
          {split && (!narrow || pane === 'ledger') && <Ledger notes={notes} marks={marks} focus={focus} />}
        </>}
    </main>

    {audio
      ? <Ribbon key={`${take}-${audio}`} audio={audio} showStates={screen === 'recording'} sample={sample}
        onAudio={next => record(next, true)} onRecord={() => record('call')} onCancel={() => setAudio(null)} onFinish={finish} onExpire={expire} />
      : <Composer draft={draft} onDraft={setDraft} shots={shots} onRemoveShot={index => setShots(list => list.filter((_, i) => i !== index))}
        index={writing === 'ledger' ? `(${String.fromCharCode(97 + Math.min(notes.length, 25))})` : String(empty ? 1 : entries.length + 1).padStart(2, '0')}
        onSend={send} onScreen={capture} onCall={() => record('consent')} onMic={() => record('mic')}
        target={target} onTarget={setTarget} choose={split && !narrow}
        placeholder={empty ? 'Or type a question' : writing === 'ledger' ? 'Ask for another check' : 'Ask a follow-up'} />}
  </div></Surface>
}

export const canvasConcept: ConceptMeta = {
  id: 'canvas',
  name: 'Canvas',
  tagline: 'A study sheet that writes itself',
  summary: 'Each question becomes a numbered entry on one continuous sheet. The result is set first and double-ruled, the way you mark a final answer by hand. Research opens in the margin as a ledger of checks tied to lines on the sheet.',
  highlights: [
    'Lines on the sheet carry (a) and (b) marks that point to their checks in the ledger',
    'One writing line at the bottom, numbered as the next entry',
    'Crop marks that move to frame the screen, an image or a call',
    'A one-minute recording ribbon that shows how much time is left',
  ],
  Component: CanvasConcept,
}
