import { AudioLines, Check, CornerDownLeft, FileText, Keyboard, LayoutGrid, Library as LibraryIcon, PanelsTopLeft, Scan, ShieldCheck, Sparkles, TriangleAlert, X, type LucideIcon } from 'lucide-react'
import { useEffect, useId, useState, type ReactNode } from 'react'
import { icon, IconButton, Keys, Mark, Segments, Toggle } from './parts'

type Section = 'overview' | 'intelligence' | 'library' | 'shortcuts' | 'shield'

const SECTIONS: { id: Section; label: string; short: string; icon: LucideIcon }[] = [
  { id: 'overview', label: 'Overview', short: 'Overview', icon: LayoutGrid },
  { id: 'intelligence', label: 'Intelligence', short: 'Intelligence', icon: Sparkles },
  { id: 'library', label: 'Library', short: 'Library', icon: LibraryIcon },
  { id: 'shortcuts', label: 'Shortcuts', short: 'Shortcuts', icon: Keyboard },
  { id: 'shield', label: 'Screen Shield', short: 'Shield', icon: ShieldCheck },
]

type Slot = 'ask' | 'call' | 'toggle'
type Sharing = 'manual' | 'zoom' | 'always'
type MenuIcon = 'always' | 'outside' | 'never'

export const DEFAULTS = {
  display: false,
  api: false,
  model: 'gpt-6.3-astra',
  effort: 2,
  webSearch: true,
  base: 'https://api.openai.com/v1',
  key: '',
  apiModel: 'gpt-6.3-astra',
  instructions: 'Reply in the language of the question. Give a short answer first, then the steps.',
  folder: true,
  keys: { ask: '⌥A', call: '⌥S', toggle: '⌥Z' } as Record<Slot, string>,
  source: 'zoom' as 'zoom' | 'discord',
  instant: false,
  sharing: 'zoom' as Sharing,
  menuIcon: 'always' as MenuIcon,
}
export type Values = typeof DEFAULTS
export type Change = (next: Partial<Values>) => void

function Row({ title, detail, children }: { title: string; detail?: ReactNode; children: ReactNode }) {
  return <div className="fx-row"><div><span>{title}</span>{detail && <small>{detail}</small>}</div>{children}</div>
}

function Field({ label, value, onChange, type = 'text', placeholder, children }: {
  label: string
  value: string
  onChange: (value: string) => void
  type?: 'text' | 'password'
  placeholder?: string
  children?: ReactNode
}) {
  const id = useId()
  return <div className="fx-field">
    <label htmlFor={id}>{label}</label>
    <div><input id={id} type={type} value={value} placeholder={placeholder} spellCheck={false} autoComplete="off"
      onChange={event => onChange(event.target.value)} />{children}</div>
  </div>
}

// The same small desktop is used for every drawing here: a window with a page
// in it, another window behind, and a menu bar.
function Desktop({ panel = false, menuDot = false, frame }: { panel?: boolean; menuDot?: boolean; frame?: 'window' | 'display' }) {
  return <svg className="fx-desktop" viewBox="0 0 160 100" data-frame={frame} aria-hidden>
    <rect className="screen" x="6" y="6" width="148" height="88" rx="7" />
    <path className="menubar" d="M13 6h134a7 7 0 0 1 7 7v2H6v-2a7 7 0 0 1 7-7Z" />
    <path className="tick" d="M12 10.500h8M24 10.500h6M34 10.500h6M138 10.500h9" />
    {menuDot && <circle className="menu-dot" cx="131" cy="10.500" r="2.250" />}
    <rect className="behind" x="84" y="25" width="58" height="42" rx="4" />
    <rect className="window" x="26" y="31" width="78" height="52" rx="4" />
    <path className="ink" d="M34 45h26M34 53h48M34 60h41M34 67h45" />
    {panel && <g className="panel"><rect x="92" y="40" width="46" height="46" rx="5" /><path d="M99 50h20M99 58h31M99 65h25" /></g>}
    {frame === 'window' && <rect className="capture" x="21.500" y="26.500" width="87" height="61" rx="7" />}
    {frame === 'display' && <rect className="capture" x="2" y="2" width="156" height="96" rx="10" />}
  </svg>
}

function Overview({ values, change, go }: { values: Values; change: Change; go: (section: Section) => void }) {
  const name = useId()
  return <>
    <fieldset className="fx-choice">
      <legend>What <Keys value={values.keys.ask || '⌥A'} /> sends</legend>
      {([[false, 'Active window', 'Only the window in front'], [true, 'Full display', 'Everything under the pointer']] as const)
        .map(([display, title, detail]) => <label key={title}>
          <input type="radio" name={name} checked={values.display === display} onChange={() => change({ display })} />
          <Desktop frame={display ? 'display' : 'window'} />
          <span>{title}</span><small>{detail}</small>
        </label>)}
    </fieldset>
    <div className="fx-group">
      <Row title="Screen and audio access" detail="Needed for captures and call audio"><span className="fx-ok"><Check size={13} strokeWidth={2.5} aria-hidden />Allowed</span></Row>
      <Row title="Answers come from" detail={values.api ? values.apiModel || 'No model set' : `Codex, ${values.model}`}>
        <button type="button" className="fx-pill" onClick={() => go('intelligence')}>Change</button></Row>
      <Row title="On a shared screen" detail="The panel stays out of the picture">
        <button type="button" className="fx-pill" onClick={() => go('shield')}>See how</button></Row>
    </div>
  </>
}

const EFFORTS = ['Low', 'Medium', 'High', 'Extra High', 'Max']

function Intelligence({ values, change }: { values: Values; change: Change }) {
  const [instructionsId, effortId] = [useId(), useId()]
  return <>
    <Segments className="wide" label="Provider" testId="provider" value={values.api ? 'api' : 'codex'}
      onChange={value => change({ api: value === 'api' })}
      options={[{ value: 'codex', label: 'Codex subscription' }, { value: 'api', label: 'Your own API' }]} />
    <div className="fx-swap">
      <div className="fx-group" data-on={!values.api || undefined} inert={values.api}>
        <Field label="Model" value={values.model} onChange={model => change({ model })} />
        <div className="fx-field">
          <label htmlFor={effortId}>Reasoning</label>
          <div className="fx-effort">
            <input id={effortId} type="range" min={0} max={4} step={1} value={values.effort} aria-valuetext={EFFORTS[values.effort]}
              onChange={event => change({ effort: Number(event.target.value) })} style={{ backgroundSize: `${values.effort * 25}% 100%` }} />
            <output htmlFor={effortId}>{EFFORTS[values.effort]}</output>
          </div>
        </div>
        <Row title="Web search" detail="Lets both panes look up public facts">
          <Toggle label="Web search" checked={values.webSearch} onChange={webSearch => change({ webSearch })} /></Row>
      </div>
      <div className="fx-group" data-on={values.api || undefined} inert={!values.api}>
        <Field label="Base URL" value={values.base} onChange={base => change({ base, key: '' })}>
          <button type="button" className="fx-pill" onClick={() => change({ base: 'https://openrouter.ai/api/v1', key: '' })}>OpenRouter</button>
        </Field>
        <Field label="API key" type="password" value={values.key} placeholder="Kept in your Keychain" onChange={key => change({ key })} />
        <Field label="Model" value={values.apiModel} placeholder="provider/model" onChange={apiModel => change({ apiModel })} />
      </div>
    </div>
    <div className="fx-group">
      <div className="fx-field tall">
        <label htmlFor={instructionsId}>Instructions</label>
        <textarea id={instructionsId} rows={3} value={values.instructions} onChange={event => change({ instructions: event.target.value })} />
      </div>
    </div>
  </>
}

const FILES = [
  ['Trigonometry notes.pdf', '38 pages'], ['Algebra review.pdf', '21 pages'], ['Problem set 4.pdf', '6 pages'],
]

function Library({ values, change, onNote }: { values: Values; change: Change; onNote: (text: string) => void }) {
  return <>
    <div className="fx-group">
      {values.folder ? <>
        <div className="fx-folder">
          <svg viewBox="0 0 64 52" width="64" height="52" aria-hidden>
            <rect className="page" x="18" y="3" width="28" height="34" rx="3" />
            <path className="tick" d="M24 11h16M24 17h12" />
            <path className="back" d="M5 17a4 4 0 0 1 4-4h12l5 5h29a4 4 0 0 1 4 4v3H5Z" />
            <path className="front" d="M5 24h54v20a5 5 0 0 1-5 5H10a5 5 0 0 1-5-5Z" />
          </svg>
          <div><strong>Math 101</strong><small>3 files, 65 pages</small></div>
          <button type="button" className="fx-pill" onClick={() => onNote('The macOS folder picker opens here.')}>Change</button>
          <IconButton icon={X} label="Remove folder" onClick={() => change({ folder: false })} />
        </div>
        <ul className="fx-files">{FILES.map(([name, pages]) => <li key={name}><FileText {...icon} /><span>{name}</span><small>{pages}</small></li>)}</ul>
      </> : <div className="fx-folder">
        <div><strong>No course folder</strong><small>Research can cite pages once you add one</small></div>
        <button type="button" className="fx-pill solid" onClick={() => change({ folder: true })}>Choose folder</button>
      </div>}
    </div>
    <p className="fx-note">Research opens this folder in every new chat and indexes it on this Mac. Your provider can ask for file names, excerpts and whole pages. Quick never uses it.</p>
  </>
}

const SLOTS: { id: Slot; title: string; icon: LucideIcon }[] = [
  { id: 'ask', title: 'Ask about the screen', icon: Scan },
  { id: 'call', title: 'Record call audio', icon: AudioLines },
  { id: 'toggle', title: 'Show or hide the panel', icon: PanelsTopLeft },
]

const NAMED: Record<string, string> = {
  Space: 'Space', Enter: '↩', Tab: '⇥', Backspace: '⌫', ArrowUp: '↑', ArrowDown: '↓', ArrowLeft: '←', ArrowRight: '→',
  Comma: ',', Period: '.', Slash: '/', Semicolon: ';', Quote: '’', BracketLeft: '[', BracketRight: ']', Backslash: '\\',
  Minus: '-', Equal: '=', Backquote: '`',
}
type Chord = Pick<KeyboardEvent, 'ctrlKey' | 'altKey' | 'shiftKey' | 'metaKey' | 'code'>
const modifiers = (event: Chord) =>
  (event.ctrlKey ? '⌃' : '') + (event.altKey ? '⌥' : '') + (event.shiftKey ? '⇧' : '') + (event.metaKey ? '⌘' : '')
const keyName = (code: string) =>
  code.startsWith('Key') ? code.slice(3) : code.startsWith('Digit') ? code.slice(5) : /^F\d+$/.test(code) ? code : NAMED[code] ?? ''

// Physical positions, because Option changes the character.
export const chord = (event: Chord) => modifiers(event) + keyName(event.code)

function Shortcuts({ values, change }: { values: Values; change: Change }) {
  const [recording, setRecording] = useState<Slot | null>(null)
  const [held, setHeld] = useState('')
  const [problem, setProblem] = useState('')
  const [received, setReceived] = useState<Slot | null>(null)

  useEffect(() => {
    const down = (event: KeyboardEvent) => {
      const mods = modifiers(event)
      const combo = chord(event)
      if (!recording) {
        // With Settings open, a shortcut only proves that it arrives.
        const hit = SLOTS.find(slot => mods && values.keys[slot.id] === combo)
        if (!hit) return
        event.preventDefault()
        setReceived(hit.id)
        return
      }
      event.preventDefault()
      event.stopPropagation()
      if (event.key === 'Escape') return setRecording(null)
      setHeld(mods)
      if (combo === mods) return
      if (!/[⌃⌥⌘]/.test(mods)) return setProblem('Add ⌃, ⌥ or ⌘')
      const taken = SLOTS.find(slot => slot.id !== recording && values.keys[slot.id] === combo)
      if (taken) return setProblem(`Already used for “${taken.title}”`)
      change({ keys: { ...values.keys, [recording]: combo } })
      setRecording(null)
    }
    const up = (event: KeyboardEvent) => setHeld(modifiers(event))
    const away = (event: Event) => { if (!(event.target as Element).closest?.('.fx-recorder')) setRecording(null) }
    window.addEventListener('keydown', down, true)
    window.addEventListener('keyup', up, true)
    window.addEventListener('pointerdown', away)
    return () => {
      window.removeEventListener('keydown', down, true)
      window.removeEventListener('keyup', up, true)
      window.removeEventListener('pointerdown', away)
    }
  }, [recording, values.keys, change])
  useEffect(() => {
    if (!received) return
    const timer = setTimeout(() => setReceived(null), 1800)
    return () => clearTimeout(timer)
  }, [received])

  const record = (slot: Slot) => {
    setRecording(recording === slot ? null : slot)
    setHeld('')
    setProblem('')
  }
  return <>
    <div className="fx-group">
      {SLOTS.map(({ id, title, icon: Icon }) => {
        const active = recording === id
        const status = active ? problem || 'Press the new keys, or Esc to keep the old ones'
          : received === id ? 'Received' : values.keys[id] ? 'Click to change' : 'Not set'
        return <div key={id} className="fx-shortcut" data-state={active ? problem ? 'problem' : 'recording' : received === id ? 'received' : undefined}>
          <Icon {...icon} />
          <div><span>{title}</span><small role="status">{status}</small></div>
          <button type="button" className="fx-recorder" data-testid={`record-${id}`} aria-pressed={active}
            aria-label={`${title}: ${values.keys[id] || 'not set'}. Change`} onClick={() => record(id)}>
            {active ? held ? <Keys value={held} /> : <span>Press keys</span>
              : values.keys[id] ? <Keys value={values.keys[id]} /> : <span>Set</span>}
          </button>
        </div>
      })}
    </div>
    <div className="fx-group">
      <Row title="Call audio from"><Segments label="Call audio from" value={values.source} onChange={source => change({ source })}
        options={[{ value: 'zoom', label: 'Zoom' }, { value: 'discord', label: 'Discord' }]} /></Row>
      <Row title="Skip the consent step" detail="Ask the people on the call yourself">
        <Toggle label="Skip the consent step" checked={values.instant} onChange={instant => change({ instant })} /></Row>
    </div>
  </>
}

const SHARING: Record<Sharing, string> = {
  manual: 'You switch Zoom mode on from the menu each time.',
  zoom: 'Turns on by itself when Zoom starts. In Zoom, use the Mac system picker.',
  always: 'Also covers screen sharing from a browser.',
}
const MENU: Record<MenuIcon, string> = {
  always: 'The icon is there during calls too.',
  outside: 'The icon leaves the menu bar while Zoom is open.',
  never: 'Open Settings from the panel instead.',
}

function Shield({ values, change }: { values: Values; change: Change }) {
  // Both drawings show a Zoom call in progress.
  const dot = values.menuIcon === 'always'
  return <>
    <div className="fx-group fx-shield">
      <figure><Desktop panel menuDot={dot} /><figcaption>You see</figcaption></figure>
      <figure><Desktop menuDot={dot} /><figcaption>The call sees</figcaption></figure>
      <p><ShieldCheck {...icon} /><span><strong>The panel and Settings are left out</strong> of screenshots, recordings and shared screens.</span></p>
    </div>
    <div className="fx-group">
      <div className="fx-stacked"><span>Zoom mode</span><Segments className="wide" label="Zoom mode" testId="sharing" value={values.sharing}
        onChange={sharing => change({ sharing })}
        options={[{ value: 'manual', label: 'Manual' }, { value: 'zoom', label: 'With Zoom' }, { value: 'always', label: 'Always' }]} />
        <small>{SHARING[values.sharing]}</small></div>
      <div className="fx-stacked"><span>Menu bar icon</span><Segments className="wide" label="Menu bar icon" testId="menu-icon" value={values.menuIcon}
        onChange={menuIcon => change({ menuIcon })}
        options={[{ value: 'always', label: 'Always' }, { value: 'outside', label: 'Outside Zoom' }, { value: 'never', label: 'Never' }]} />
        <small>{MENU[values.menuIcon]}</small></div>
    </div>
    <p className="fx-note"><TriangleAlert {...icon} /><span>Some recorders ignore this protection. Check on a second device before a call that matters.</span></p>
  </>
}

export function Settings({ compact, values, change, onClose, onNote }: {
  compact: boolean
  values: Values
  change: Change
  onClose: () => void
  onNote: (text: string) => void
}) {
  const [section, setSection] = useState<Section>('overview')
  const current = SECTIONS.find(item => item.id === section)!
  return <div className="fx-settings" data-compact={compact || undefined}>
    <nav aria-label="Settings sections">
      <span className="fx-name"><Mark />LumaKey</span>
      <div>{SECTIONS.map(({ id, label, short, icon: Icon }) => <button key={id} type="button" data-testid={`section-${id}`}
        aria-current={id === section ? 'page' : undefined} aria-label={label} onClick={() => setSection(id)}>
        {!compact && <Icon {...icon} />}{compact ? short : label}</button>)}</div>
      <button type="button" className="fx-return" onClick={onClose}><CornerDownLeft {...icon} />Back to panel</button>
    </nav>
    <main key={section} data-testid="settings-body">
      <header><h1>{current.label}</h1><IconButton icon={X} label="Close Settings" onClick={onClose} /></header>
      {section === 'overview' && <Overview values={values} change={change} go={setSection} />}
      {section === 'intelligence' && <Intelligence values={values} change={change} />}
      {section === 'library' && <Library values={values} change={change} onNote={onNote} />}
      {section === 'shortcuts' && <Shortcuts values={values} change={change} />}
      {section === 'shield' && <Shield values={values} change={change} />}
    </main>
  </div>
}
